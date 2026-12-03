package main

// FIX174 legs for the VR bridge's watchdog side
// (bridge.go): the contract round-trip of the six
// bridge fields through both writers' shapes, the
// hold request / holding read / cancel against a fake
// bridge status file, the front stage's poll law, the
// gate's enablement law (the bridge=off NC seam), and
// a wiring leg that drives the real closer and the
// real stage through the main loop's exact sequence —
// the hold requested BEFORE the CLOSE_APP send, the
// holding wait honoured, the timeout proceeding, and
// the cancel on the exit's evaporation (the session
// re-arms).

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// swapBridgeContract points the package's contract at
// a temp file seeded with the given JSON and restores
// it after the test. writeContractMerged and friends
// read the package global, exactly as in production.
func swapBridgeContract(t *testing.T, seed string) string {
	t.Helper()
	dir := t.TempDir()
	path := filepath.Join(dir, "pvlds_watchdog_contract.json")
	if err := os.WriteFile(path, []byte(seed), 0644); err != nil {
		t.Fatal(err)
	}
	old := contractPath
	contractPath = path
	t.Cleanup(func() { contractPath = old })
	return path
}

const bridgeSeed = `{
	"version": 2,
	"armed": true,
	"session_id": 5,
	"session_state": "live"
}`

func readBridgeContract(t *testing.T) *Contract {
	t.Helper()
	c, err := readContract()
	if err != nil {
		t.Fatalf("readContract: %v", err)
	}
	return c
}

// Leg: all six bridge fields round-trip through the
// Go writer's shape — marshal, unmarshal, and the
// values stand.
func TestBridgeFieldsRoundTrip(t *testing.T) {
	c := &Contract{
		Version:           2,
		Armed:             true,
		BridgeHold:        true,
		BridgeHoldSeq:     7,
		BridgeHoldUnixMs:  1796000000001,
		BridgeCardPath:    `C:\cards\pharaoh.png`,
		BridgeMaxHoldMs:   45000,
		RoomFocusedUnixMs: 1796000001234,
	}
	out, err := json.Marshal(c)
	if err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{"bridge_hold", "bridge_hold_seq", "bridge_hold_unix_ms", "bridge_card_path", "bridge_max_hold_ms", "room_focused_unix_ms"} {
		if !strings.Contains(string(out), `"`+key+`"`) {
			t.Fatalf("the written contract lacks %q: %s", key, out)
		}
	}
	var back Contract
	if err := json.Unmarshal(out, &back); err != nil {
		t.Fatal(err)
	}
	if !back.BridgeHold || back.BridgeHoldSeq != 7 || back.BridgeHoldUnixMs != 1796000000001 ||
		back.BridgeCardPath != c.BridgeCardPath || back.BridgeMaxHoldMs != 45000 ||
		back.RoomFocusedUnixMs != 1796000001234 {
		t.Fatalf("the round-trip lost bridge fields: %+v", back)
	}
}

// Leg: a merged write by the watchdog carries the
// launcher-owned room stamp (and its own bridge
// fields) through untouched — the carry the design
// dies without, proven against writeContractMerged
// itself, not just the struct tags.
func TestBridgeMergedWriteCarriesRoomStamp(t *testing.T) {
	swapBridgeContract(t, `{
		"version": 2,
		"armed": true,
		"session_id": 5,
		"session_state": "live",
		"bridge_hold": true,
		"bridge_hold_seq": 3,
		"bridge_hold_unix_ms": 1796000000001,
		"room_focused_unix_ms": 1796000001234
	}`)
	writeContractMerged(func(mc *Contract) {
		mc.GamePID = 4242 // an unrelated watchdog write
	})
	c := readBridgeContract(t)
	if c.GamePID != 4242 {
		t.Fatalf("the merged write did not land: %+v", c)
	}
	if c.RoomFocusedUnixMs != 1796000001234 {
		t.Fatalf("the merged write dropped the launcher's room stamp: %+v", c)
	}
	if !c.BridgeHold || c.BridgeHoldSeq != 3 || c.BridgeHoldUnixMs != 1796000000001 {
		t.Fatalf("the merged write dropped the bridge fields: %+v", c)
	}
}

