package main

// FIX174: the VR bridge's watchdog side.
//
// Why this exists: Virtual Desktop terminates any
// LaunchPin-shaped process seconds after VPX's VR
// session takes over (FIX165-173; convicted by the
// Silent Process Exit monitor — VirtualDesktop.Streamer
// .exe, exit code -1). Nothing the launcher ships can
// survive the table's run, and the step-aside relay
// also left a no-session gap at the settle. So the
// return trip no longer asks anything to survive: a
// separate tiny native OpenXR program — pvlds_bridge
// .exe, Claude's build, shipped unmodified beside the
// watchdog — holds the headset on one still card while
// the view changes hands, then lets go.
//
// The division of labour (the bridge's README is the
// contract spec):
//
//   - This process spawns the bridge once at run start
//     (lazy mode: no OpenXR until the first hold) and
//     controls it ONLY through the contract: a hold
//     request is bridge_hold + a bumped bridge_hold_seq
//     + bridge_hold_unix_ms. The bridge reads the
//     contract read-only and never writes it.
//   - The bridge reports in its OWN status file
//     (pvlds_bridge_status.json beside the contract):
//     state "holding" for a seq means its first frame
//     is up. This side only reads that file.
//   - The bridge releases itself: when the launcher's
//     room_focused_unix_ms stamp (stamped at VISIBLE,
//     see the Contract note in main.go) is newer than
//     the hold's request, when the hold is cancelled
//     (bridge_hold false or the seq moves on), at its
//     45 s safety cap, or when the contract disarms.
//     It also exits when this process dies (it is
//     handed --watchdog-pid at spawn) — so no close
//     duty lives here at all.
//
// The exit order gains ONE stage in front of the
// closer's CLOSE_APP (main.go carries the wiring): on
// exit detection — the closer's fire, closeFEC or
// closeNeverPlayed — the hold is requested FIRST, and
// the closer is rewound to its pre-fire stage while
// the stage waits across ticks (never blocking one)
// for the bridge to report "holding", up to
// bridgeHoldWaitMs; on timeout the close proceeds
// anyway. The rewind keeps the ladder's timing base
// honest: the closer's stage clock starts at the real
// send, so CLOSE_APP and everything after it run
// exactly as in 1.1.58, only later by the wait. If the
// editor loses the foreground during the wait, the
// exit is not standing — the hold is cancelled and the
// closer resumes its ordinary watch (the session
// re-arms on its own facts).
//
// The seam: pvlds_diag.txt bridge=off (diag.go) — no
// spawn, no hold requests, the exit order is exactly
// 1.1.58's. An absent bridge exe is the same shape
// minus the diag: logged once at run start, and the
// run proceeds without it, nothing else changed.

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strconv"
	"time"
)

// bridgeHoldWaitMs is how long the exit order waits
// for the bridge's first frame before the close
// proceeds without it. The bridge's own log line
// ("first frame submitted (N ms after the request)")
// is the field reading that retunes this.
const bridgeHoldWaitMs = 1500

// bridgeStatus mirrors the bridge's status file
// (pvlds_bridge_status.json beside the contract),
// written by the bridge alone, atomically (temp +
// replace), so a reader never sees half of it.
type bridgeStatus struct {
	State         string `json:"state"`
	HoldSeq       int64  `json:"hold_seq"`
	Why           string `json:"why"`
	PID           int    `json:"pid"`
	UpdatedUnixMs int64  `json:"updated_unix_ms"`
}

// bridgeStatusPath is the status file's home: beside
// the contract, where the bridge (handed the contract
// path at spawn) puts it.
func bridgeStatusPath() string {
	return filepath.Join(filepath.Dir(contractPath), "pvlds_bridge_status.json")
}

// bridgeExePath is the bridge's home: beside THIS
// executable (the install folder), never the contract
// folder — the app data dir holds no binaries.
func bridgeExePath() string {
	exe, err := os.Executable()
	if err != nil {
		return ""
	}
	return filepath.Join(filepath.Dir(exe), "pvlds_bridge.exe")
}

// requestBridgeHold asks the bridge to hold the
// headset now: one merged write bumping the seq,
// standing the hold, stamping the request time (ms —
// the bridge's release rule compares the launcher's
// room stamp against it). cardPath is the card's face;
// empty is the plain dark card (the FIX174 round —
// the face is later polish). Returns the seq the
// bridge will report against.
func requestBridgeHold(cardPath string) (seq int64) {
	writeContractMerged(func(mc *Contract) {
		mc.BridgeHoldSeq++
		mc.BridgeHold = true
		mc.BridgeHoldUnixMs = time.Now().UnixMilli()
		mc.BridgeCardPath = cardPath
		seq = mc.BridgeHoldSeq
	})
	return seq
}

