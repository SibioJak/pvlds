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
//
// FIX175 (the field's timing verdict on 1.1.59): the
// bridge WORKS — hold ahead of CLOSE_APP, first frame
// 422 ms after the request, released on the room's
// stamp, VD never touched it — but Chris still saw
// ~2 s of desktop on exit: VPX's VR session ends the
// moment the table closes, the detector then waits
// out its 1200 ms sustain, and only then did the
// cold bridge start its instance (~310 ms) and
// session (~110 ms). Three changes, all on this side
// (the bridge program is untouched):
//
//   - WARM: the bridge spawns with --warm (its own
//     documented flag: the OpenXR instance is created
//     at start, so a hold costs only session
//     creation). Seam: bridge=lazy restores the cold
//     spawn.
//   - SUSPICION: the exit hold is requested at the
//     detector's first suspicion (closer.suspicion),
//     not at its confirmation — the bridge is already
//     presenting when the fire lands, and the FIX174
//     stage ADOPTS the standing suspicion hold's seq
//     instead of requesting a second one. Evaporation
//     (the suspicion breaks before confirmation)
//     cancels it, the same road the stage's own
//     evaporation walks. Seam: bridge=confirm
//     restores the 1.1.59 order.
//   - LOAD COVER: a hold is also requested at the
//     settle mark (runtime-up observed, session
//     live), covering the hand-off beat the relay's
//     step-aside leaves, and cancelled when the
//     settle guard locks focus on the player window.
//     Every road that ends or abandons the session
//     first (death in the settle window, disarm,
//     supersession) cancels it too — the census is in
//     main.go where the roads live. The room stamp
//     cannot end a load hold early (the resident's
//     boot stamp predates the request), so the
//     watchdog's cancel is the designed end. Seam:
//     bridge=noload skips the cover.
//
// FIX178 (the field's verdict on the load cover):
// the settle-time request is CONVICTED — a bridge
// session CREATED inside VPX's VR bring-up killed
// VPX in the settle window, lockstep, twice. The
// request point moves to LAUNCH: the load hold
// becomes the LOAD STAND, requested on the
// session's take-up tick (the game process live,
// before VPX's runtime is up), so the bridge's
// session is created against the resident
// launcher's stable session — the condition the
// exit holds already prove — and merely STANDS at
// the back of the queue through the load. The
// settle-time request is removed; the cancel
// census is unchanged in shape, now spanning the
// whole load. The stand's request also writes
// bridge_max_hold_ms (120 s — a slow table must
// not hit the bridge's 45 s default mid-load);
// every exit-hold request writes the field back
// to 0, so an exit hold never inherits a stale
// load value. Whether VPX's bring-up tolerates a
// session that already EXISTS is this round's
// field question; bridge=noload remains the
// one-line fallback, re-gated to this road.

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

// bridgeLoadMaxHoldMs is the safety cap a LOAD
// STAND asks the bridge to run under (FIX178): a
// slow table's load must not hit the bridge's 45 s
// default mid-load. Exit holds never carry it —
// their requests write the field back to 0, which
// the bridge reads as its default.
const bridgeLoadMaxHoldMs = 120000

// requestBridgeHoldCap is the one hold-request
// write every road shares (FIX178): one merged
// write bumping the seq, standing the hold,
// stamping the request time (ms — the bridge's
// release rule compares the launcher's room stamp
// against it), AND setting bridge_max_hold_ms
// deliberately — the bridge latches its safety cap
// from the contract view at hold start, so the cap
// must ride the same atomic write as the request
// itself, and no hold may inherit a value an
// earlier hold left standing. cardPath is the
// card's face; empty is the plain dark card (the
// FIX174 round — the face is later polish). Returns
// the seq the bridge will report against.
func requestBridgeHoldCap(cardPath string, maxHoldMs int64) (seq int64) {
	writeContractMerged(func(mc *Contract) {
		mc.BridgeHoldSeq++
		mc.BridgeHold = true
		mc.BridgeHoldUnixMs = time.Now().UnixMilli()
		mc.BridgeCardPath = cardPath
		mc.BridgeMaxHoldMs = maxHoldMs
		seq = mc.BridgeHoldSeq
	})
	return seq
}

// requestBridgeHold asks the bridge to hold the
// headset for an EXIT (the suspicion stage, the
// closer's front stage): the bridge's own default
// cap, written as 0 in the same write (FIX178 —
// an exit hold never inherits a load stand's cap).
func requestBridgeHold(cardPath string) (seq int64) {
	return requestBridgeHoldCap(cardPath, 0)
}

