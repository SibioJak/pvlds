package main

// FIX174 legs for the VR bridge's watchdog side
// (bridge.go): the contract round-trip of the six
// bridge fields through both writers' shapes, the
// hold request / holding read / cancel against a fake
// bridge status file, the front stage's poll law, the
// gate's enablement law (the bridge=off NC seam), and
// wiring legs that drive the real closer and the real
// stage through the main loop's sequence. (FIX191: the
// hold-before-send wiring legs now pin the NC seam's
// restored order — PVLDS_FIX191_NC=bookworkfirst — and
// TestFix191StageWiringSendFirst pins the shipping
// order: the send first, the stage standing-only.)

import (
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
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
	if bridgeHolding(seq, 99) {
		t.Fatal("holding with no status file at all")
	}
	status := func(body string) {
		if err := os.WriteFile(bridgeStatusPath(), []byte(body), 0644); err != nil {
			t.Fatal(err)
		}
	}
	status(`{"state": "starting", "hold_seq": 1, "why": "session created", "pid": 99, "updated_unix_ms": 1}`)
	if bridgeHolding(seq, 99) {
		t.Fatal("holding on a starting status")
	}
	status(`{"state": "holding", "hold_seq": 2, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 2}`)
	if bridgeHolding(seq, 99) {
		t.Fatal("holding on another seq's status")
	}
	status(`{"state": "holding", "hold_seq": 1, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 3}`)
	if !bridgeHolding(seq, 99) {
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
// the editor holding the confirm - FIX190's one-tick
// persistence) and returns it at the fire tick.
func fireCloser(t *testing.T, cl *closer, sessionID int) int64 {
	t.Helper()
	if act, _ := cl.tick(1000, sessionID, "live", true, true, true, windowState{fgIsPlayer: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the excursion tick acted: %v", act)
	}
	if act, _ := cl.tick(1100, sessionID, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the confirm's first tick acted: %v", act)
	}
	fireMs := int64(1100) + editorForegroundConfirmMs
	act, _ := cl.tick(fireMs, sessionID, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777})
	if act != closeFEC {
		t.Fatalf("the confirm's completion = %v, want closeFEC", act)
	}
	return fireMs
}

// Leg (the wiring, NC order): the main loop's
// FIX190 sequence over the real closer and the real
// stage — the fire is consumed, the hold is requested
// and STANDS in the contract before any send, the
// closer is rewound (its next tick does not act while
// the stage waits), the bridge's holding report
// releases the stage, and the resumed tick re-fires
// the close on the standing editor hold. The send the
// switch performs belongs to that second fire: the
// hold was requested BEFORE CLOSE_APP. (FIX191: this
// is now the NC seam's restored order —
// PVLDS_FIX191_NC=bookworkfirst, flipped in-process
// here; the shipping order is pinned by
// TestFix191StageWiringSendFirst.)
func TestBridgeStageWiring(t *testing.T) {
	was191 := fix191BookworkFirst
	fix191BookworkFirst = true
	defer func() { fix191BookworkFirst = was191 }()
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
	if got := stage.poll(fireMs+400, true, bridgeHolding(seq, 99)); got != bridgeStageWait {
		t.Fatalf("the stage's first poll = %v, want wait", got)
	}
	// The bridge reports holding for the seq.
	if err := os.WriteFile(bridgeStatusPath(),
		[]byte(`{"state": "holding", "hold_seq": `+strconv.FormatInt(seq, 10)+`, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 4}`), 0644); err != nil {
		t.Fatal(err)
	}
	if got := stage.poll(fireMs+800, true, bridgeHolding(seq, 99)); got != bridgeStageProceed {
		t.Fatalf("the holding poll = %v, want proceed", got)
	}
	// The resumed tick re-fires the close at once (the
	// editor hold stood through the rewind).
	if act, _ := cl.tick(fireMs+800, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeFEC {
		t.Fatalf("the resumed tick = %v, want closeFEC (the send)", act)
	}
}

// Leg (the wiring, timeout, NC order): no status file
// ever reports holding; the stage proceeds at its
// deadline and the resumed tick re-fires the close —
// a slow or dead bridge never holds the close
// hostage. (FIX191: the NC seam's restored order, as
// in TestBridgeStageWiring.)
func TestBridgeStageWiringTimeout(t *testing.T) {
	was191 := fix191BookworkFirst
	fix191BookworkFirst = true
	defer func() { fix191BookworkFirst = was191 }()
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	fireMs := fireCloser(t, cl, 5)
	seq := requestBridgeHold("")
	var stage bridgeStage
	stage.begin(5, seq, fireMs)
	cl.stage = 0
	cl.actionAtMs = 0
	if got := stage.poll(fireMs+bridgeHoldWaitMs-1, true, bridgeHolding(seq, 99)); got != bridgeStageWait {
		t.Fatalf("the pre-deadline poll = %v, want wait", got)
	}
	if got := stage.poll(fireMs+bridgeHoldWaitMs, true, bridgeHolding(seq, 99)); got != bridgeStageProceed {
		t.Fatalf("the deadline poll = %v, want proceed", got)
	}
	if act, _ := cl.tick(fireMs+bridgeHoldWaitMs, 5, "live", true, true, true, windowState{fgIsEditor: true}); act != closeFEC {
		t.Fatalf("the resumed tick = %v, want closeFEC", act)
	}
}

// Leg (the wiring, FIX191): the main loop's shipping
// sequence over the real closer, the real stage, the
// real contract, and the faked send leaves. The
// suspicion hold is requested on the confirm's first
// tick, as ever; at the fire the SEND goes first — to
// the cached editor handle, while the adoption has
// not run (the suspicion tracker still stands, the
// stage does not) — and the bookkeeping then adopts
// the hold and begins the stage STANDING-ONLY: no
// wait, the closer NOT rewound, and the ladder
// escalates from the real send's clock.
func TestFix191StageWiringSendFirst(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	var suspect bridgeSuspect
	var stage bridgeStage
	var cache fecTargetCache

	var sendTo []uintptr
	stageStoodAtSend, suspectStoodAtSend := true, false
	wasTo, wasAll := fecSendTo, fecSendAll
	fecSendTo = func(hwnd uintptr) bool {
		sendTo = append(sendTo, hwnd)
		stageStoodAtSend = stage.standing
		suspectStoodAtSend = suspect.standing
		return true
	}
	fecSendAll = func(int) bool {
		t.Error("the enumeration send ran behind an acked cached send")
		return false
	}
	defer func() { fecSendTo, fecSendAll = wasTo, wasAll }()

	// The excursion and the confirm's first tick, with
	// the cache fed from each tick's snapshot as in
	// main.go, and the suspicion stage fed after each
	// tick in the loop's order.
	cache.note(5, 4242)
	if act, _ := cl.tick(1000, 5, "live", true, true, true, windowState{fgIsPlayer: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the excursion tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectNone {
		t.Fatalf("the excursion tick's suspicion event = %v, want none", ev)
	}
	cache.note(5, 4242)
	if act, _ := cl.tick(1100, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the confirm's first tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectRequested {
		t.Fatalf("the suspicion event = %v, want requested", ev)
	}
	// The fire.
	fireMs := int64(1100) + editorForegroundConfirmMs
	cache.note(5, 4242)
	act, _ := cl.tick(fireMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777})
	if act != closeFEC {
		t.Fatalf("the confirm's completion = %v, want closeFEC", act)
	}
	// The fire branch's exact acts, in runExitFire's
	// order (main.go's closures, minus their log lines).
	ack := runExitFire(func() bool {
		return closeAppSend(555, cache.hwndFor(5))
	}, func() {
		seq := suspect.take(5)
		if seq == 0 {
			seq = requestBridgeHold("")
		}
		stage.beginStanding(5, seq)
	})
	if !ack {
		t.Fatal("the fire's send did not ack")
	}
	if len(sendTo) != 1 || sendTo[0] != 4242 {
		t.Fatalf("the send went to %v, want the cached handle [4242]", sendTo)
	}
	if stageStoodAtSend {
		t.Fatal("the stage already stood at the send — bookkeeping ran first")
	}
	if !suspectStoodAtSend {
		t.Fatal("the suspicion hold was already taken at the send — the adoption ran first")
	}
	// After the bookkeeping: the adopted hold stands in
	// the stage, standing-only, the contract's seq
	// unmoved, and the closer keeps the fire's own
	// stage and clock (no rewind).
	if !stage.standing || stage.waiting {
		t.Fatalf("the stage = %+v, want standing and not waiting", stage)
	}
	if stage.seq != 1 {
		t.Fatalf("the stage's seq = %d, want the adopted suspicion hold's 1", stage.seq)
	}
	if c := readBridgeContract(t); c.BridgeHoldSeq != 1 || !c.BridgeHold {
		t.Fatalf("the fire moved the contract's hold: %+v", c)
	}
	if cl.stage != 1 || cl.actionAtMs != fireMs {
		t.Fatalf("the closer was rewound: stage %d, actionAtMs %d, want 1 / %d", cl.stage, cl.actionAtMs, fireMs)
	}
	// The ladder escalates from the real send's clock.
	if act, _ := cl.tick(fireMs+fecGraceMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeWMClose {
		t.Fatalf("at the FEC grace = %v, want closeWMClose", act)
	}
	if act, _ := cl.tick(fireMs+fecGraceMs+closeGiveUpMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeGiveUp {
		t.Fatalf("at the close give-up = %v, want closeGiveUp", act)
	}
}

// Leg (the wiring, FIX192): the repeat road over the
// same real closer / stage / contract wiring. The fire
// MISSES this time (the editor thread never processed
// it), the miss is noted back, and the next tick's
// repeat sends again through the same send-first road —
// while the adopted stage stands exactly as the fire
// left it: same seq in the stage and the contract (no
// new hold request rides a repeat), the suspicion
// tracker already taken, and the closer's stage and
// clock unmoved, so the grace still runs from the
// first send.
func TestFix192WiringRepeatStandsAdopted(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	var suspect bridgeSuspect
	var stage bridgeStage
	var cache fecTargetCache

	var sendTo []uintptr
	stageSeqAtRepeat, contractSeqAtRepeat := int64(-1), int64(-1)
	wasTo, wasAll := fecSendTo, fecSendAll
	fecSendTo = func(hwnd uintptr) bool {
		sendTo = append(sendTo, hwnd)
		if len(sendTo) == 2 {
			// The repeat's send: read the stage's and
			// the contract's seq as they stand NOW.
			stageSeqAtRepeat = stage.seq
			contractSeqAtRepeat = readBridgeContract(t).BridgeHoldSeq
			return true
		}
		return false
	}
	fecSendAll = func(int) bool { return false }
	defer func() { fecSendTo, fecSendAll = wasTo, wasAll }()

	// The excursion and the suspicion, as in the FIX191
	// wiring leg.
	cache.note(5, 4242)
	if act, _ := cl.tick(1000, 5, "live", true, true, true, windowState{fgIsPlayer: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the excursion tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectNone {
		t.Fatalf("the excursion tick's suspicion event = %v, want none", ev)
	}
	cache.note(5, 4242)
	if act, _ := cl.tick(1100, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the confirm's first tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectRequested {
		t.Fatalf("the suspicion event = %v, want requested", ev)
	}
	// The fire: the send goes first and MISSES; the
	// bookkeeping adopts the hold standing-only; the
	// miss is noted back into the closer.
	fireMs := int64(1100) + editorForegroundConfirmMs
	cache.note(5, 4242)
	act, _ := cl.tick(fireMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777})
	if act != closeFEC {
		t.Fatalf("the confirm's completion = %v, want closeFEC", act)
	}
	ack := runExitFire(func() bool {
		return closeAppSend(555, cache.hwndFor(5))
	}, func() {
		seq := suspect.take(5)
		if seq == 0 {
			seq = requestBridgeHold("")
		}
		stage.beginStanding(5, seq)
	})
	if ack {
		t.Fatal("the fire's send acked - this leg needs the miss")
	}
	if att := cl.noteFECResult(ack); att != 1 {
		t.Fatalf("the fire's attempt number = %d, want 1", att)
	}
	// The next tick: the repeat. It sends through the
	// same road (the cached handle) and lands.
	act, _ = cl.tick(fireMs+400, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777})
	if act != closeFECRepeat {
		t.Fatalf("the tick after the missed fire = %v, want closeFECRepeat", act)
	}
	ack = closeAppSend(555, cache.hwndFor(5))
	if !ack {
		t.Fatal("the repeat's send did not ack")
	}
	if att := cl.noteFECResult(ack); att != 2 {
		t.Fatalf("the repeat's attempt number = %d, want 2", att)
	}
	if len(sendTo) != 2 || sendTo[0] != 4242 || sendTo[1] != 4242 {
		t.Fatalf("the sends went to %v, want the cached handle twice", sendTo)
	}
	// The repeat rode over the adopted stage without
	// touching it: the stage's seq and the contract's
	// seq at the repeat's send are the fire's own.
	if stageSeqAtRepeat != 1 || contractSeqAtRepeat != 1 {
		t.Fatalf("at the repeat: stage seq %d, contract seq %d, want the adopted 1 / 1 (a new request would have moved them)", stageSeqAtRepeat, contractSeqAtRepeat)
	}
	if !stage.standing || stage.waiting {
		t.Fatalf("the stage = %+v, want standing and not waiting", stage)
	}
	// The closer kept the fire's stage and clock
	// through the repeat: the grace runs from the
	// first send, and the ladder proves it.
	if cl.stage != 1 || cl.actionAtMs != fireMs {
		t.Fatalf("the repeat moved the closer: stage %d, actionAtMs %d, want 1 / %d", cl.stage, cl.actionAtMs, fireMs)
	}
	if act, _ := cl.tick(fireMs+fecGraceMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeWMClose {
		t.Fatalf("at the FEC grace = %v, want closeWMClose", act)
	}
}

// ---- FIX175 legs: warm spawn, the suspicion stage,
// the load cover, and the diag mode seams. (FIX178
// moves the load cover's request to launch — the
// load stand — and adds the max-hold discipline
// legs below the lifecycle leg.) ----

// Leg: the spawn command line — the contract path,
// the watchdog pid, and --warm present exactly when
// the spawn is warm (bridge=lazy omits it, restoring
// the 1.1.59 cold spawn).
func TestBridgeSpawnArgs(t *testing.T) {
	path := swapBridgeContract(t, bridgeSeed)
	lazy := bridgeSpawnArgs(false)
	if len(lazy) != 3 || lazy[0] != path || lazy[1] != "--watchdog-pid" || lazy[2] != strconv.Itoa(os.Getpid()) {
		t.Fatalf("lazy args = %v, want [contract --watchdog-pid pid]", lazy)
	}
	warm := bridgeSpawnArgs(true)
	if len(warm) != 4 || warm[3] != "--warm" {
		t.Fatalf("warm args = %v, want the lazy args + --warm", warm)
	}
	for _, a := range lazy {
		if a == "--warm" {
			t.Fatalf("lazy args carry --warm: %v", lazy)
		}
	}
}

// Leg: the FIX175 gates' enablement laws — the
// suspicion stage and the load cover each stand only
// with a bridge spawned and their own seam unset;
// bridge=off disarms both.
func TestBridge175Gates(t *testing.T) {
	if !bridgeSuspectGateArmed(false, false, true) {
		t.Fatal("suspicion gate: spawned, not off, not confirm must arm")
	}
	if bridgeSuspectGateArmed(true, false, true) {
		t.Fatal("suspicion gate: bridge=off must disarm")
	}
	if bridgeSuspectGateArmed(false, true, true) {
		t.Fatal("suspicion gate: bridge=confirm must disarm (holds only on the fire, as in 1.1.59)")
	}
	if bridgeSuspectGateArmed(false, false, false) {
		t.Fatal("suspicion gate: no spawned bridge must disarm")
	}
	if !bridgeLoadGateArmed(false, false, true) {
		t.Fatal("load gate: spawned, not off, not noload must arm")
	}
	if bridgeLoadGateArmed(true, false, true) {
		t.Fatal("load gate: bridge=off must disarm")
	}
	if bridgeLoadGateArmed(false, true, true) {
		t.Fatal("load gate: bridge=noload must disarm")
	}
	if bridgeLoadGateArmed(false, false, false) {
		t.Fatal("load gate: no spawned bridge must disarm")
	}
}

// Leg: the diag mode keys parse (diag.go) — each
// names its own flag, they combine, bridge=off stands
// beside them (its dominance is the consumers' law),
// and a junk bridge value sets nothing.
func TestDiagBridgeModesParse(t *testing.T) {
	cases := []struct {
		body                       string
		lazy, confirm, noload, off bool
	}{
		{"bridge=lazy\n", true, false, false, false},
		{"bridge=confirm\n", false, true, false, false},
		{"bridge=noload\n", false, false, true, false},
		{"bridge=lazy\nbridge=noload\n", true, false, true, false},
		{"bridge=off\nbridge=lazy\n", true, false, false, true},
		{"bridge=fast\n", false, false, false, false},
		{"bridge=\n", false, false, false, false},
	}
	for _, tc := range cases {
		dir := t.TempDir()
		if err := os.WriteFile(filepath.Join(dir, "pvlds_diag.txt"), []byte(tc.body), 0644); err != nil {
			t.Fatal(err)
		}
		st := readDiag(dir)
		if st.bridgeLazy != tc.lazy || st.bridgeConfirm != tc.confirm || st.bridgeNoload != tc.noload || st.bridgeOff != tc.off {
			t.Fatalf("diag %q: got %+v, want lazy=%v confirm=%v noload=%v off=%v", tc.body, st, tc.lazy, tc.confirm, tc.noload, tc.off)
		}
	}
}

// Leg: the closer's suspicion reading — an armed
// session suspects on the confirm's first tick (the
// editor holding, the ladder unfired) and on the
// player window's disappearance; an unarmed session
// never suspects, and a fired ladder no longer does.
func TestCloserSuspicion(t *testing.T) {
	cl := &closer{}
	// Unarmed: no excursion yet — an editor foreground
	// is the spawn state continuing, not an exit.
	if _, _ = cl.tick(1000, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); cl.suspicion(true) {
		t.Fatal("an unarmed session must never suspect")
	}
	// The excursion arms it (sighted + player foreground).
	if act, _ := cl.tick(1100, 5, "live", true, true, true, windowState{fgIsPlayer: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the excursion tick acted: %v", act)
	}
	// The confirm's first tick: suspicion stands.
	if act, _ := cl.tick(1200, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the confirm's first tick acted: %v", act)
	}
	if !cl.suspicion(false) {
		t.Fatal("the confirm's first tick must suspect (editor road)")
	}
	// The foreground leaves the editor for a bystander
	// while the player window vanishes: the editor
	// road drops, the player-gone road stands.
	if act, _ := cl.tick(1300, 5, "live", true, true, true, windowState{}); act != closeNone {
		t.Fatalf("the bystander tick acted: %v", act)
	}
	if cl.suspicion(false) {
		t.Fatal("no editor hold and the player present must not suspect")
	}
	if !cl.suspicion(true) {
		t.Fatal("the player window gone in an armed session must suspect (player-gone road)")
	}
	// The confirm completes and the ladder fires: a
	// fired ladder no longer suspects.
	if act, _ := cl.tick(1400, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the fresh confirm's first tick acted: %v", act)
	}
	if act, _ := cl.tick(1400+editorForegroundConfirmMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeFEC {
		t.Fatalf("the confirm's completion = %v, want closeFEC", act)
	}
	if cl.suspicion(true) {
		t.Fatal("a fired ladder (stage > 0) must not suspect")
	}
}

// Leg (the wiring): the suspicion sequence in
// main.go's exact order — the closer ticks, the
// suspicion step reads the state its tick left, and
// on the fire the stage ADOPTS the suspicion hold:
// the request lands on the confirm's FIRST tick (a
// full confirm ahead of the fire), the contract's
// seq never moves at the fire, and the stage then
// waits and proceeds on the bridge's holding report
// for the adopted seq, exactly as in FIX174.
// (FIX191: the adoption itself is unchanged — it is
// the fire tick's bookkeeping now, after the send;
// the stage-wait tail below is the NC seam's
// restored order, flipped in-process.)
func TestBridgeSuspicionWiring(t *testing.T) {
	was191 := fix191BookworkFirst
	fix191BookworkFirst = true
	defer func() { fix191BookworkFirst = was191 }()
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	var suspect bridgeSuspect

	// The excursion (arming half b).
	if act, _ := cl.tick(1000, 5, "live", true, true, true, windowState{fgIsPlayer: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the excursion tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectNone {
		t.Fatalf("the excursion tick's suspicion event = %v, want none", ev)
	}
	// The confirm's first tick: the suspicion requests.
	if act, _ := cl.tick(1100, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the confirm's first tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectRequested {
		t.Fatalf("the suspicion event = %v, want requested", ev)
	}
	c := readBridgeContract(t)
	if !c.BridgeHold || c.BridgeHoldSeq != 1 {
		t.Fatalf("the suspicion hold does not stand ahead of the fire: %+v", c)
	}
	// Mid-confirm: the suspicion stands, no second request.
	if act, _ := cl.tick(1100+editorForegroundConfirmMs/2, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the mid-confirm tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectNone {
		t.Fatalf("the mid-confirm event = %v, want none (one request per episode)", ev)
	}
	// The fire: the wiring takes the suspicion hold —
	// adopted, the contract's seq unmoved.
	act, _ := cl.tick(1100+editorForegroundConfirmMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777})
	if act != closeFEC {
		t.Fatalf("the confirm's completion = %v, want closeFEC", act)
	}
	seq := suspect.take(5)
	if seq != 1 {
		t.Fatalf("the adoption took seq %d, want the suspicion hold's 1", seq)
	}
	if c := readBridgeContract(t); c.BridgeHoldSeq != 1 || !c.BridgeHold {
		t.Fatalf("the fire moved the contract's hold: %+v (a second request would restart the bridge's hold)", c)
	}
	var stage bridgeStage
	stage.begin(5, seq, 1100+editorForegroundConfirmMs)
	cl.stage = 0
	cl.actionAtMs = 0
	if got := stage.poll(1100+editorForegroundConfirmMs+400, true, bridgeHolding(seq, 99)); got != bridgeStageWait {
		t.Fatalf("the stage's first poll = %v, want wait", got)
	}
	if err := os.WriteFile(bridgeStatusPath(),
		[]byte(`{"state": "holding", "hold_seq": 1, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 4}`), 0644); err != nil {
		t.Fatal(err)
	}
	if got := stage.poll(1100+editorForegroundConfirmMs+800, true, bridgeHolding(seq, 99)); got != bridgeStageProceed {
		t.Fatalf("the holding poll = %v, want proceed", got)
	}
	if act, _ := cl.tick(1100+editorForegroundConfirmMs+800, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeFEC {
		t.Fatalf("the resumed tick = %v, want closeFEC (the send)", act)
	}
}

// Leg (the wiring, evaporation): the suspicion
// breaks before confirmation — the player retakes
// the foreground. The hold is cancelled, the closer
// never fires on the evaporated episode, and its
// watch resumes whole: a later editor hold starts a
// fresh confirm, suspects afresh (a new hold), and
// only its own completion fires.
func TestBridgeSuspicionEvaporation(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	var suspect bridgeSuspect
	if act, _ := cl.tick(1000, 5, "live", true, true, true, windowState{fgIsPlayer: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the excursion tick acted: %v", act)
	}
	if act, _ := cl.tick(1100, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the confirm's first tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectRequested {
		t.Fatalf("the suspicion event = %v, want requested", ev)
	}
	// The player retakes the foreground: evaporation.
	if act, _ := cl.tick(1500, 5, "live", true, true, true, windowState{fgIsPlayer: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the evaporation tick acted: %v", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectCancelled {
		t.Fatalf("the evaporation event = %v, want cancelled", ev)
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("the evaporation did not clear the hold: %+v", c)
	}
	// A fresh editor hold: a fresh confirm (no instant
	// fire on the evaporated episode's clock) and a
	// fresh suspicion hold under a new seq.
	if act, _ := cl.tick(1900, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the fresh confirm's first tick acted: %v (a stale confirm would have fired)", act)
	}
	if ev := suspect.observe(5, cl.suspicion(false), ""); ev != suspectRequested {
		t.Fatalf("the fresh suspicion event = %v, want requested", ev)
	}
	if c := readBridgeContract(t); c.BridgeHoldSeq != 2 {
		t.Fatalf("the fresh hold's seq = %d, want 2", c.BridgeHoldSeq)
	}
	if act, _ := cl.tick(1900+editorForegroundConfirmMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeFEC {
		t.Fatalf("the fresh confirm's completion = %v, want closeFEC (a new episode fires on its own confirm)", act)
	}
}

// Leg: the load stand's lifecycle in main.go's
// sequence (FIX178) — the take-up tick's sync (fresh
// exactly once per session), the request AT LAUNCH
// standing in the contract with its 120 s cap, NO
// request at the settle mark (the FIX175 road is
// gone: the post-take-up ticks move nothing), and
// the census cancels: the focus lock's end, the
// death road's, the disarm's (all the same
// endLoadHold), the supersession precision (a
// suspicion hold that bumped the seq during the
// load is not the stand's to kill), and the sync's
// abandoned-seq cancel.
func TestBridgeLoadHoldLifecycle(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	var lh bridgeLoadHold

	// The take-up tick: the sync latches the session
	// and reports it fresh — the caller's one-shot
	// cue. A second sync on the same session is
	// neither fresh nor abandoning.
	if ab, fresh := lh.sync(5); ab != 0 || !fresh {
		t.Fatalf("the take-up sync = (%d, %v), want (0, true)", ab, fresh)
	}
	if ab, fresh := lh.sync(5); ab != 0 || fresh {
		t.Fatalf("the second sync = (%d, %v), want (0, false)", ab, fresh)
	}
	// The request at launch (main.go's sequence,
	// gate armed): the stand stands with its cap.
	seq := requestLoadStand("")
	lh.begin(seq)
	c := readBridgeContract(t)
	if !c.BridgeHold || c.BridgeHoldSeq != seq {
		t.Fatalf("the load stand does not stand: %+v", c)
	}
	if c.BridgeMaxHoldMs != bridgeLoadMaxHoldMs {
		t.Fatalf("the load stand's cap = %d, want %d written with the request", c.BridgeMaxHoldMs, bridgeLoadMaxHoldMs)
	}
	// The settle mark: NO request is written there
	// any more. The ticks past the take-up sync to
	// the same session (not fresh) and the contract
	// stands exactly as the launch request left it —
	// same seq, same request stamp.
	if ab, fresh := lh.sync(5); ab != 0 || fresh {
		t.Fatalf("the settle-tick sync = (%d, %v), want (0, false)", ab, fresh)
	}
	if c2 := readBridgeContract(t); c2.BridgeHoldSeq != seq || c2.BridgeHoldUnixMs != c.BridgeHoldUnixMs || !c2.BridgeHold {
		t.Fatalf("a request was written at the settle: before %+v, after %+v", c, c2)
	}
	// The focus lock's cancel (the designed end).
	if got, wrote := endLoadHold(&lh); got != seq || !wrote {
		t.Fatalf("the lock's endLoadHold = (%d, %v), want (%d, true)", got, wrote, seq)
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("the lock's cancel did not clear the hold: %+v", c)
	}
	// The death road's cancel: same shape, next session.
	if _, fresh := lh.sync(6); !fresh {
		t.Fatal("session 6's take-up was not fresh")
	}
	seq = requestLoadStand("")
	lh.begin(seq)
	if got, wrote := endLoadHold(&lh); got != seq || !wrote {
		t.Fatalf("the death road's endLoadHold = (%d, %v), want (%d, true)", got, wrote, seq)
	}
	// The supersession precision: a suspicion request
	// during the load bumps the seq; the stand's end
	// then clears NOTHING (the standing hold is the
	// suspicion's, ended by its own law).
	if _, fresh := lh.sync(7); !fresh {
		t.Fatal("session 7's take-up was not fresh")
	}
	seq = requestLoadStand("")
	lh.begin(seq)
	suspectSeq := requestBridgeHold("")
	if suspectSeq == seq {
		t.Fatal("the suspicion request did not bump the seq")
	}
	if got, wrote := endLoadHold(&lh); got != seq || wrote {
		t.Fatalf("the superseded endLoadHold = (%d, %v), want (%d, false)", got, wrote, seq)
	}
	if c := readBridgeContract(t); !c.BridgeHold || c.BridgeHoldSeq != suspectSeq {
		t.Fatalf("the stand's cancel killed the suspicion's hold: %+v", c)
	}
	cancelBridgeHold() // the suspicion's own road, for a clean sheet
	// The sync's abandoned road: a session that moves
	// on under a standing stand leaves its seq for
	// the caller to cancel by number.
	if _, fresh := lh.sync(8); !fresh {
		t.Fatal("session 8's take-up was not fresh")
	}
	seq = requestLoadStand("")
	lh.begin(seq)
	ab, fresh := lh.sync(9)
	if ab != seq || !fresh {
		t.Fatalf("the sync = (%d, %v), want the standing (%d, true)", ab, fresh, seq)
	}
	if !cancelHoldSeq(ab) {
		t.Fatal("cancelHoldSeq did not clear the abandoned stand")
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("the abandoned stand still stands: %+v", c)
	}
	if lh.standing() {
		t.Fatal("the tracker did not reset onto the new session")
	}
}

// Leg (FIX178): the bridge_max_hold_ms discipline —
// every hold request writes the field deliberately,
// because the bridge latches its cap from the
// contract at hold start. A load stand's request
// carries the 120 s cap; an exit request zeroes a
// stale load value (the bridge reads 0 as its 45 s
// default), so an exit hold never inherits one.
func TestBridgeMaxHoldDiscipline(t *testing.T) {
	swapBridgeContract(t, `{
		"version": 2,
		"armed": true,
		"session_id": 5,
		"session_state": "live",
		"bridge_max_hold_ms": 120000
	}`)
	// A stale load cap stands in the file; an exit
	// request must not leave it for the bridge to
	// latch onto the exit hold.
	requestBridgeHold("")
	if c := readBridgeContract(t); c.BridgeMaxHoldMs != 0 {
		t.Fatalf("the exit request left the cap at %d, want 0 (the bridge's default)", c.BridgeMaxHoldMs)
	}
	// A load stand's request writes its cap in the
	// same write that stands the hold.
	seq := requestLoadStand("")
	c := readBridgeContract(t)
	if !c.BridgeHold || c.BridgeHoldSeq != seq || c.BridgeMaxHoldMs != bridgeLoadMaxHoldMs {
		t.Fatalf("the load stand did not carry its cap: %+v", c)
	}
	if bridgeLoadMaxHoldMs != 120000 {
		t.Fatalf("the load cap = %d, want 120000 (the brief's 120 s)", bridgeLoadMaxHoldMs)
	}
	// And an exit request after it zeroes it again.
	requestBridgeHold("")
	if c := readBridgeContract(t); c.BridgeMaxHoldMs != 0 {
		t.Fatalf("the exit request after a load stand left the cap at %d, want 0", c.BridgeMaxHoldMs)
	}
}

// Leg (the wiring, evaporation): the editor loses the
// foreground during the wait — the exit is not
// standing. The stage evaporates, the cancel clears
// the contract's hold, and the resumed closer watch
// restarts its confirm from the new editor hold (no
// instant re-fire on a stale confirm).
func TestBridgeStageWiringEvaporation(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	cl := &closer{}
	fireMs := fireCloser(t, cl, 5)
	seq := requestBridgeHold("")
	var stage bridgeStage
	stage.begin(5, seq, fireMs)
	cl.stage = 0
	cl.actionAtMs = 0
	if got := stage.poll(fireMs+400, false, bridgeHolding(seq, 99)); got != bridgeStageEvaporate {
		t.Fatalf("the evaporation poll = %v, want evaporate", got)
	}
	cancelBridgeHold()
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("the cancel did not clear the hold: %+v", c)
	}
	// The resumed watch: a non-editor tick acts on
	// nothing, and a fresh editor hold starts a fresh
	// confirm (the pre-fire editorSinceMs was reset by
	// the non-editor tick, as the closer's law says).
	if act, _ := cl.tick(fireMs+400, 5, "live", true, true, true, windowState{fgIsPlayer: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the resumed non-editor tick acted: %v", act)
	}
	if act, _ := cl.tick(fireMs+800, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeNone {
		t.Fatalf("the fresh confirm's first tick acted: %v", act)
	}
	if act, _ := cl.tick(fireMs+800+editorForegroundConfirmMs, 5, "live", true, true, true, windowState{fgIsEditor: true, playerHWND: 777}); act != closeFEC {
		t.Fatalf("the fresh confirm's completion = %v, want closeFEC (a later exit is a new episode)", act)
	}
}

// ---- FIX179 legs: the recycle — the stale-status
// guard, the hold-end observer, the recycle gate and
// latch, the start census's law, and the recycle
// mechanics against real processes. ----

// Leg (FIX179): the stale-status guard — a status
// counts as holding only when it names the bridge
// process the reader answers for. The recycled-away
// process's last status (the file stands exactly as
// it left it until the replacement writes its own)
// must never satisfy a new hold's wait; a status not
// yet written reads as not-holding.
func TestBridgeHoldingStalePID(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	status := func(body string) {
		if err := os.WriteFile(bridgeStatusPath(), []byte(body), 0644); err != nil {
			t.Fatal(err)
		}
	}
	// No status file at all: not holding, any pid.
	if bridgeHolding(1, 99) {
		t.Fatal("holding with no status file at all")
	}
	status(`{"state": "holding", "hold_seq": 1, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 3}`)
	if !bridgeHolding(1, 99) {
		t.Fatal("not holding on the current bridge's own holding status")
	}
	// The same file, read for a run whose bridge is a
	// DIFFERENT process (the recycle's replacement):
	// the dead process's word is void.
	if bridgeHolding(1, 100) {
		t.Fatal("holding on a recycled-away process's status (pid 99, the run's bridge is 100)")
	}
	// No pid discipline (pid 0) keeps the plain law.
	if !bridgeHolding(1, 0) {
		t.Fatal("pid 0 must impose no pid discipline")
	}
	// The run's own reading, through bridgeRun.
	if !(&bridgeRun{pid: 99}).holding(1) {
		t.Fatal("bridgeRun.holding lost the current bridge's status")
	}
	if (&bridgeRun{pid: 100}).holding(1) {
		t.Fatal("bridgeRun.holding accepted the recycled-away bridge's status")
	}
	// The file removed (not yet written by the fresh
	// bridge): not holding.
	if err := os.Remove(bridgeStatusPath()); err != nil {
		t.Fatal(err)
	}
	if bridgeHolding(1, 100) {
		t.Fatal("holding on a not-yet-written status")
	}
}

// Leg (FIX179): the observer's reading law — a hold
// is over at the bridge when the status carries its
// seq in a post-hold state; a hold in force, another
// seq's story, and the seq-0 start write end nothing.
func TestBridgeStatusEndsHold(t *testing.T) {
	for _, state := range []string{"idle", "failed", "exited"} {
		if !bridgeStatusEndsHold(bridgeStatus{State: state, HoldSeq: 7}, 7) {
			t.Fatalf("state %q for the seq must end the hold", state)
		}
	}
	for _, state := range []string{"starting", "holding", ""} {
		if bridgeStatusEndsHold(bridgeStatus{State: state, HoldSeq: 7}, 7) {
			t.Fatalf("state %q is a hold in force and must end nothing", state)
		}
	}
	if bridgeStatusEndsHold(bridgeStatus{State: "idle", HoldSeq: 8}, 7) {
		t.Fatal("another seq's end must not end this hold")
	}
	if bridgeStatusEndsHold(bridgeStatus{State: "idle", HoldSeq: 0}, 0) {
		t.Fatal("the seq-0 start write must end nothing")
	}
}

// Leg (FIX179, the wiring): the hold-end observer
// closes out the ends the bridge wrote itself —
// the tracker forgets, the contract's hold clears
// seq-precisely, the end is reported with the
// bridge's own why — for each of the three
// trackers; a hold still in force ends nothing,
// and a stage still WAITING on its seq is skipped
// (its poll and deadline own that window).
func TestObserveBridgeEnds(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	var load bridgeLoadHold
	var stage bridgeStage
	var suspect bridgeSuspect
	status := func(body string) {
		if err := os.WriteFile(bridgeStatusPath(), []byte(body), 0644); err != nil {
			t.Fatal(err)
		}
	}
	// A status for a hold nobody tracks ends nothing.
	status(`{"state": "idle", "hold_seq": 9, "why": "released: safety cap", "pid": 99, "updated_unix_ms": 1}`)
	if ends := observeBridgeEnds(&load, &stage, &suspect); len(ends) != 0 {
		t.Fatalf("an untracked seq ended: %+v", ends)
	}
	// The load stand, ended at the bridge by its cap.
	if _, fresh := load.sync(5); !fresh {
		t.Fatal("session 5's take-up was not fresh")
	}
	seq := requestLoadStand("")
	load.begin(seq)
	// Still in force at the bridge: nothing ends.
	status(`{"state": "holding", "hold_seq": ` + strconv.FormatInt(seq, 10) + `, "why": "first frame submitted", "pid": 99, "updated_unix_ms": 2}`)
	if ends := observeBridgeEnds(&load, &stage, &suspect); len(ends) != 0 {
		t.Fatalf("a standing hold ended: %+v", ends)
	}
	status(`{"state": "idle", "hold_seq": ` + strconv.FormatInt(seq, 10) + `, "why": "released: safety cap", "pid": 99, "updated_unix_ms": 3}`)
	ends := observeBridgeEnds(&load, &stage, &suspect)
	if len(ends) != 1 || ends[0].seq != seq || ends[0].kind != "load stand" || ends[0].why != "released: safety cap" {
		t.Fatalf("the stand's bridge-side end = %+v, want the one cap end with the bridge's why", ends)
	}
	if load.standing() {
		t.Fatal("the tracker still stands the ended stand")
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("the observer did not clear the finished stand from the contract (a fresh bridge would resurrect it): %+v", c)
	}
	// The same status read again: nothing left to end.
	if ends := observeBridgeEnds(&load, &stage, &suspect); len(ends) != 0 {
		t.Fatalf("the ended stand ended twice: %+v", ends)
	}
	// The exit hold: while the stage WAITS, the
	// observer skips its seq; once the wait is over
	// (here, the session died under it — endWait),
	// the bridge's room-stamp end closes it out.
	seq = requestBridgeHold("")
	stage.begin(5, seq, 1000)
	status(`{"state": "idle", "hold_seq": ` + strconv.FormatInt(seq, 10) + `, "why": "released: room focused", "pid": 99, "updated_unix_ms": 4}`)
	if ends := observeBridgeEnds(&load, &stage, &suspect); len(ends) != 0 {
		t.Fatalf("the observer ended a hold the stage is still waiting on: %+v", ends)
	}
	stage.endWait()
	ends = observeBridgeEnds(&load, &stage, &suspect)
	if len(ends) != 1 || ends[0].seq != seq || ends[0].kind != "exit hold" || ends[0].why != "released: room focused" {
		t.Fatalf("the exit hold's bridge-side end = %+v, want the one room-stamp end", ends)
	}
	if stage.standing {
		t.Fatal("the stage still stands the ended exit hold")
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("the observer did not clear the finished exit hold: %+v", c)
	}
	// The suspicion hold covering a return, ended by
	// the room stamp: the tracker resets whole.
	if ev := suspect.observe(5, true, ""); ev != suspectRequested {
		t.Fatalf("the suspicion event = %v, want requested", ev)
	}
	seq = suspect.seqStanding()
	status(`{"state": "idle", "hold_seq": ` + strconv.FormatInt(seq, 10) + `, "why": "released: room focused", "pid": 99, "updated_unix_ms": 5}`)
	ends = observeBridgeEnds(&load, &stage, &suspect)
	if len(ends) != 1 || ends[0].seq != seq || ends[0].kind != "suspicion hold" {
		t.Fatalf("the suspicion hold's bridge-side end = %+v, want the one end", ends)
	}
	if suspect.standing || suspect.seqStanding() != 0 {
		t.Fatal("the suspicion tracker did not reset on its hold's end")
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("the observer did not clear the finished suspicion hold: %+v", c)
	}
}

// Leg (FIX179): the recycle gate's law — clear only
// when NO hold is wanted anywhere — and the latch:
// the first ask's reason stands, a blocked service
// leaves the latch standing, a clear service
// consumes it (here against a run with no bridge:
// the recycle itself is a no-op, the latch is not).
func TestBridgeRecycleGateAndLatch(t *testing.T) {
	if !bridgeRecycleClear(false, false, false, false, false) {
		t.Fatal("no hold wanted anywhere must be clear")
	}
	for i, one := range []struct{ a, b, c, d, e bool }{
		{true, false, false, false, false}, // the contract requests a hold
		{false, true, false, false, false}, // the stage waits
		{false, false, true, false, false}, // the stage stands behind a hold
		{false, false, false, true, false}, // a suspicion hold stands
		{false, false, false, false, true}, // a load stand stands
	} {
		if bridgeRecycleClear(one.a, one.b, one.c, one.d, one.e) {
			t.Fatalf("case %d: a wanted hold must defer the recycle", i)
		}
	}
	var r bridgeRecycle
	var run bridgeRun // no bridge: the recycle no-ops
	r.ask("the first road")
	r.ask("the second road")
	if !r.pending || r.why != "the first road" {
		t.Fatalf("the latch = %+v, want pending with the first reason", r)
	}
	r.service(&run, false)
	if !r.pending {
		t.Fatal("a blocked service consumed the latch")
	}
	r.service(&run, true)
	if r.pending {
		t.Fatal("a clear service left the latch standing")
	}
	if run.live || run.pid != 0 {
		t.Fatalf("the bridgeless run gained a bridge from a no-op recycle: %+v", run)
	}
}

// Leg (FIX179, hardened by FIX181, the inherited
// hold by FIX182): the start census's law — spawn
// with no bridge running; adopt an awake bridge
// (idle or failed: the states that prove its loop
// turned after its last hold); clear a wedged one
// (unreadable status, a status naming a dead pid,
// an exited word, a hold the contract no longer
// requests, a hold whose room stamp already passed,
// a hold past its bound); and INHERIT the one
// provably-live shape — a hold the contract still
// requests whose stamp has not passed and whose
// bound has not expired: a return still in flight,
// whose card must not be dropped mid-return.
// Sessions 542-546's parked bridge is the stamp-
// passed case; FIX181 cleared the in-flight case
// too, and 1.1.66's field showed what that costs.
func TestDecideBridgeStart(t *testing.T) {
	req := int64(1796500000000) // the standing hold's request time
	st := func(state string, pid int, seq, updated int64) *bridgeStatus {
		return &bridgeStatus{State: state, PID: pid, HoldSeq: seq, UpdatedUnixMs: updated}
	}
	holdC := func(seq, stamp, cap int64) *Contract {
		return &Contract{BridgeHold: true, BridgeHoldSeq: seq, BridgeHoldUnixMs: req, BridgeMaxHoldMs: cap, RoomFocusedUnixMs: stamp}
	}
	cases := []struct {
		name string
		st   *bridgeStatus
		live []int
		c    *Contract
		now  int64
		want bridgeStartDecision
	}{
		{"no bridge running", nil, nil, nil, req, bridgeStartSpawn},
		{"unreadable status", nil, []int{99}, nil, req, bridgeStartClear},
		{"status names a dead pid", st("idle", 55, 0, req), []int{99}, nil, req, bridgeStartClear},
		{"idle and awake", st("idle", 99, 0, req-3600000), []int{99}, nil, req, bridgeStartAdopt},
		{"failed and awake", st("failed", 99, 4, req-5000), []int{99}, nil, req, bridgeStartAdopt},
		{"exited word, live process", st("exited", 99, 4, req), []int{99}, nil, req, bridgeStartClear},
		{"mid-hold, no contract to read", st("holding", 99, 3, req), []int{99}, nil, req + 1000, bridgeStartClear},
		{"mid-hold, the contract requests another seq", st("holding", 99, 3, req), []int{99}, holdC(4, 0, 0), req + 1000, bridgeStartClear},
		{"mid-hold, no hold stands in the contract", st("holding", 99, 3, req), []int{99}, &Contract{}, req + 1000, bridgeStartClear},
		{"mid-hold, the stamp already passed", st("holding", 99, 3, req), []int{99}, holdC(3, req+2000, 0), req + 3000, bridgeStartClear},
		{"mid-hold, past the bound", st("holding", 99, 3, req), []int{99}, holdC(3, 0, 0), req + bridgeDefaultMaxHoldMs + bridgeExitHoldGraceMs + 1, bridgeStartClear},
		{"mid-hold, the return still in flight", st("holding", 99, 3, req), []int{99}, holdC(3, 0, 0), req + 5000, bridgeStartInherit},
		{"starting a hold, the return still in flight", st("starting", 99, 3, req), []int{99}, holdC(3, 0, 0), req + 5000, bridgeStartInherit},
		{"mid-hold, the stamp at the request is not a pass", st("holding", 99, 3, req), []int{99}, holdC(3, req, 0), req + 5000, bridgeStartInherit},
		{"mid-hold, a written cap outlasts the default bound", st("holding", 99, 3, req), []int{99}, holdC(3, 0, bridgeLoadMaxHoldMs), req + bridgeDefaultMaxHoldMs + bridgeExitHoldGraceMs + 1000, bridgeStartInherit},
		{"starting, an hour old and unrequested", st("starting", 99, 3, req-3600000), []int{99}, nil, req, bridgeStartClear},
	}
	for _, tc := range cases {
		got, pid, why := decideBridgeStart(tc.st, tc.live, tc.c, tc.now)
		if got != tc.want {
			t.Fatalf("%s: decision = %v, want %v (why: %s)", tc.name, got, tc.want, why)
		}
		if tc.want != bridgeStartSpawn && pid != 99 {
			t.Fatalf("%s: the verdict named pid %d, want 99", tc.name, pid)
		}
		if why == "" {
			t.Fatalf("%s: the verdict gave no reason", tc.name)
		}
	}
}

// Leg (FIX182): the stamp watch — the watchdog-side
// end of an exit hold that stands across its return.
// (FIX181's end-at-completion helper is gone with
// its call sites: no road cancels at a completion
// any more, and this watch is the only watchdog-side
// end.) The watch finishes a tracked hold — the
// stage's, the suspicion stage's, or an inherited
// one — when the room stamp passes the hold's
// request or when the bound (cap + grace) expires,
// clears the contract seq-precisely, and forgets
// the tracker. Not due, superseded, and still-
// waiting shapes leave everything exactly as it
// stands; an inherited hold a newer request
// superseded is simply unwatched, its replacement
// untouched.
func TestObserveExitHoldFinish(t *testing.T) {
	req := int64(1796500000000)
	seedWith := func(seq, stamp, cap int64) string {
		return `{"version": 2, "armed": true, "session_id": 5, "session_state": "live", ` +
			`"bridge_hold": true, "bridge_hold_seq": ` + strconv.FormatInt(seq, 10) +
			`, "bridge_hold_unix_ms": ` + strconv.FormatInt(req, 10) +
			`, "bridge_max_hold_ms": ` + strconv.FormatInt(cap, 10) +
			`, "room_focused_unix_ms": ` + strconv.FormatInt(stamp, 10) + `}`
	}
	watch := func(stage *bridgeStage, suspect *bridgeSuspect, inherited *bridgeInheritedHold, now int64) []bridgeHoldEnd {
		return observeExitHoldFinish(readBridgeContract(t), stage, suspect, inherited, now)
	}
	noInherited := func() *bridgeInheritedHold { return &bridgeInheritedHold{} }

	// The stage owns the hold; the stamp passes.
	swapBridgeContract(t, seedWith(7, req+9000, 0))
	var stage bridgeStage
	stage.begin(5, 7, req)
	stage.waiting = false // the wait already resolved (proceed)
	var suspect bridgeSuspect
	ends := watch(&stage, &suspect, noInherited(), req+10000)
	if len(ends) != 1 || ends[0].seq != 7 || ends[0].kind != "exit hold" {
		t.Fatalf("stage/stamp: ends = %+v, want the stage's seq 7", ends)
	}
	if stage.standing {
		t.Fatal("stage/stamp: the stage still stands behind the finished hold")
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("stage/stamp: the contract still requests the hold: %+v", c)
	}

	// The suspicion stage owns the hold; the stamp passes.
	swapBridgeContract(t, seedWith(8, req+9000, 0))
	stage = bridgeStage{}
	suspect = bridgeSuspect{sessionID: 5, seq: 8, standing: true}
	ends = watch(&stage, &suspect, noInherited(), req+10000)
	if len(ends) != 1 || ends[0].seq != 8 || ends[0].kind != "suspicion hold" {
		t.Fatalf("suspect/stamp: ends = %+v, want the suspicion hold's seq 8", ends)
	}
	if suspect.standing || suspect.seq != 0 {
		t.Fatalf("suspect/stamp: the suspicion tracker still stands: %+v", suspect)
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("suspect/stamp: the contract still requests the hold: %+v", c)
	}

	// The bound: the stamp never passes (an older
	// room's stamp stands), the cap and grace run out.
	swapBridgeContract(t, seedWith(7, req-5000, 0))
	stage = bridgeStage{}
	stage.begin(5, 7, req)
	stage.waiting = false
	suspect = bridgeSuspect{}
	ends = watch(&stage, &suspect, noInherited(), req+bridgeDefaultMaxHoldMs+bridgeExitHoldGraceMs+1)
	if len(ends) != 1 || ends[0].seq != 7 || !strings.Contains(ends[0].why, "bound") {
		t.Fatalf("bound: ends = %+v, want seq 7 at the bound", ends)
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("bound: the contract still requests the hold: %+v", c)
	}

	// Not due: the stamp is pending and the bound is
	// far off — nothing finishes, nothing is touched.
	swapBridgeContract(t, seedWith(7, req-5000, 0))
	stage = bridgeStage{}
	stage.begin(5, 7, req)
	stage.waiting = false
	ends = watch(&stage, &suspect, noInherited(), req+10000)
	if len(ends) != 0 || !stage.standing {
		t.Fatalf("not due: ends = %+v, stage standing = %v; want silence and the hold standing", ends, stage.standing)
	}
	if c := readBridgeContract(t); !c.BridgeHold || c.BridgeHoldSeq != 7 {
		t.Fatalf("not due: the contract was touched: %+v", c)
	}

	// A written cap outlasts the default bound: at
	// the default bound's far side the hold is not
	// due; past the written cap + grace it is.
	swapBridgeContract(t, seedWith(7, req-5000, bridgeLoadMaxHoldMs))
	ends = watch(&stage, &suspect, noInherited(), req+bridgeDefaultMaxHoldMs+bridgeExitHoldGraceMs+1000)
	if len(ends) != 0 || !stage.standing {
		t.Fatalf("written cap: ends = %+v at the default bound; want the hold standing under its written cap", ends)
	}
	ends = watch(&stage, &suspect, noInherited(), req+bridgeLoadMaxHoldMs+bridgeExitHoldGraceMs+1)
	if len(ends) != 1 || ends[0].seq != 7 {
		t.Fatalf("written cap: ends = %+v past the written bound, want seq 7", ends)
	}

	// Superseded: the tracker names seq 7, the
	// contract stands at seq 9 — the watch finishes
	// nothing; the newer hold is not its to kill,
	// and the stale tracker is another road's story.
	swapBridgeContract(t, seedWith(9, req+9000, 0))
	stage = bridgeStage{}
	stage.begin(5, 7, req)
	stage.waiting = false
	ends = watch(&stage, &suspect, noInherited(), req+10000)
	if len(ends) != 0 {
		t.Fatalf("superseded: ends = %+v, want none", ends)
	}
	if c := readBridgeContract(t); !c.BridgeHold || c.BridgeHoldSeq != 9 {
		t.Fatalf("superseded: the newer hold was touched: %+v", c)
	}

	// The stage is still WAITING on its hold: the
	// watch skips it even with the stamp passed —
	// the stage's poll owns that window.
	swapBridgeContract(t, seedWith(7, req+9000, 0))
	stage = bridgeStage{}
	stage.begin(5, 7, req) // waiting stands true
	ends = watch(&stage, &suspect, noInherited(), req+10000)
	if len(ends) != 0 || !stage.standing {
		t.Fatalf("waiting: ends = %+v, standing = %v; want the watch silent", ends, stage.standing)
	}

	// Inherited: the stamp passes — the hold is
	// finished and the tracker cleared.
	swapBridgeContract(t, seedWith(7, req+9000, 0))
	stage = bridgeStage{}
	inherited := &bridgeInheritedHold{seq: 7}
	ends = watch(&stage, &suspect, inherited, req+10000)
	if len(ends) != 1 || ends[0].seq != 7 || ends[0].kind != "inherited hold" {
		t.Fatalf("inherited/stamp: ends = %+v, want the inherited seq 7", ends)
	}
	if inherited.standing() {
		t.Fatal("inherited/stamp: the inherited tracker still stands")
	}
	if c := readBridgeContract(t); c.BridgeHold {
		t.Fatalf("inherited/stamp: the contract still requests the hold: %+v", c)
	}

	// Inherited: the bound fires.
	swapBridgeContract(t, seedWith(7, req-5000, 0))
	inherited = &bridgeInheritedHold{seq: 7}
	ends = watch(&stage, &suspect, inherited, req+bridgeDefaultMaxHoldMs+bridgeExitHoldGraceMs+1)
	if len(ends) != 1 || ends[0].seq != 7 || !strings.Contains(ends[0].why, "bound") {
		t.Fatalf("inherited/bound: ends = %+v, want seq 7 at the bound", ends)
	}
	if inherited.standing() {
		t.Fatal("inherited/bound: the inherited tracker still stands")
	}

	// Inherited, superseded: this run's newer hold
	// (seq 9) replaced it — the watch ends, the
	// tracker clears, and the newer hold stands
	// exactly as it was.
	swapBridgeContract(t, seedWith(9, req+9000, 0))
	inherited = &bridgeInheritedHold{seq: 7}
	ends = watch(&stage, &suspect, inherited, req+10000)
	if len(ends) != 1 || ends[0].seq != 7 || ends[0].kind != "inherited hold" {
		t.Fatalf("inherited/superseded: ends = %+v, want the inherited seq 7 unwatched", ends)
	}
	if inherited.standing() {
		t.Fatal("inherited/superseded: the inherited tracker still stands")
	}
	if c := readBridgeContract(t); !c.BridgeHold || c.BridgeHoldSeq != 9 {
		t.Fatalf("inherited/superseded: the newer hold was touched: %+v", c)
	}

	// Nothing tracked, nothing finishes.
	swapBridgeContract(t, seedWith(5, req+9000, 0))
	stage = bridgeStage{}
	suspect = bridgeSuspect{}
	ends = watch(&stage, &suspect, noInherited(), req+10000)
	if len(ends) != 0 {
		t.Fatalf("none tracked: ends = %+v, want none", ends)
	}
	if c := readBridgeContract(t); !c.BridgeHold || c.BridgeHoldSeq != 5 {
		t.Fatalf("none tracked: the contract was touched: %+v", c)
	}
}

// Leg (FIX179, the mechanics): the recycle against
// real processes — a fake bridge (a script that
// sleeps) is spawned by the run, terminated by the
// recycle, and replaced by a fresh process in the
// same mode; and the dead process's standing
// "holding" status, still on disk exactly as it
// left it, does not satisfy the run's holding read
// for the replacement. Linux bench only (the fake
// is a shell script; the production bridge is a
// Windows exe and never runs here).
func TestBridgeRecycleMechanics(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("the fake bridge is a shell script")
	}
	swapBridgeContract(t, bridgeSeed)
	dir := t.TempDir()
	fake := filepath.Join(dir, "pvlds_bridge.exe")
	if err := os.WriteFile(fake, []byte("#!/bin/sh\nexec sleep 60\n"), 0755); err != nil {
		t.Fatal(err)
	}
	oldOverride := bridgeExePathOverride
	bridgeExePathOverride = fake
	t.Cleanup(func() { bridgeExePathOverride = oldOverride })

	var run bridgeRun
	run.ensureSpawned(true)
	if !run.live || run.pid <= 0 || !processAlive(run.pid) {
		t.Fatalf("the run's spawn did not stand a live fake bridge: %+v", run)
	}
	first := run.pid
	t.Cleanup(func() {
		if run.pid > 0 {
			terminateProcess(run.pid)
		}
	})
	// The fake bridge's word: holding, for seq 1,
	// under its own pid — the run reads it as holding.
	body := `{"state": "holding", "hold_seq": 1, "why": "first frame submitted", "pid": ` +
		strconv.Itoa(first) + `, "updated_unix_ms": 3}`
	if err := os.WriteFile(bridgeStatusPath(), []byte(body), 0644); err != nil {
		t.Fatal(err)
	}
	if !run.holding(1) {
		t.Fatal("the run does not read its own bridge's holding status")
	}
	// The recycle: the old process dies, a fresh one
	// stands in its place.
	run.recycleNow("the mechanics leg")
	if processAlive(first) {
		t.Fatalf("the recycled-away bridge (pid %d) is still alive", first)
	}
	if !run.live || run.pid <= 0 || run.pid == first || !processAlive(run.pid) {
		t.Fatalf("the recycle did not stand a fresh bridge: %+v", run)
	}
	// The dead process's status still stands on disk
	// — and the run must not read it as holding.
	if run.holding(1) {
		t.Fatal("the recycled-away bridge's stale status satisfied the holding read")
	}
	// A second recycle from the replacement works
	// the same way (the next episode's bridge is
	// again one that has never been parked).
	second := run.pid
	run.recycleNow("the mechanics leg, again")
	if processAlive(second) || !run.live || run.pid == second || !processAlive(run.pid) {
		t.Fatalf("the second recycle misbehaved: %+v", run)
	}
}

// Leg (FIX180): the launcher's art field round-trips
// through the Go writer's shape — marshal carries
// the key, unmarshal reads it back — and a merged
// write by the watchdog (the hold request itself)
// carries the field through untouched: this side
// reads game_card_art_path, it never originates or
// clears it.
func TestGameCardArtFieldRoundTrip(t *testing.T) {
	c := &Contract{Version: 2, Armed: true, GameCardArtPath: `C:\cards\pharaoh.png`}
	out, err := json.Marshal(c)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(out), `"game_card_art_path"`) {
		t.Fatalf("the written contract lacks game_card_art_path: %s", out)
	}
	var back Contract
	if err := json.Unmarshal(out, &back); err != nil {
		t.Fatal(err)
	}
	if back.GameCardArtPath != c.GameCardArtPath {
		t.Fatalf("the round-trip lost the art field: %+v", back)
	}
	swapBridgeContract(t, `{
		"version": 2,
		"armed": true,
		"session_id": 5,
		"session_state": "live",
		"game_card_art_path": "C:/cards/pharaoh.png"
	}`)
	writeContractMerged(func(mc *Contract) {
		mc.GamePID = 4242 // an unrelated watchdog write
	})
	got := readBridgeContract(t)
	if got.GamePID != 4242 {
		t.Fatalf("the merged write did not land: %+v", got)
	}
	if got.GameCardArtPath != "C:/cards/pharaoh.png" {
		t.Fatalf("the merged write clobbered the launcher's art field: %+v", got)
	}
}

// Leg (FIX180): the carry — a hold request copies
// the contract's game_card_art_path into
// bridge_card_path, at BOTH ends of the session:
// the load stand (the entering table) and the exit
// hold (the leaving table, the same game). The
// launcher's field itself stands untouched by
// either request, and the exit request after the
// stand copies it again — no hold inherits, every
// request writes deliberately.
func TestBridgeCardArtCarry(t *testing.T) {
	swapBridgeContract(t, `{
		"version": 2,
		"armed": true,
		"session_id": 5,
		"session_state": "loading",
		"game_card_art_path": "C:/Users/x/AppData/Roaming/Godot/app_userdata/PVLDS/pvlds_bridge_card.png"
	}`)
	c := readBridgeContract(t)
	art := cardPathForHold(c, false)
	if art != c.GameCardArtPath || art == "" {
		t.Fatalf("cardPathForHold = %q, want the contract's art field", art)
	}
	// The load stand (main.go's take-up sequence).
	seq := requestLoadStand(art)
	got := readBridgeContract(t)
	if !got.BridgeHold || got.BridgeHoldSeq != seq {
		t.Fatalf("the load stand does not stand: %+v", got)
	}
	if got.BridgeCardPath != art {
		t.Fatalf("the load stand's card path = %q, want the game's art %q", got.BridgeCardPath, art)
	}
	if got.GameCardArtPath != art {
		t.Fatalf("the load stand's request clobbered the launcher's field: %+v", got)
	}
	cancelBridgeHold()
	// The exit hold (the stage's fresh request).
	seq = requestBridgeHold(cardPathForHold(readBridgeContract(t), false))
	got = readBridgeContract(t)
	if !got.BridgeHold || got.BridgeHoldSeq != seq {
		t.Fatalf("the exit hold does not stand: %+v", got)
	}
	if got.BridgeCardPath != art {
		t.Fatalf("the exit hold's card path = %q, want the game's art %q", got.BridgeCardPath, art)
	}
	if got.GameCardArtPath != art {
		t.Fatalf("the exit request clobbered the launcher's field: %+v", got)
	}
}

// Leg (FIX180): empty stays empty — a game with no
// art (the launcher's field absent or empty) puts
// an empty bridge_card_path on both requests: the
// plain dark card, exactly as before this round.
func TestBridgeCardArtEmptyStaysEmpty(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	if got := cardPathForHold(readBridgeContract(t), false); got != "" {
		t.Fatalf("cardPathForHold on an artless contract = %q, want empty", got)
	}
	requestLoadStand(cardPathForHold(readBridgeContract(t), false))
	if got := readBridgeContract(t); got.BridgeCardPath != "" {
		t.Fatalf("the artless load stand carried a card path: %+v", got)
	}
	requestBridgeHold(cardPathForHold(readBridgeContract(t), false))
	if got := readBridgeContract(t); got.BridgeCardPath != "" {
		t.Fatalf("the artless exit hold carried a card path: %+v", got)
	}
}

// Leg (FIX180): the noart seam — cardPathForHold
// under the latch answers "" however much art the
// contract carries, and a request written from that
// answer stands the hold with an empty card path:
// the plain dark card, the hold itself untouched.
// The decision's other faces: no latch -> the art;
// no contract -> empty.
func TestBridgeCardArtNoartSeam(t *testing.T) {
	swapBridgeContract(t, `{
		"version": 2,
		"armed": true,
		"session_id": 5,
		"session_state": "live",
		"game_card_art_path": "C:/cards/pharaoh.png"
	}`)
	c := readBridgeContract(t)
	if got := cardPathForHold(c, true); got != "" {
		t.Fatalf("cardPathForHold under noart = %q, want empty", got)
	}
	if got := cardPathForHold(c, false); got != "C:/cards/pharaoh.png" {
		t.Fatalf("cardPathForHold without the latch = %q, want the art", got)
	}
	if got := cardPathForHold(nil, false); got != "" {
		t.Fatalf("cardPathForHold on no contract = %q, want empty", got)
	}
	seq := requestBridgeHold(cardPathForHold(c, true))
	got := readBridgeContract(t)
	if !got.BridgeHold || got.BridgeHoldSeq != seq {
		t.Fatalf("the noart exit hold does not stand: %+v", got)
	}
	if got.BridgeCardPath != "" {
		t.Fatalf("the noart hold carried a card path: %+v", got)
	}
	if got.GameCardArtPath != "C:/cards/pharaoh.png" {
		t.Fatalf("the noart request touched the launcher's field: %+v", got)
	}
}

// Leg (FIX180): the suspicion stage's request
// carries the art like every other hold — the
// caller hands observe() its cardPathForHold answer
// and the standing request wears it (this is the
// hold the exit stage later adopts, so its face is
// set at this write and no other).
func TestBridgeSuspicionCarriesCardArt(t *testing.T) {
	swapBridgeContract(t, bridgeSeed)
	var suspect bridgeSuspect
	if ev := suspect.observe(5, true, "C:/cards/pharaoh.png"); ev != suspectRequested {
		t.Fatalf("observe = %v, want suspectRequested", ev)
	}
	got := readBridgeContract(t)
	if !got.BridgeHold || got.BridgeCardPath != "C:/cards/pharaoh.png" {
		t.Fatalf("the suspicion hold's card path = %q, want the art: %+v", got.BridgeCardPath, got)
	}
}

// Leg (FIX180): the diag noart key parses — it names
// its own flag, combines with the other modes, and
// an absent key leaves the default (art carried).
func TestDiagBridgeNoartParses(t *testing.T) {
	cases := []struct {
		body  string
		noart bool
	}{
		{"bridge=noart\n", true},
		{"bridge=noload\nbridge=noart\n", true},
		{"bridge=lazy\n", false},
		{"bridge=noartx\n", false},
		{"herd=off\n", false},
	}
	for _, tc := range cases {
		dir := t.TempDir()
		if err := os.WriteFile(filepath.Join(dir, "pvlds_diag.txt"), []byte(tc.body), 0644); err != nil {
			t.Fatal(err)
		}
		st := readDiag(dir)
		if st.bridgeNoart != tc.noart {
			t.Fatalf("diag %q: bridgeNoart = %v, want %v (%+v)", tc.body, st.bridgeNoart, tc.noart, st)
		}
	}
}