// cancelBridgeHold clears the hold: the bridge's
// release rule reads bridge_hold false as a cancel
// and lets go. The seq is left standing — the bridge
// never replays a finished seq.
func cancelBridgeHold() {
	writeContractMerged(func(mc *Contract) { mc.BridgeHold = false })
}

// bridgeHolding reports the bridge's own word: its
// status file says state "holding" for THIS seq —
// its first frame is up and the headset is covered.
func bridgeHolding(seq int64) bool {
	data, err := os.ReadFile(bridgeStatusPath())
	if err != nil {
		return false
	}
	var st bridgeStatus
	if err := json.Unmarshal(data, &st); err != nil {
		return false
	}
	return st.State == "holding" && st.HoldSeq == seq
}

// bridgeRun is the run's bridge spawn state: one
// spawn attempt per watchdog run, its outcome latched
// (a failed or absent bridge is never retried per
// tick — the run simply proceeds without it).
type bridgeRun struct {
	attempted bool
	live      bool
}

// ensureSpawned makes the run's one spawn attempt:
// the bridge exe beside this one, handed the contract
// path and this process's pid (its stand-down cue),
// in lazy mode (no --warm: the OpenXR instance is
// created at the first hold — the field decides later
// whether warm is worth it). Absent exe or a failed
// start logs once and the run proceeds without the
// bridge, the exit order unchanged.
func (b *bridgeRun) ensureSpawned() {
	if b.attempted {
		return
	}
	b.attempted = true
	exe := bridgeExePath()
	if exe == "" || !pinemhiFileExists(exe) {
		logf("watchdog: bridge: pvlds_bridge.exe is not beside the watchdog; running without the bridge (the exit order is unchanged)")
		return
	}
	pid, err := startDetached(exe, []string{contractPath, "--watchdog-pid", strconv.Itoa(os.Getpid())})
	if err != nil {
		logf("watchdog: bridge: could not start %s: %v; running without the bridge (the exit order is unchanged)", exe, err)
		return
	}
	b.live = true
	logf("watchdog: bridge: started pvlds_bridge.exe (pid %d); it idles on the contract until a hold is requested", pid)
}

// bridgeGateArmed is the stage's whole enablement
// law, kept pure for the bench: the stage stands in
// front of CLOSE_APP only when a bridge was spawned
// this run AND the session's latched diag does not
// say bridge=off. Either leg false and the exit order
// is exactly 1.1.58's — no request, no wait.
func bridgeGateArmed(diagBridgeOff bool, spawned bool) bool {
	return spawned && !diagBridgeOff
}

// bridgeStageResult is one poll of the front stage.
type bridgeStageResult int

const (
	bridgeStageWait      bridgeStageResult = iota // still waiting: the closer does not tick this tick
	bridgeStageProceed                            // holding, or the wait ran out: the closer ticks (and fires) now
	bridgeStageEvaporate                          // the editor lost the foreground mid-wait: the exit is not standing
)

// bridgeStage is the exit order's front stage for one
// session's close episode: a hold stands requested and
// the closer is rewound, waiting across ticks for the
// bridge's first frame. standing outlives waiting: a
// hold whose wait ended (the close proceeded, or the
// session died under it) still stands in the contract
// until the bridge's own rules end it — the watchdog
// cancels a standing hold only on the evaporation
// road, where the exit itself proved false.
type bridgeStage struct {
	sessionID  int
	seq        int64
	deadlineMs int64
	waiting    bool
	standing   bool
}

// begin opens the stage on a fresh hold request.
func (s *bridgeStage) begin(sessionID int, seq int64, nowMs int64) {
	*s = bridgeStage{
		sessionID:  sessionID,
		seq:        seq,
		deadlineMs: nowMs + bridgeHoldWaitMs,
		waiting:    true,
		standing:   true,
	}
}

// poll advances the wait by one tick's facts. The
// holding reading is judged first (a frame that lands
// on the deadline tick still covers the close), then
// the evaporation (the editor's foreground is the
// exit's standing evidence — losing it mid-wait means
// the exit is not standing, whatever the clock says),
// then the deadline (proceed anyway: a slow bridge
// must never hold the close hostage).
func (s *bridgeStage) poll(nowMs int64, fgIsEditor bool, holding bool) bridgeStageResult {
	if holding {
		s.waiting = false
		return bridgeStageProceed
	}
	if !fgIsEditor {
		s.waiting = false
		return bridgeStageEvaporate
	}
	if nowMs >= s.deadlineMs {
		s.waiting = false
		return bridgeStageProceed
	}
	return bridgeStageWait
}

// endWait closes the wait without touching the hold:
// the session died (or was consumed) while the stage
// stood in front of a close that will now never be
// sent by it. The standing hold is the bridge's to
// end (the room stamp, the cap, the disarm) — or the
// next session's request moves the seq past it.
func (s *bridgeStage) endWait() {
	s.waiting = false
}