// Leg: the hold request stands in the contract (seq
// bumped, hold true, request stamped in ms, the card
// path as given); the holding read answers only to
// the bridge's own status file, for the same seq, in
// the holding state; the cancel clears the hold and
// leaves the seq standing.
func TestBridgeHoldRequestHoldingCancel(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	seq := requestBridgeHold("")
	if seq != 1 {
		t.Fatalf("the first hold's seq = %d, want 1", seq)
	}
	c := readBridgeContract(t)
	if !c.BridgeHold || c.BridgeHoldSeq != 1 || c.BridgeHoldUnixMs <= 0 || c.BridgeCardPath != "" {
		t.Fatalf("the hold did not stand as requested: %+v", c)
	}
	if bridgeHolding(seq) {
		t.Fatal("holding with no status file at all")
	}
	status := func(body string) {
		if err := os.WriteFile(bridgeStatusPath(), []byte(body), 0644); err != nil {
			t.Fatal(err)
		}
	}
	status(`{"state": "starting", "hold_seq": 1, "why": "session created", "pid": 99, "updated_unix_ms": 1}`)
	if bridgeHolding(seq) {
		t.Fatal("holding on a starting status")
	}
	status(`{"state": "holding", "hold_seq": 2, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 2}`)
	if bridgeHolding(seq) {
		t.Fatal("holding on another seq's status")
	}
	status(`{"state": "holding", "hold_seq": 1, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 3}`)
	if !bridgeHolding(seq) {
		t.Fatal("not holding on this seq's holding status")
	}
	seq2 := requestBridgeHold(`C:\cards\pharaoh.png`)
	if seq2 != 2 {
		t.Fatalf("the second hold's seq = %d, want 2", seq2)
	}
	c = readBridgeContract(t)
	if c.BridgeCardPath != `C:\cards\pharaoh.png` || c.BridgeHoldSeq != 2 {
		t.Fatalf("the second hold did not stand: %+v", c)
	}
	cancelBridgeHold()
	c = readBridgeContract(t)
	if c.BridgeHold {
		t.Fatalf("the cancel did not clear the hold: %+v", c)
	}
	if c.BridgeHoldSeq != 2 {
		t.Fatalf("the cancel rewound the seq: %+v", c)
	}
}

// Leg: the stage's poll law — holding proceeds at
// once (even past the deadline, even off the editor:
// a frame that landed covers the close), the editor's
// foreground lost mid-wait evaporates, the deadline
// proceeds without a frame, and before all three the
// stage simply waits.
func TestBridgeStagePoll(t *testing.T) {
	var s bridgeStage
	s.begin(5, 1, 1000) // deadline 2500
	if got := s.poll(1200, true, false); got != bridgeStageWait {
		t.Fatalf("mid-wait poll = %v, want wait", got)
	}
	if got := s.poll(2600, false, true); got != bridgeStageProceed {
		t.Fatalf("holding poll = %v, want proceed (holding beats the deadline and the foreground)", got)
	}
	s.begin(5, 2, 1000)
	if got := s.poll(1200, false, false); got != bridgeStageEvaporate {
		t.Fatalf("evaporated poll = %v, want evaporate", got)
	}
	s.begin(5, 3, 1000)
	if got := s.poll(2499, true, false); got != bridgeStageWait {
		t.Fatalf("pre-deadline poll = %v, want wait", got)
	}
	if got := s.poll(2500, true, false); got != bridgeStageProceed {
		t.Fatalf("deadline poll = %v, want proceed (timeout proceeds)", got)
	}
}

// Leg: the gate's enablement law — the bridge=off NC
// seam and the absent-bridge run both leave the exit
// order exactly 1.1.58's (no request, no wait).
func TestBridgeGateArmed(t *testing.T) {
	if bridgeGateArmed(true, true) {
		t.Fatal("bridge=off must disarm the gate even with a bridge spawned")
	}
	if bridgeGateArmed(false, false) {
		t.Fatal("no spawned bridge must disarm the gate")
	}
	if !bridgeGateArmed(false, true) {
		t.Fatal("spawned and not off must arm the gate")
	}
}

// Leg: pvlds_diag.txt bridge=off parses (diag.go), and
// herd=off alone does not stand the bridge down.
func TestDiagBridgeOffParses(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "pvlds_diag.txt"), []byte("bridge=off\n"), 0644); err != nil {
		t.Fatal(err)
	}
	if st := readDiag(dir); !st.bridgeOff {
		t.Fatalf("bridge=off did not parse: %+v", st)
	}
	if err := os.WriteFile(filepath.Join(dir, "pvlds_diag.txt"), []byte("herd=off\n"), 0644); err != nil {
		t.Fatal(err)
	}
	if st := readDiag(dir); st.bridgeOff || !st.herdOff {
		t.Fatalf("herd=off alone must not stand the bridge down: %+v", st)
	}
}

// fireCloser drives a fresh closer to its closeFEC
// fire on the standing facts (player foreground, then
// the editor holding the sustain) and returns it at
// the fire tick.
func fireCloser(t *testing.T, cl *closer, sessionID int) int64 {
	t.Helper()
	if act, _ := cl.tick(1000, sessionID, "live", true, true, true, windowState{fgIsPlayer: true}); act != closeNone {
		t.Fatalf("the excursion tick acted: %v", act)
	}
	if act, _ := cl.tick(1100, sessionID, "live", true, true, true, windowState{fgIsEditor: true}); act != closeNone {
		t.Fatalf("the sustain's first tick acted: %v", act)
	}
	act, _ := cl.tick(2400, sessionID, "live", true, true, true, windowState{fgIsEditor: true})
	if act != closeFEC {
		t.Fatalf("the sustain's completion = %v, want closeFEC", act)
	}
	return 2400
}