// requestLoadStand asks the bridge to stand for a
// LOAD (FIX178): the request goes out on the
// session's take-up tick, and its cap is
// bridgeLoadMaxHoldMs — a slow table must not hit
// the 45 s default mid-load.
func requestLoadStand() (seq int64) {
	return requestBridgeHoldCap("", bridgeLoadMaxHoldMs)
}

// cancelBridgeHold clears the hold: the bridge's
// release rule reads bridge_hold false as a cancel
// and lets go. The seq is left standing — the bridge
// never replays a finished seq.
func cancelBridgeHold() {
	writeContractMerged(func(mc *Contract) { mc.BridgeHold = false })
}

// cancelHoldSeq clears the contract's hold only if
// the standing hold is still seq's own — the precise
// cancel for a hold that a later request may have
// superseded (a bumped seq already ended the old
// hold by the bridge's own law, so there is nothing
// to clear, and clearing would kill the NEW hold).
// Reports whether the clear was written.
func cancelHoldSeq(seq int64) bool {
	wrote := false
	writeContractMerged(func(mc *Contract) {
		if mc.BridgeHold && mc.BridgeHoldSeq == seq {
			mc.BridgeHold = false
			wrote = true
		}
	})
	return wrote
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

// bridgeSpawnArgs is the bridge's command line, kept
// pure for the bench: the contract path (its only
// control), this process's pid (its stand-down cue),
// and — FIX175 — --warm, the bridge's own flag for
// creating its OpenXR instance at start so a hold
// costs only session creation. bridge=lazy (diag.go)
// omits it, restoring the 1.1.59 cold spawn.
func bridgeSpawnArgs(warm bool) []string {
	args := []string{contractPath, "--watchdog-pid", strconv.Itoa(os.Getpid())}
	if warm {
		args = append(args, "--warm")
	}
	return args
}

// ensureSpawned makes the run's one spawn attempt:
// the bridge exe beside this one, in warm mode
// (FIX175: the instance is created at start; the
// diag's bridge=lazy restores the lazy spawn, where
// the instance is created at the first hold).
// Absent exe or a failed start logs once and the run
// proceeds without the bridge, the exit order
// unchanged.
func (b *bridgeRun) ensureSpawned(warm bool) {
	if b.attempted {
		return
	}
	b.attempted = true
	exe := bridgeExePath()
	if exe == "" || !pinemhiFileExists(exe) {
		logf("watchdog: bridge: pvlds_bridge.exe is not beside the watchdog; running without the bridge (the exit order is unchanged)")
		return
	}
	pid, err := startDetached(exe, bridgeSpawnArgs(warm))
	if err != nil {
		logf("watchdog: bridge: could not start %s: %v; running without the bridge (the exit order is unchanged)", exe, err)
		return
	}
	b.live = true
	mode := "lazy"
	if warm {
		mode = "warm"
	}
	logf("watchdog: bridge: started pvlds_bridge.exe (pid %d, %s); it idles on the contract until a hold is requested", pid, mode)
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

// bridgeSuspectGateArmed is the suspicion stage's
// enablement law, kept pure like the stage's: the
// stage stands only with a bridge spawned, the diag
// not off, and the diag not holding the exit order
// at 1.1.59's confirm-only shape (bridge=confirm).
func bridgeSuspectGateArmed(diagBridgeOff bool, diagBridgeConfirm bool, spawned bool) bool {
	return spawned && !diagBridgeOff && !diagBridgeConfirm
}

// bridgeSuspectEvent is what one suspicion tick did,
// for the caller's log line.
type bridgeSuspectEvent int

const (
	suspectNone      bridgeSuspectEvent = iota // nothing changed this tick
	suspectRequested                           // the suspicion stood: the hold was requested
	suspectCancelled                           // the suspicion broke first: the hold was cancelled
)

// bridgeSuspect is the suspicion stage's per-session
// state (FIX175): a hold requested on the detector's
// suspicion, standing between the suspicion and the
// detector's own verdict on the episode. Its roads:
//
//   - suspicion stands, none standing: request.
//   - suspicion breaks, one standing: cancel (the
//     evaporation road — the exit proved false, the
//     closer resumes its ordinary watch, and a later
//     editor hold is a NEW episode with a fresh
//     sustain and, when its suspicion stands, a fresh
//     hold).
//   - the detector fires: the caller takes the
//     standing hold (take) and the FIX174 stage
//     adopts its seq — no second request, so the
//     bridge never restarts a hold it is already
//     presenting.
//   - the session dies under a standing hold: the
//     tracker is simply left behind (the next
//     session's observe resets it). The hold itself
//     STANDS — it covers exactly the return the
//     death sets in motion, and the bridge's own
//     rules end it (the returning room's stamp, the
//     cap, the disarm).
type bridgeSuspect struct {
	sessionID int
	seq       int64
	standing  bool
}

// observe advances the suspicion stage by one tick's
// judgement (the caller feeds closer.suspicion, read
// after the closer's own tick consumed the same
// facts) and performs the request or the cancel.
func (s *bridgeSuspect) observe(sessionID int, suspicion bool) bridgeSuspectEvent {
	if s.sessionID != sessionID {
		*s = bridgeSuspect{sessionID: sessionID}
	}
	if suspicion && !s.standing {
		s.seq = requestBridgeHold("")
		s.standing = true
		return suspectRequested
	}
	if !suspicion && s.standing {
		cancelBridgeHold()
		s.standing = false
		s.seq = 0
		return suspectCancelled
	}
	return suspectNone
}

// take hands a standing suspicion hold to the exit
// stage: its seq, or 0 when none stands for this
// session (the caller then requests fresh, exactly
// as in 1.1.59). The tracker forgets the hold —
// from here the stage owns the episode.
func (s *bridgeSuspect) take(sessionID int) int64 {
	if s.sessionID != sessionID || !s.standing {
		return 0
	}
	seq := s.seq
	s.standing = false
	s.seq = 0
	return seq
}

// seqStanding names the standing suspicion hold's
// seq for the caller's log lines (0 = none).
func (s *bridgeSuspect) seqStanding() int64 {
	if !s.standing {
		return 0
	}
	return s.seq
}

// bridgeLoadGateArmed is the load stand's enablement
// law, kept pure like the others: a bridge spawned,
// the diag not off, and the diag not skipping the
// stand (bridge=noload — FIX178: the seam now gates
// the launch-time request, and only that road).
func bridgeLoadGateArmed(diagBridgeOff bool, diagBridgeNoload bool, spawned bool) bool {
	return spawned && !diagBridgeOff && !diagBridgeNoload
}

// bridgeLoadHold is the load stand's per-session
// state (FIX175's load cover, moved to launch by
// FIX178): a hold requested on the session's
// take-up tick — the watchdog's first tick with the
// game process live, before VPX's runtime is up —
// standing until the watchdog cancels it: at the
// settle guard's focus lock (the designed end), or
// on a road that ends or abandons the session first
// (main.go carries that census where the roads
// live). The bridge's own release rule cannot fire
// early on a load stand: the room stamp it compares
// against is the resident's boot stamp, which
// predates the request — so only the cancel (or
// the stand's own 120 s cap) ends one.
type bridgeLoadHold struct {
	sessionID int
	seq       int64 // the standing load stand's seq; 0 = none stands
}

// sync latches the tracker onto a session, resetting
// on a change. It returns the seq of a load stand
// the change abandoned (its session ended without a
// cancel road firing) so the caller can cancel it —
// the census's belt-and-braces road; the named roads
// (lock, death, disarm) normally take it first —
// and whether the tracker moved onto a fresh
// session, which is the caller's one-shot cue to
// request the new session's stand.
func (l *bridgeLoadHold) sync(sessionID int) (abandoned int64, fresh bool) {
	if l.sessionID == sessionID {
		return 0, false
	}
	abandoned = l.seq
	*l = bridgeLoadHold{sessionID: sessionID}
	return abandoned, true
}

// begin records a requested load stand's seq.
func (l *bridgeLoadHold) begin(seq int64) {
	l.seq = seq
}

// standing reports whether a load hold stands.
func (l *bridgeLoadHold) standing() bool {
	return l.seq != 0
}

// takeSeq clears the standing hold and returns its
// seq, for the caller's cancel + log line.
func (l *bridgeLoadHold) takeSeq() int64 {
	seq := l.seq
	l.seq = 0
	return seq
}

// endLoadHold performs a load stand's cancel on one
// of the census roads (the focus lock, death during
// the load, the disarm): the tracker forgets the
// stand, and the contract's clear is written only
// if the standing hold is still the stand's own
// (cancelHoldSeq — a suspicion hold requested during
// the load supersedes by seq and is not the load
// stand's to kill). Returns the stand's seq
// (0 = none stood) and whether the clear was written.
func endLoadHold(l *bridgeLoadHold) (int64, bool) {
	if !l.standing() {
		return 0, false
	}
	seq := l.takeSeq()
	return seq, cancelHoldSeq(seq)
}