// Leg (the wiring): the main loop's exact sequence
// over the real closer and the real stage — the fire
// is consumed, the hold is requested and STANDS in
// the contract before any send, the closer is rewound
// (its next tick does not act while the stage waits),
// the bridge's holding report releases the stage, and
// the resumed tick re-fires the close on the standing
// sustain. The send the switch performs belongs to
// that second fire: the hold was requested BEFORE
// CLOSE_APP.
func TestBridgeStageWiring(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	fireMs := fireCloser(t, cl, 5)

	// The wiring's interception: request, begin, rewind.
	seq := requestBridgeHold("")
	var stage bridgeStage
	stage.begin(5, seq, fireMs)
	cl.stage = 0
	cl.actionAtMs = 0

	// The hold stands in the contract before the send.
	c := readBridgeContract(t)
	if !c.BridgeHold || c.BridgeHoldSeq != seq || c.BridgeHoldUnixMs <= 0 {
		t.Fatalf("the hold does not stand ahead of the send: %+v", c)
	}
	// The stage waits; the closer is not ticked.
	if got := stage.poll(fireMs+400, true, bridgeHolding(seq)); got != bridgeStageWait {
		t.Fatalf("the stage's first poll = %v, want wait", got)
	}
	// The bridge reports holding for the seq.
	if err := os.WriteFile(bridgeStatusPath(),
		[]byte(`{"state": "holding", "hold_seq": `+strconv.FormatInt(seq, 10)+`, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 4}`), 0644); err != nil {
		t.Fatal(err)
	}
	if got := stage.poll(fireMs+800, true, bridgeHolding(seq)); got != bridgeStageProceed {
		t.Fatalf("the holding poll = %v, want proceed", got)
	}
	// The resumed tick re-fires the close at once (the
	// sustain stood through the rewind).
	if act, _ := cl.tick(fireMs+800, 5, "live", true, true, true, windowState{fgIsEditor: true}); act != closeFEC {
		t.Fatalf("the resumed tick = %v, want closeFEC (the send)", act)
	}
}

// Leg (the wiring, timeout): no status file ever
// reports holding; the stage proceeds at its deadline
// and the resumed tick re-fires the close — a slow or
// dead bridge never holds the close hostage.
func TestBridgeStageWiringTimeout(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	fireMs := fireCloser(t, cl, 5)
	seq := requestBridgeHold("")
	var stage bridgeStage
	stage.begin(5, seq, fireMs)
	cl.stage = 0
	cl.actionAtMs = 0
	if got := stage.poll(fireMs+bridgeHoldWaitMs-1, true, bridgeHolding(seq)); got != bridgeStageWait {
		t.Fatalf("the pre-deadline poll = %v, want wait", got)
	}
	if got := stage.poll(fireMs+bridgeHoldWaitMs, true, bridgeHolding(seq)); got != bridgeStageProceed {
		t.Fatalf("the deadline poll = %v, want proceed", got)
	}
	if act, _ := cl.tick(fireMs+bridgeHoldWaitMs, 5, "live", true, true, true, windowState{fgIsEditor: true}); act != closeFEC {
		t.Fatalf("the resumed tick = %v, want closeFEC", act)
	}
}

// Leg (the wiring, evaporation): the editor loses the
// foreground during the wait — the exit is not
// standing. The stage evaporates, the cancel clears
// the contract's hold, and the resumed closer watch
// restarts its sustain from the new editor hold (no
// instant re-fire on a stale sustain).
func TestBridgeStageWiringEvaporation(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	fireMs := fireCloser(t, cl, 5)
	seq := requestBridgeHold("")
	var stage bridgeStage
	stage.begin(5, seq, fireMs)
	cl.stage = 0
	cl.actionAtMs = 0
	if got := stage.poll(fireMs+400, false, bridgeHolding(seq)); got != bridgeStageEvaporate {
		t.Fatalf("the evaporation poll = %v, want evaporate", got)
	}
	cancelBridgeHold()
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("the cancel did not clear the hold: %+v", c)
	}
	// The resumed watch: a non-editor tick acts on
	// nothing, and a fresh editor hold starts a fresh
	// sustain (the pre-fire editorSinceMs was reset by
	// the non-editor tick, as the closer's law says).
	if act, _ := cl.tick(fireMs+400, 5, "live", true, true, true, windowState{fgIsPlayer: true}); act != closeNone {
		t.Fatalf("the resumed non-editor tick acted: %v", act)
	}
	if act, _ := cl.tick(fireMs+800, 5, "live", true, true, true, windowState{fgIsEditor: true}); act != closeNone {
		t.Fatalf("the fresh sustain's first tick acted: %v", act)
	}
	if act, _ := cl.tick(fireMs+800+editorForegroundSustainMs+100, 5, "live", true, true, true, windowState{fgIsEditor: true}); act != closeFEC {
		t.Fatalf("the fresh sustain's completion = %v, want closeFEC (a later exit is a new episode)", act)
	}
}
