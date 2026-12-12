// PVLDS watchdog: the tiny resident process that makes the hand-off
// round trip work (design sections 3/5/6 in
// ~/workspace/vpx-vr-launcher/design.md).
//
// The launcher exits completely when a table launches - absence is
// the fix for the OpenXR/focus fights. Something has to notice when
// VPX dies and bring the launcher back. That is all this process is:
//
//   - poll the session contract JSON the launcher writes,
//   - while a session is loading or live, watch the game process
//     (and, on Windows, herd foreground focus back to the game
//     window during the LOADING phase only - yielding to
//     deliberate use - and, in a live session, run the exit
//     detector: when the table exit lands in the VPX editor, the
//     editor takes and holds the foreground, and the watchdog
//     closes VPX orderly so the return trip can finish; see
//     closer.go). The close duty is unconditional, and D-pad
//     right is a plain BACK button — in play a TAP is VPX's own
//     Exit Game binding and lands in the editor, which this
//     duty then closes promptly; in the room the same press
//     quits the app (the launcher's side). The one ruled
//     exception (HOLD-EXIT, 2026-11-09): a continuous 1.5 s
//     HOLD of D-pad right during a session is the deliberate
//     shut-everything-down gesture — the hold watch below
//     (hold_logic.go) fires the same close ladder at VPX and
//     stamps the contract's hold_exit_fired_unix, on which the
//     works stand down instead of returning to the room,
//   - stamp the contract when the game's player window is first
//     sighted (runtime.go's sibling, sighting.go - the exit
//     detector arms on it) and again when the game's table
//     RUNTIME first exists (runtime.go): the runtime stamp is
//     the resident launcher's hand-off cue, because the
//     sighting stamps off the editor's own canvas seconds
//     before a real load finishes,
//   - run the launch focus sequence (focus.go, FIX116): from
//     spawn through the hand-off, put the foreground on the
//     game's resolved PLAYER window (target.go) - the window
//     that owns input, SDL_app on GL builds, VPPlayer on BGFX
//     builds - verified by read-back against the window's
//     handle, until it verifiably holds (FocusLocked) or the
//     log says why not (FocusUnresolved). The sequence folds
//     in the hand-off assertion at the moment the supervising
//     launcher is observed gone. It replaces the two one-shot
//     mechanisms that preceded it: a process-level push that
//     certified success while the wrong window held the
//     foreground, and an SDL-only activation that could never
//     raise a BGFX build's player window at all. FIX117 adds
//     focus DELIVERY inside the sequence: the foreground lock
//     proves the outer switch, but the player THREAD's
//     keyboard focus - the inner switch VPX's SDL layer gates
//     joystick input on - was never read or worked (the
//     watchdog made no SetFocus, SetActiveWindow or
//     GetGUIThreadInfo call at all). The sequence now reads
//     the player thread's focus, logs its every change, and
//     at the delivery moments - the hand-off tick, behind a
//     verified assertion, and at the lock's own resolution -
//     delivers focus into the player window by the contract's
//     ladder rung, or probes it with the activation message
//     pair under the diagnostic probe flag. The lock keeps
//     its 1.1.6 criteria: the focus requirement ships
//     log-only in this build (investigation:
//     ~/workspace/pvlds-actuation/INVESTIGATION.md; build
//     record: ~/workspace/pvlds-fix117/STATUS.md). FIX118
//     makes the hand-off delivery fire BLIND - once per
//     session, readings regardless, because the field rig
//     the delivery was built for reads its focus as already
//     delivered while its buttons stay dead - and adds the
//     thread's ACTIVE-window reading beside the focus one,
//     plus the version stamps in the session header
//     (build record: ~/workspace/pvlds-fix118/STATUS.md),
//   - and once the sequence has ended in a live session, run
//     the focus guard (guard.go): take the foreground back
//     ONLY from known bystander windows that raise themselves
//     (the PINemHi LeaderBoard board is the field case) and
//     from the game's own window family - never from the
//     editor, never against desktop-input evidence that the
//     user put a window there, and never past three silent
//     reclamations per window. Both duties live under the
//     focus_herding switch, which now gates the whole focus
//     family (FIX116). FIX151 adds the diag seam on top of
//     the switch: pvlds_diag.txt beside the contract may
//     carry herd=off, which stands the whole family down
//     for a session (diag.go) - the field's second cell
//     when a launch's focus attention is itself the
//     suspect,
//   - in a live session, log EVERY foreground identity change
//     (fgwatch.go): the mid-play input-loss forensics. The
//     window inventory lines print only on window-SET changes
//     and the set is static mid-play, so a foreground flicker
//     used to leave no trace in this log at all. Logging only -
//     nothing decides on it,
//   - when the game dies: in "live" (the launcher already exited)
//     relaunch it exactly once — UNLESS the session is a
//     stay-in-VR hold (FIX166, return_logic.go): the launcher
//     never exited, so the return is signalled through the
//     contract instead and the resident room resumes; a
//     holding launcher that is itself gone still takes the
//     relaunch. In "loading" the launcher is still
//     resident and owns the failure, so the session is marked
//     "failed" instead and this process never relaunches for it
//     (if the supervising launcher itself is gone, a loading
//     session is promoted to live - nobody is left to show a
//     failure, and the player must not be stranded),
//   - stand down forever when the contract says armed=false (the
//     player's Exit), when the contract file disappears, or when
//     the launcher hasn't checked in across 24 hours (stale watch).
//
// A relaunch loop cap keeps a broken launcher from resurrecting
// forever: if a relaunched launcher dies within 20s without arming
// a new session, that is a strike; 3 strikes disarm the contract
// and the watchdog exits.
//
// Usage: pvlds_watchdog [contract-path]
// Default contract path: pvlds_watchdog_contract.json beside the
// watchdog executable. The launcher passes the real path explicitly.
//
// Logs to pvlds_watchdog.log beside the contract. Stdlib only.
package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// WatchdogVersion is this watchdog's own release version
// (FIX118, the version-visibility rule): it rides the
// session header line alongside the launcher version the
// contract carries, so a field log names both halves of the
// pair that produced it.
const WatchdogVersion = "1.1.77"

type Contract struct {
	Version int  `json:"version"`
	Armed   bool `json:"armed"`
	// LauncherVersion is the launcher's product version,
	// written by the launcher on every contract save (an
	// additive mirror like FocusHerding): the session header
	// logs it beside WatchdogVersion. Absent in contracts
	// written before the field existed - the header says
	// "unknown" and nothing else changes.
	LauncherVersion string `json:"launcher_version"`
	// DisarmReason names who dismissed the session ("room Exit",
	// "window close", "watchdog loop cap", ...), written by the
	// disarmer alongside armed=false and read into the stand-down
	// log line. Absent in contracts written before the field
	// existed: the empty string falls back to the legacy generic.
	DisarmReason string `json:"disarm_reason"`
	FocusHerding bool   `json:"focus_herding"`
	// FocusActuationRung and FocusActuationProbe are FIX117's
	// actuation controls (focus.go): the rung selects HOW the
	// focus delivery is performed (1 attachment-family, 2 the
	// shell switch call, 3 the activation-cycle nudge) and the
	// probe flag swaps every delivery for the diagnostic
	// message pair. They ride ONLY this additive read - the
	// parse below is field-by-field and never fails on a
	// contract that lacks them, so an older app's contract
	// keeps the defaults (rung 1, probe off).
	FocusActuationRung  int  `json:"focus_actuation_rung"`
	FocusActuationProbe bool `json:"focus_actuation_probe"`
	// PINemHi watcher management (PINEMHI2 Part B; pinemhi.go
	// carries the law). PinemhiManage + PinemhiFolder are
	// mirrored by the launcher from its config on every
	// check-in / launch write, like FocusHerding above.
	// PinemhiWatcherPID + PinemhiWatcherState are owned by
	// THIS process: "" = un-owned, "started" = PVLDS started
	// the watcher at the run's first session, "adopted" = a
	// watcher was already running then and the run took it
	// over. Under APPRUN (2026-11-17) either state lives for
	// the whole app run and is closed at true app exit - the
	// deferred close in main() - never at a table's end. All
	// four ride every merged write so neither side's writes
	// ever drop the other's facts. Absent in contracts written
	// before the fields existed: manage=false, state="" -
	// today's behaviour exactly.
	PinemhiManage       bool   `json:"pinemhi_manage"`
	PinemhiFolder       string `json:"pinemhi_folder"`
	PinemhiWatcherPID   int    `json:"pinemhi_watcher_pid"`
	PinemhiWatcherState string `json:"pinemhi_watcher_state"`
	// Hold-to-exit (HOLD-EXIT round; hold_logic.go carries the
	// law). HoldExitEnabled is mirrored by the launcher from its
	// config on every check-in / launch write, like FocusHerding
	// above; absent in older contracts, where encoding/json
	// leaves it false — the launcher's own default is ON, and a
	// contract the current launcher writes always carries it, so
	// absence only ever describes a pre-HOLD-EXIT writer.
	// HoldExitFiredUnix is owned by THIS process: stamped once
	// when a session's hold fires, it is the app-exit signal —
	// a resident launcher reading it for its own session exits
	// through its own Exit path, and the watchdog's death paths
	// read the same fact (via the detector's latch) to stand
	// down instead of relaunching. The button is fixed to
	// D-pad right; hold_exit_button from older builds is not
	// read. The close duty itself stays unconditional — the
	// hold is an ADDITIONAL, separately gated exit, not a
	// switch on the closer.
	HoldExitEnabled   bool  `json:"hold_exit_enabled"`
	HoldExitFiredUnix int64 `json:"hold_exit_fired_unix"`
	// Stay-in-VR hold (FIX166; return_logic.go carries the
	// law). HoldResident is mirrored by the launcher from
	// its config on every check-in / launch write, like
	// FocusHerding above; absent in older contracts, where
	// encoding/json leaves it false — the pre-FIX166
	// behaviour exactly (the launcher exits at the
	// hand-off and this process relaunches it at the
	// session's end). ReturnSignalledUnix is owned by THIS
	// process: stamped once, in the merged write that
	// consumes the session, when a holding session's end
	// is signalled to the resident launcher (the game died
	// in "live", or the closer's ladder gave up on the
	// standing editor — the session-end judgement either
	// way). The launcher never writes it, except to CLEAR
	// it when a fresh session is armed — the
	// hold_exit_fired_unix exception, verbatim.
	HoldResident        bool  `json:"hold_resident"`
	ReturnSignalledUnix int64 `json:"return_signalled_unix"`
	// The VR bridge (FIX174; bridge.go carries the law).
	// BridgeHold + BridgeHoldSeq + BridgeHoldUnixMs +
	// BridgeCardPath + BridgeMaxHoldMs are owned by THIS
	// process: at a session's exit the closer's new front
	// stage asks the bridge — a separate native OpenXR
	// program (pvlds_bridge.exe, spawned by this process
	// at run start, reading the contract read-only) — to
	// hold the headset on a still card while VPX closes
	// and the launcher boots, and the bridge lets go on
	// its own. RoomFocusedUnixMs is owned by the
	// LAUNCHER: stamped in MILLISECONDS when the room's
	// session first reaches VISIBLE after a boot or a
	// hold resume (the field's name is the bridge's; the
	// stamp point is VISIBLE by the round's ruling — the
	// room may never reach FOCUSED while the bridge
	// holds the session, and the bridge's release rule
	// only compares the stamp against BridgeHoldUnixMs).
	// FIX178: BridgeMaxHoldMs is written deliberately
	// on EVERY hold request — the load stand's request
	// carries 120000 (a slow load must not hit the
	// bridge's 45 s default mid-load), an exit hold's
	// request carries 0 (the default) — because the
	// bridge latches its cap from the contract view at
	// hold start, and no hold may inherit a stale
	// value. The launcher only round-trips the field;
	// this process is its only originator.
	// FIX180: BridgeCardPath joins that discipline —
	// every hold request writes it deliberately too,
	// with the value cardPathForHold decides: the
	// launcher's GameCardArtPath (the session's game
	// art), or "" under the bridge=noart seam or when
	// the game has no art. This process remains the
	// field's only originator; the launcher never
	// writes it.
	// All six ride every merged write so neither side's
	// saves ever drop the other's facts — a dropped
	// field kills the design silently. Absent in
	// contracts written before the fields existed:
	// hold=false, seq=0, stamps 0 — no bridge duty,
	// today's behaviour exactly. Schema stays v2.
	BridgeHold        bool   `json:"bridge_hold"`
	BridgeHoldSeq     int64  `json:"bridge_hold_seq"`
	BridgeHoldUnixMs  int64  `json:"bridge_hold_unix_ms"`
	BridgeCardPath    string `json:"bridge_card_path"`
	BridgeMaxHoldMs   int64  `json:"bridge_max_hold_ms"`
	RoomFocusedUnixMs int64  `json:"room_focused_unix_ms"`
	SessionID         int    `json:"session_id"`
	SessionState      string `json:"session_state"`
	GameExePath       string `json:"game_exe_path"`
	// GameTablePath is FIX155's B2S name feed on the
	// resident road: the launched build's full .vpx
	// path, written by the launcher on the launch arm
	// (before its spawn) and cleared at check-in. The
	// name window's resident trigger (namewindow.go)
	// derives the table's stem from it and raises the
	// window on the first tick that observes the new
	// loading session. Absent in contracts written
	// before the field existed: "" - no window, the
	// pre-feed behaviour for those builds' sessions.
	GameTablePath string `json:"game_table_path"`
	// GameCardArtPath is FIX180's bridge-card art feed:
	// owned by the LAUNCHER, written on the launch arm
	// (before its spawn) and cleared at check-in,
	// exactly like GameTablePath above. It names the
	// prepared face image the launcher wrote beside
	// the contract (pvlds_bridge_card.png) for the
	// launched game — "" when the game has no art.
	// This process never originates or clears it: it
	// round-trips through every merged write, and on
	// a hold request it is COPIED into BridgeCardPath
	// (this process's own field — see bridge.go's
	// cardPathForHold) so the bridge shows the table's
	// art on the load stand and on the exit hold,
	// the session's game being the same at both ends.
	// Absent in contracts written before the field
	// existed: "" — the plain dark card, today's
	// behaviour exactly. Schema stays v2.
	GameCardArtPath    string `json:"game_card_art_path"`
	GamePID            int    `json:"game_pid"`
	GameStartedUnix    int64  `json:"game_started_unix"`
	GameWindowSeenUnix int64  `json:"game_window_seen_unix"`
	// RuntimeSeenUnix is stamped (once per session) when the
	// game's table RUNTIME first exists (runtime.go) - the
	// resident launcher's hand-off cue. Absent/0 in contracts
	// written before the field existed; the launcher treats 0
	// as "not yet" and its load cap still bounds the wait.
	RuntimeSeenUnix int64 `json:"runtime_seen_unix"`
	// (b2s_present_since_unix / b2s_seen_unix /
	// handoff_gate stood here in 1.1.34-1.1.39:
	// FIX149/150's hand-off gate and its sighting
	// feed. FIX155 removed the gate and the fields
	// with it; the sighting tracker itself stays
	// (b2s_sighting.go) - its present/absent lines
	// are the standing B2S health signal and its
	// seen latch feeds the name window's expiry
	// in-process. A stale contract carrying the
	// keys is parsed without them and they are
	// never written again. Schema stays v2.)
	// (spawn_pending / game_args / game_cwd stood here
	// in 1.1.37–1.1.39: FIX152's cold spawn - the launch
	// order this process fired itself. FIX155 removed
	// the cold spawn and the fields with it; the
	// launcher spawns resident again, as before FIX152.
	// A stale contract carrying the keys is parsed
	// without them and they are never written again -
	// the fields' retirement is additive, like
	// focus_locked_unix below. Schema stays v2.)
	// (focus_locked_unix stood here in 1.1.25–1.1.26: the
	// focus sequence's lock stamp, written for the launcher's
	// warp hold. FIX138 removed the field with the warp; the
	// focus sequence itself is unchanged. Schema stays v2.)
	LauncherPath    string   `json:"launcher_path"`
	LauncherArgs    []string `json:"launcher_args"`
	LauncherPID     int      `json:"launcher_pid"`
	LastCheckinUnix int64    `json:"last_checkin_unix"`
	UpdatedUnix     int64    `json:"updated_unix"`
}

const (
	tickInterval      = 400 * time.Millisecond
	pendingTimeoutSec = 120   // session armed but the game never appeared
	healthyWindowSec  = 20    // a relaunched launcher living this long is healthy
	maxStrikes        = 3     // fast-death strikes before disarm + exit
	staleTimeoutSec   = 86400 // 24h without a launcher check-in
	settleWindowSec   = 30    // herding is most active right after spawn
	contractGoneTicks = 3     // consecutive missing-contract polls before "contract file gone" is believed (~1.2s)
)

var (
	contractPath string
	logPath      string
	lockPath     string
	logFile      *os.File
	logMu        sync.Mutex // guards logFile writes
)

// FIX167 bench seam (the house NC pattern; nothing in
// production sets it): PVLDS_FIX167_NC=oldlog suppresses
// this round's gate-confession lines (the session header's
// dial line and the two return-refusal lines), restoring
// the pre-FIX167 log shape exactly — the holdfield leg's
// dial-OFF control must fail by name under it.
var fix167OldLog = os.Getenv("PVLDS_FIX167_NC") == "oldlog"

func logf(format string, args ...interface{}) {
	line := fmt.Sprintf("%s %s\n", time.Now().Format("2006-01-02 15:04:05"), fmt.Sprintf(format, args...))
	logMu.Lock()
	defer logMu.Unlock()
	if logFile != nil {
		logFile.WriteString(line)
		logFile.Sync()
	}
}

// logCloseAppSent writes a fire tick's send line — the
// line whose ABSENCE in session 587 convicted the old
// order (FIX191). The wording is the standing one per
// road: FIX190's per-road fired timing for closeFEC
// (the closer recorded the elapsed that actually fired,
// on the road that fired), the never-played bound's own
// line for closeNeverPlayed. One writer for every send
// site (the fire branch's send-first closure and the
// switch's ungated road) so the line can never drift
// between them.
func logCloseAppSent(sessionID int, act closeAction, cl *closer, ack bool) {
	if act == closeNeverPlayed {
		logf("watchdog: session %d: no play latched and no table runtime in %ds - the table never became a table (editor landing); sent PinSim::FrontEndControls CLOSE_APP (acknowledged: %v)", sessionID, neverPlayedBoundMs/1000, ack)
		return
	}
	if cl.fireByPlayerGone {
		logf("watchdog: session %d: player window gone for %dms - table exit; sent PinSim::FrontEndControls CLOSE_APP (acknowledged: %v)", sessionID, cl.fireElapsedMs, ack)
	} else {
		logf("watchdog: session %d: editor has held the foreground for %dms - table exit; sent PinSim::FrontEndControls CLOSE_APP (acknowledged: %v)", sessionID, cl.fireElapsedMs, ack)
	}
}

// logCloseAppRepeat writes a FIX192 repeat send's line:
// the standing episode's send did not land (the editor
// thread never processed it inside the send's budget),
// so the close is sent again - the attempt number is
// the closer's own count for the episode (the fire was
// attempt 1), and the line carries this attempt's ack.
func logCloseAppRepeat(sessionID int, attempt int, ack bool) {
	logf("watchdog: session %d: CLOSE_APP still unacknowledged - send attempt %d; sent PinSim::FrontEndControls CLOSE_APP (acknowledged: %v)", sessionID, attempt, ack)
}

// lockStandDown leaves a starting watchdog's one
// stand-down line (FIX184): the log is opened
// append-only for just this line — never truncated,
// never held — because the log belongs to the
// watchdog that is already on duty.
func lockStandDown(path, line string) {
	lf, err := os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0644)
	if err != nil {
		return
	}
	logFile = lf
	logf("%s", line)
	logFile.Close()
	logFile = nil
}

// normalizeState maps the schema-v1 session spellings onto the v2
// machine (loading = launcher resident, live = launcher exited), so
// a contract written by either build generation is understood.
func normalizeState(s string) string {
	switch s {
	case "launching":
		return "loading"
	case "playing":
		return "live"
	}
	return s
}

func readContract() (*Contract, error) {
	data, err := os.ReadFile(contractPath)
	if err != nil {
		return nil, err
	}
	var c Contract
	if err := json.Unmarshal(data, &c); err != nil {
		return nil, err
	}
	c.SessionState = normalizeState(c.SessionState)
	return &c, nil
}

// writeContractMerged re-reads the contract, applies mutate, and
// writes it back atomically (temp + rename). If the launcher's
// identity fields changed between the read and the write (its
// check-in landed mid-merge - seen in the M2 e2e, where the
// watchdog's post-relaunch write briefly rolled launcher_pid back
// to the previous process), the merge restarts once on the fresh
// read so launcher-owned fields are never carried backwards.
func writeContractMerged(mutate func(*Contract)) {
	c, err := readContract()
	if err != nil {
		return
	}
	if fresh, ferr := readContract(); ferr == nil &&
		(fresh.LauncherPID != c.LauncherPID || fresh.LastCheckinUnix != c.LastCheckinUnix) {
		c = fresh
	}
	mutate(c)
	c.UpdatedUnix = time.Now().Unix()
	data, err := json.MarshalIndent(c, "", "\t")
	if err != nil {
		return
	}
	tmp := contractPath + ".wdog.tmp"
	if err := os.WriteFile(tmp, data, 0644); err != nil {
		return
	}
	os.Rename(tmp, contractPath)
}

// holdWatchState is the shared state between the watchdog's
// main loop and the hold watch goroutine: the main loop
// publishes the standing context (session, phase, alive,
// sighted, toggle) every tick; the goroutine polls the button
// leaf at holdPollIntervalMs — only while a session is active,
// never when no session is live — feeds the detector, and
// latches the fire here for the main loop to act on (the
// contract writes and close sends stay on the main loop, where
// every other contract write and close send already lives).
type holdWatchState struct {
	mu       sync.Mutex
	ctx      holdSample
	fired    bool
	firedFor int
}

func (w *holdWatchState) publish(s holdSample) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.ctx = s
}

func (w *holdWatchState) firedForSession(sessionID int) bool {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.fired && w.firedFor == sessionID
}

// run is the hold watch goroutine: one detector, fed at the
// poll cadence off the published context.
func (w *holdWatchState) run() {
	det := &holdDetector{}
	for {
		time.Sleep(holdPollIntervalMs * time.Millisecond)
		w.mu.Lock()
		ctx := w.ctx
		w.mu.Unlock()
		pressed := false
		if ctx.phase == "loading" || ctx.phase == "live" {
			pressed = holdButtonPressed()
		}
		ctx.pressed = pressed
		if det.observe(time.Now().UnixMilli(), ctx) {
			w.mu.Lock()
			w.fired = true
			w.firedFor = ctx.sessionID
			w.mu.Unlock()
		}
	}
}

// holdLadder is the main loop's escalation state for a fired
// hold: the same orderly ladder the closer drives (FEC, grace,
// WM_CLOSE, give up — closer.go's timing constants), advanced
// on main ticks while the game stays alive. Stage 0 = not
// started for this session.
type holdLadder struct {
	sessionID  int
	stage      int // 1 FEC sent, 2 WM_CLOSE sent, 3 gave up
	actionAtMs int64
}

// gameAlive reports the session's game pid and its liveness.
// The decision law lives in gamepid.go: a pid standing in the
// contract is the session's game, alive or dead, and exe
// discovery runs only while the contract carries no pid yet.
func gameAlive(c *Contract) (bool, int) {
	contractAlive := c.GamePID > 0 && processAlive(c.GamePID)
	var discovered []int
	if c.GamePID == 0 && c.GameExePath != "" {
		discovered = findPIDsByExe(c.GameExePath)
	}
	return resolveSessionGamePID(c.GamePID, contractAlive, discovered, os.Getpid())
}

func launcherAlive(c *Contract, extraPID int) bool {
	if extraPID > 0 && processAlive(extraPID) {
		return true
	}
	return c.LauncherPID > 0 && processAlive(c.LauncherPID)
}

// refusalWithDeath composes FIX167's refusal with FIX170's
// footnote: when the death watch holds a recorded death
// for this session, the refusal cites it (when it died,
// against the settle, and with what code), so the bare
// "the launcher is not standing" never stands alone again
// in a session the watch covered. returnRefusal itself is
// untouched — the pair's tests hold it as it stands.
func refusalWithDeath(c *Contract, dw *deathWatch) string {
	r := returnRefusal(c.SessionState, c.HoldResident, launcherAlive(c, 0))
	if d := dw.deathFor(c.SessionID); d != nil {
		r += "; " + d.citation()
	}
	return r
}

// FIX117's player-thread focus feed (fgwatch.go): the
// tracker that logs the player window's thread focus the
// moment it changes - the before/after picture of every
// delivery, and the state that decides droscoe's next report
// with or without any delivery firing.
var sessionFocusTracker playerFocusTracker

// FIX118's player-thread active-window feed (fgwatch.go):
// the tracker that logs the player window's thread ACTIVE
// window the moment it changes - the second half of the
// same GetGUIThreadInfo reading, kept beside the first.
var sessionActiveTracker playerActiveTracker

func main() {
	// FIX143 one-shot spawn mode (spawn_mode.go): decided
	// before any log/lock/contract setup — a spawn must never
	// disturb the resident watchdog's duties, and its stdout
	// belongs to the launcher alone.
	if len(os.Args) > 1 && os.Args[1] == spawnModeArg {
		os.Exit(runSpawnMode(os.Args[2:]))
	}
	exe, _ := os.Executable()
	dir := filepath.Dir(exe)
	contractPath = filepath.Join(dir, "pvlds_watchdog_contract.json")
	if len(os.Args) > 1 && os.Args[1] != "" {
		contractPath = os.Args[1]
	}
	cdir := filepath.Dir(contractPath)
	logPath = filepath.Join(cdir, "pvlds_watchdog.log")
	lockPath = filepath.Join(cdir, "pvlds_watchdog.lock")

	// FIX184: the single-instance judgement runs BEFORE
	// the log open and the lock write — it is the first
	// thing a starting watchdog decides, and the only
	// judge of the lock (the launcher cannot read a
	// process image, so it spawns and lets this
	// judgement stand it down or seat it; see
	// lock_logic.go). The old order opened (and past
	// 1 MB, truncated) the log before the check, so a
	// standing-down twin could truncate the log the
	// on-duty watchdog was writing; now a twin leaves
	// only its one line, written append-only.
	//
	// The law: a lock counts as a live watchdog only
	// when its pid is alive AND that pid's image is
	// this exe. A live pid wearing any other image is
	// a stale lock (a crash/kill/shutdown leftover
	// whose pid Windows recycled) — it is named in
	// the log and the watch is taken. An image that
	// cannot be read proves nothing, so the run
	// stands down rather than risk a twin.
	var staleNote string
	if data, err := os.ReadFile(lockPath); err == nil {
		var pid int
		if _, serr := fmt.Sscanf(string(data), "%d", &pid); serr == nil && pid > 0 && pid != os.Getpid() {
			alive := processAlive(pid)
			var img lockImageState
			var imgPath string
			if alive {
				img, imgPath = lockHolderImage(pid, exe)
			}
			switch judgeLock(pid, os.Getpid(), alive, img) {
			case lockOnDuty:
				lockStandDown(logPath, fmt.Sprintf("watchdog: another instance (pid %d) is on duty; exiting", pid))
				return
			case lockUnproven:
				lockStandDown(logPath, fmt.Sprintf("watchdog: the lock names live pid %d, but its image could not be read; standing down rather than risk a twin", pid))
				return
			case lockStale:
				staleNote = fmt.Sprintf("watchdog: stale lock: pid %d's image is %s, not the watchdog (%s); taking the watch", pid, imgPath, exe)
			}
		}
	}
	os.WriteFile(lockPath, []byte(fmt.Sprintf("%d", os.Getpid())), 0644)
	defer os.Remove(lockPath)

	if lf, err := os.OpenFile(logPath, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0644); err == nil {
		logFile = lf
		defer logFile.Close()
		if info, err := logFile.Stat(); err == nil && info.Size() > 1<<20 {
			logFile.Truncate(0)
		}
	}
	if staleNote != "" {
		logf("%s", staleNote)
	}
	// PINemHi exit close (pinemhi.go): registered once the lock
	// is held - i.e. this process IS the run's watchdog - and
	// deferred past every return below. Under APPRUN every
	// stand-down path means the app itself is gone (disarm is
	// written only by a launcher quitting in the same breath;
	// the stale watch needs the launcher dead; a contract gone
	// for good has passed the debounce below), so standing
	// down IS the true app exit, and the close covers a
	// started or adopted watcher alike. (The twin-instance
	// return above never reaches here: a twin owns nothing.)
	defer closePinemhiWatcher()
	// FIX154: a name window still up at stand-down comes
	// down with the watch - it is this process's window,
	// and the drop logs its edge like any other.
	defer dropNameWindow("the watchdog is standing down")
	logf("watchdog: on duty (pid %d), contract %s", os.Getpid(), contractPath)

	// The hold watch (hold_logic.go): polls the button on its
	// own goroutine at 50 ms — the 400 ms main tick would smear
	// the 1.5 s threshold — and only while a session is active.
	holdW := &holdWatchState{}
	go holdW.run()
	var sessionHold holdLadder

	var (
		sawGameAlive       bool
		awaitingOutcome    bool
		relaunchedPID      int
		relaunchedAt       int64
		sessionAtRelaunch  int
		strikes            int
		sessionCloser      closer
		sessionFGTracker   fgTracker
		sessionFocus       focusSequence       // the launch focus sequence (focus.go)
		sessionGuard       focusGuard          // the live-session focus guard (guard.go)
		focusHeaderLog     int                 // the session the header line has been logged for
		focusTargetLog     int                 // the session the target bookkeeping belongs to
		focusTargetHWND    uintptr             // the target last named in the log for focusTargetLog
		actRuntimeSession  int                 // the session actRuntimeMs belongs to
		actRuntimeMs       int64               // first tick the session's runtime stamp was observed (the focus sequence's anchor)
		pinemhiMissingLog  bool                // the manage-on-but-no-exe line has been logged this duty spell (no retry spam)
		pinemhiLatch       pinemhiStartLatch   // WATCHERFIX: a failed watcher start logs once per spell, then latches
		pinemhiRun         pinemhiRunLatch     // APPRUN: once a session makes the watcher wanted, it stays wanted for the whole app run
		contractGoneCount  int                 // consecutive polls with the contract file missing (the stand-down debounce)
		sessionB2S         b2sSighting         // the B2S server process sighting (b2s_sighting.go)
		sessionDiag        diagState           // FIX151: the session's latched pvlds_diag.txt state (diag.go)
		sessionDeathWatch  *deathWatch         // FIX170: the launcher death watch (deathwatch.go) - a held handle on the resident launcher, fed every tick of a holding session
		deathWatchFailLog  int                 // the session the death watch's open-failure line has been logged for
		sessionBridge      bridgeRun           // FIX174: the VR bridge's spawn state for this run (bridge.go)
		sessionFECTarget   fecTargetCache      // FIX191: the session's cached FrontEndControls target (closer.go)
		sessionBridgeStage bridgeStage         // FIX174: the exit order's bridge front stage (bridge.go)
		sessionSuspect     bridgeSuspect       // FIX175: the suspicion stage's standing hold (bridge.go)
		sessionBridgeLoad  bridgeLoadHold      // FIX175/FIX178: the load stand's standing hold (bridge.go)
		sessionRecycle     bridgeRecycle       // FIX179: the bridge recycle latch (bridge.go)
		sessionInherited   bridgeInheritedHold // FIX182: an exit hold inherited at the start census (bridge.go)
	)

	// FIX174: the VR bridge's spawn (bridge.go) — once,
	// at run start, before any session: the bridge idles
	// on the contract until an exit asks it to hold the
	// headset. The diag read here decides the SPAWN
	// only; each session's hold decision latches its own
	// diag read at its header tick, like herd. bridge=off
	// at run start means no spawn and (through the same
	// latch) no holds — the exit order is 1.1.58's.
	// FIX175: the spawn is WARM (the bridge creates its
	// OpenXR instance at start, so a hold costs only
	// session creation); the diag's bridge=lazy,
	// decided by the same run-start read, restores the
	// 1.1.59 cold spawn.
	// FIX179: the spawn goes through the start census
	// (bridge.go's prepareAtStart): a bridge a previous
	// incarnation left behind is adopted when its
	// status proves it awake and cleared when wedged,
	// before any spawn — a parked bridge (session
	// 538's shape) must not inherit this run's holds.
	// FIX181: "awake" narrows to idle / failed — a
	// status showing any hold in progress is wedged
	// by definition (decideBridgeStart carries the
	// law and its sessions 542-546 evidence).
	// FIX182: the census gains the one exception the
	// stamp makes provable — a hold whose room stamp
	// has not passed and whose bound has not expired
	// is a return still in flight, and the census
	// hands it back as an INHERITED hold
	// (sessionInherited) for this run's stamp watch
	// to finish, instead of clearing the bridge
	// mid-return.
	// bridge=off stands the whole duty down, census
	// included: no spawn, no holds, no recycling.
	if runDiag := readDiag(cdir); runDiag.bridgeOff {
		logf("watchdog: bridge: off (pvlds_diag.txt) - no bridge this run; the exit order is 1.1.58's")
	} else {
		if runDiag.bridgeLazy {
			logf("watchdog: bridge: lazy (pvlds_diag.txt) - the bridge cold-starts its OpenXR instance at the first hold (the 1.1.59 spawn)")
		}
		sessionInherited = sessionBridge.prepareAtStart(!runDiag.bridgeLazy)
	}

	relaunch := func(c *Contract, why string) {
		if c.LauncherPath == "" {
			logf("watchdog: cannot relaunch (%s) - no launcher path in contract", why)
			awaitingOutcome = false
			return
		}
		pid, err := startDetached(c.LauncherPath, c.LauncherArgs)
		if err != nil {
			logf("watchdog: relaunch failed (%s): %v", why, err)
			awaitingOutcome = false
			return
		}
		logf("watchdog: relaunched launcher pid %d (%s)", pid, why)
		// Mark the session consumed so nothing re-fires on it.
		writeContractMerged(func(mc *Contract) {
			if mc.SessionState == "live" || mc.SessionState == "loading" {
				mc.SessionState = "returned"
			}
			mc.GamePID = 0
		})
		awaitingOutcome = true
		relaunchedPID = pid
		relaunchedAt = time.Now().Unix()
		sessionAtRelaunch = c.SessionID
		sawGameAlive = false
	}

	for {
		time.Sleep(tickInterval)
		c, err := readContract()
		if err != nil {
			if os.IsNotExist(err) {
				// Debounced (FIX130): the launcher's contract
				// save is remove+rename, so a poll can land in
				// the gap and see a run that is very much alive
				// as "gone" - the field log holds one such hit
				// (2026-11-14), which stood a watchdog down and
				// closed a watcher mid-run. A save gap straddles
				// at most one poll; only a contract missing on
				// contractGoneTicks consecutive polls is gone
				// (three polls ~1.2s - still prompt enough for
				// the sweep's contract-gone leg, which allows
				// the stand-down two seconds). Under APPRUN
				// this read is an app-exit signal (the deferred
				// PINemHi close rides on it), so it has to be
				// true.
				contractGoneCount++
				if contractGoneCount >= contractGoneTicks {
					logf("watchdog: contract file gone; standing down")
					return
				}
			}
			continue // mid-write or transient: retry next tick
		}
		contractGoneCount = 0
		if !c.Armed {
			// FIX175/FIX178 census: a standing load
			// stand is cancelled on the disarm road too
			// (the bridge would also release on the
			// disarm itself — the cancel is the explicit
			// end, written before this process stands
			// down). FIX179: no recycle is asked here —
			// this process is itself standing down, and
			// the bridge exits on the disarm (and on
			// this process's death) by its own rules;
			// the next run's start census judges
			// whatever it leaves behind.
			if seq, _ := endLoadHold(&sessionBridgeLoad); seq != 0 {
				logf("watchdog: load stand released (seq %d): the contract disarmed", seq)
			}
			reason := c.DisarmReason
			if reason == "" {
				reason = "player Exit"
			}
			logf("watchdog: contract disarmed (%s); standing down", reason)
			return
		}
		// FIX179: the bridge hold-end observer and the
		// recycle service (bridge.go). The observer
		// closes out the holds the BRIDGE ended on its
		// own (the room stamp, the cap, a lost runtime)
		// against the three trackers; every end it
		// closes asks the recycle. The service then
		// performs a latched recycle when the gate is
		// clear — no hold wanted anywhere — so the
		// recycle lands while the table plays or the
		// room stands, and any hold the session duties
		// below request later this same tick is served
		// by the fresh bridge. The gate's contract bit
		// is re-read here — this tick's c may predate
		// the observer's clears.
		for _, end := range observeBridgeEnds(&sessionBridgeLoad, &sessionBridgeStage, &sessionSuspect) {
			logf("watchdog: session %d: %s (seq %d) ended at the bridge: %s", c.SessionID, end.kind, end.seq, end.why)
			sessionRecycle.ask("a hold ended at the bridge (the " + end.kind + ")")
		}
		// FIX182: the stamp watch (bridge.go's
		// observeExitHoldFinish) — the watchdog-side
		// end of an exit hold that stands across its
		// return. It judges the stage's, the suspicion
		// stage's and an inherited hold against this
		// tick's contract: the room stamp passing the
		// hold's request (the room is back — the same
		// stamp the bridge releases on) or the bound
		// (the stamp never came within the cap and
		// grace). Every finish asks the recycle, and
		// the service below reads the gate AFTER this
		// watch has written its clears, so a hold the
		// watch just finished never defers its own
		// recycle. The gate's contract bit covers an
		// inherited hold while it stands (the contract
		// requests it — that is what made it
		// inheritable), so no fourth gate input is
		// needed.
		for _, end := range observeExitHoldFinish(c, &sessionBridgeStage, &sessionSuspect, &sessionInherited, time.Now().UnixMilli()) {
			logf("watchdog: session %d: %s (seq %d) ended by the watchdog: %s", c.SessionID, end.kind, end.seq, end.why)
			sessionRecycle.ask("an exit hold ended at the stamp watch (the " + end.kind + ")")
		}
		gateHold := c.BridgeHold
		if fresh, ferr := readContract(); ferr == nil {
			gateHold = fresh.BridgeHold
		}
		sessionRecycle.service(&sessionBridge, bridgeRecycleClear(gateHold,
			sessionBridgeStage.waiting, sessionBridgeStage.standing,
			sessionSuspect.standing, sessionBridgeLoad.standing()))
		now := time.Now().Unix()
		sessionActive := c.SessionState == "loading" || c.SessionState == "live"
		// FIX155: the name window's resident trigger
		// (namewindow.go) - the first tick observing a
		// new armed loading session carrying a table
		// path raises the session's name window. The
		// contract was armed before the spawn, so the
		// window is up ahead of the scrape the B2S DLL
		// runs at script init; the expiry judgement
		// runs at the loop's end, as it did for the
		// cold road's raise.
		observeNameFeed(c, time.Now())
		alive, gpid := gameAlive(c)
		if alive && gpid > 0 && gpid != c.GamePID {
			c.GamePID = gpid
		}
		// Publish this tick's context to the hold watch. The
		// sighting read is the gate's latch (fed by the window
		// snapshots below and on earlier ticks — a tick of lag
		// at worst, against a 1.5 s threshold).
		holdPhase := ""
		if sessionActive {
			holdPhase = c.SessionState
		}
		holdSighted := false
		if sessionActive && alive && c.GamePID > 0 {
			holdSighted, _ = gameWindowExists(c.GamePID, c.SessionID)
		}
		holdW.publish(holdSample{sessionID: c.SessionID, phase: holdPhase, alive: alive, sighted: holdSighted, enabled: c.HoldExitEnabled})
		// ---- FIX170: the launcher death watch ------------------
		// In a session where the launcher is expected to stand
		// (active, the hold dial mirrored ON, a launcher pid on
		// record), hold a handle on the launcher from the
		// session's first tick and poll it every tick, so a
		// silent resident death is FOUND within a tick of its
		// happening — not inferred at the game's death from an
		// empty snapshot — and its exit code is read through
		// the handle held from before the death. The watch is
		// a witness, not a gate: the return decision below
		// reads launcherAlive exactly as before. The handle
		// closes when the session ends, the pid changes, or
		// the hold stops being in force.
		if sessionActive && c.HoldResident && c.LauncherPID > 0 {
			if sessionDeathWatch == nil || sessionDeathWatch.sessionID != c.SessionID || sessionDeathWatch.pid != c.LauncherPID {
				if sessionDeathWatch != nil {
					sessionDeathWatch.close()
					sessionDeathWatch = nil
				}
				if h, herr := openLauncherHandle(c.LauncherPID); herr == nil {
					sessionDeathWatch = newDeathWatch(c.SessionID, c.LauncherPID, h)
				} else if deathWatchFailLog != c.SessionID {
					deathWatchFailLog = c.SessionID
					logf("watchdog: session %d: could not open a watch handle on the launcher (pid %d): %v - if it dies this session, its manner of death will not be recorded", c.SessionID, c.LauncherPID, herr)
				}
			}
			if sessionDeathWatch != nil {
				if d := sessionDeathWatch.observe(c.SessionState, time.Now().UnixMilli()); d != nil {
					logf("watchdog: session %d: %s", c.SessionID, d.line())
				}
			}
		} else if sessionDeathWatch != nil {
			sessionDeathWatch.close()
			sessionDeathWatch = nil
		}
		// ---- relaunch outcome tracking -------------------------
		if awaitingOutcome {
			switch {
			case c.SessionID > sessionAtRelaunch:
				logf("watchdog: relaunched launcher armed session %d; outcome good", c.SessionID)
				strikes = 0
				awaitingOutcome = false
			case !launcherAlive(c, relaunchedPID):
				if now-relaunchedAt <= healthyWindowSec {
					strikes++
					logf("watchdog: relaunched launcher died within %ds (strike %d/%d)", healthyWindowSec, strikes, maxStrikes)
					if strikes >= maxStrikes {
						logf("watchdog: loop cap tripped; disarming and standing down")
						writeContractMerged(func(mc *Contract) { mc.Armed = false; mc.DisarmReason = "watchdog loop cap" })
						return
					}
					relaunch(c, "retry after fast launcher death")
					continue
				}
				// Lived past the healthy window, then exited on its
				// own without launching or disarming: not a strike.
				awaitingOutcome = false
				strikes = 0
			case now-relaunchedAt > healthyWindowSec:
				strikes = 0 // survived the window: the launcher is healthy
				awaitingOutcome = false
			}
		}

		// ---- session tracking ----------------------------------
		if sessionActive {
			if alive {
				if !sawGameAlive {
					sawGameAlive = true
					logf("watchdog: game process live (pid %d), session %d", gpid, c.SessionID)
				}
				// This tick's window/foreground snapshot
				// (platform leaf): computing it advances the
				// sighting gate (sighting.go), logs the window
				// inventory on change, and yields the facts
				// the stamp below and the exit detector read.
				ws := gameWindowState(c.GamePID, c.SessionID)
				// The FIX117 ladder setting, clamped here so
				// every consumer (the session header line, the
				// sequence's inputs) reads the value that will
				// actually be used: anything outside 1..3 is 1.
				actuationRung := c.FocusActuationRung
				if actuationRung < 1 || actuationRung > 3 {
					actuationRung = 1
				}
				// Session header (FIX116 logging): the first
				// tick a session is observed with its game
				// alive names the session, the game, and the
				// focus_herding value AS RECEIVED - "the switch
				// was on" used to be untestable from a field
				// log, and two field cases turned on it.
				if focusHeaderLog != c.SessionID {
					focusHeaderLog = c.SessionID
					// FIX151: latch this session's diag herd
					// state here, before any focus duty reads
					// it (the header tick precedes the focus
					// block below, every tick of the session).
					sessionDiag = readDiag(cdir)
					herdingWord := "off"
					if c.FocusHerding {
						herdingWord = "on"
					}
					// FIX118: the header also stamps the pair's
					// versions - this watchdog's own and the
					// launcher version the contract carried -
					// so a field log self-identifies the build
					// that produced it (the version-visibility
					// rule; droscoe's 1.1.7 sessions could be
					// told apart only by timestamp).
					launcherVersion := c.LauncherVersion
					if launcherVersion == "" {
						launcherVersion = "unknown"
					}
					logf("watchdog: session %d: %s (pid %d); focus herding %s (as received); watchdog %s, launcher %s", c.SessionID, filepath.Base(c.GameExePath), c.GamePID, herdingWord, WatchdogVersion, launcherVersion)
					// FIX167: the stay-in-VR dial, as received —
					// logged only when it stands OFF (the
					// FIX117 non-default pattern: the default
					// stays silent). Session 496's lesson: a
					// session whose dial stood off ended on
					// the plain relaunch line with nothing in
					// either log saying the feature was off;
					// the header now confesses it up front.
					if !c.HoldResident && !fix167OldLog {
						logf("watchdog: session %d: stay-in-VR hold is OFF in the contract (as received) - the session ends on the standing roads", c.SessionID)
					}
					// FIX151: the diag herd state, logged beside
					// the header whenever the seam is in play -
					// herd off, or a diag file that was read and
					// did not say off. A silent default run (no
					// file) keeps the log's standing shape.
					if sessionDiag.herdOff {
						logf("watchdog: session %d: diag herd: off (pvlds_diag.txt) - no focus herding, no activation cycle, no focus sequence this session", c.SessionID)
					} else if sessionDiag.present {
						logf("watchdog: session %d: diag herd: on (pvlds_diag.txt present; herd not off)", c.SessionID)
					}
					// FIX174: the diag bridge state, logged
					// beside herd in the same pattern - off
					// names itself, a present file that does
					// not say off names that, and a silent
					// default run keeps the standing shape.
					if sessionDiag.bridgeOff {
						logf("watchdog: session %d: diag bridge: off (pvlds_diag.txt) - no bridge hold this session; the exit order is 1.1.58's", c.SessionID)
					} else if sessionDiag.present {
						logf("watchdog: session %d: diag bridge: on (pvlds_diag.txt present; bridge not off)", c.SessionID)
					}
					// FIX175: the diag bridge MODES in play
					// name themselves the same way - each
					// restores one piece of 1.1.59 (lazy
					// decided the spawn at run start; the
					// line here is the session's record of
					// the latch it will be judged by).
					if !sessionDiag.bridgeOff && (sessionDiag.bridgeLazy || sessionDiag.bridgeConfirm || sessionDiag.bridgeNoload || sessionDiag.bridgeNoart) {
						modes := ""
						if sessionDiag.bridgeLazy {
							modes += " lazy"
						}
						if sessionDiag.bridgeConfirm {
							modes += " confirm"
						}
						if sessionDiag.bridgeNoload {
							modes += " noload"
						}
						if sessionDiag.bridgeNoart {
							modes += " noart"
						}
						logf("watchdog: session %d: diag bridge modes:%s (pvlds_diag.txt)", c.SessionID, modes)
					}
					// FIX117: a non-default actuation setting
					// names itself in the header - a field log
					// proves which act produced (or didn't
					// produce) the delivery lines below. The
					// defaults (rung 1, probe off) stay silent.
					if c.FocusHerding && c.FocusActuationProbe {
						logf("watchdog: session %d: focus actuation: message probe (diagnostic)", c.SessionID)
					} else if c.FocusHerding && actuationRung != 1 {
						logf("watchdog: session %d: focus actuation: rung %d", c.SessionID, actuationRung)
					}
				}
				// FIX178: the load stand (bridge.go). On
				// the session's take-up tick — the first
				// tick with the game process live, the
				// header above having just latched this
				// session's diag — the bridge hold is
				// requested NOW, at launch, before VPX's
				// runtime is up: the bridge creates its
				// session against the resident launcher's
				// stable session (the condition the exit
				// holds prove) and stands at the back of
				// the queue through the load, so whichever
				// session the runtime promotes at the
				// step-aside — VPX's own or the bridge's —
				// the headset is covered. (FIX175's
				// settle-time request is removed: a
				// session CREATED inside VPX's bring-up
				// killed VPX in the settle window.) The
				// sync first ends any stand a previous
				// session abandoned; the designed end is
				// the settle guard's focus lock (the
				// seqLogLocked case below), and the census
				// of ends that can beat it — death during
				// the load, disarm, supersession — cancel
				// where those roads live (the death
				// block, the disarm return, and the sync
				// here).
				abandonedStand, freshSession := sessionBridgeLoad.sync(c.SessionID)
				if abandonedStand != 0 {
					wrote := cancelHoldSeq(abandonedStand)
					logf("watchdog: session %d: load stand released (seq %d): the session moved on before its hand-off completed", c.SessionID, abandonedStand)
					if wrote {
						// FIX179: the recycle rides BEFORE
						// the fresh session's stand request
						// below — the one road that recycles
						// inline instead of through the
						// latch. The bridge that stood the
						// abandoned stand may be parked
						// inside it (its focus lock never
						// landed); the new session's stand
						// must be requested from a bridge
						// that has never been parked, and
						// the latch's next-tick service
						// would be one request too late.
						sessionBridge.recycleNow("the session moved on under a standing load stand")
					}
				}
				if freshSession && bridgeLoadGateArmed(sessionDiag.bridgeOff, sessionDiag.bridgeNoload, sessionBridge.live) {
					seq := requestLoadStand(cardPathForHold(c, sessionDiag.bridgeNoart))
					sessionBridgeLoad.begin(seq)
					logf("watchdog: session %d: load stand requested at launch (seq %d) - the bridge stands through the load", c.SessionID, seq)
				}
				// The B2S server process sighting
				// (b2s_sighting.go) - on the inventory tick's
				// cadence, logged only when the fact changes:
				// did B2SBackglassServerEXE ever exist during
				// this session, answered by the log itself.
				// Born as a FIX145 diagnostic; kept in FIX148
				// as a standing health signal for the B2S fix.
				// FIX155: the tracker also feeds the name
				// window's expiry in-process (its seen latch,
				// read at the loop's end) - its contract
				// stamps, the hand-off gate's feed, are gone
				// with the gate.
				b2sPresent := processExistsByName(b2sServerImageName)
				if sessionB2S.observe(c.SessionID, b2sPresent, time.Now()) {
					if b2sPresent {
						logf("watchdog: session %d: b2s server process: present (%s)", c.SessionID, b2sServerImageName)
					} else {
						logf("watchdog: session %d: b2s server process: absent", c.SessionID)
					}
				}
				// Target bookkeeping (FIX116 logging): the
				// resolved player target (target.go) is logged
				// when it appears, changes, or is lost, with
				// the rank that chose it - so a field log names
				// the window every focus duty will raise,
				// before any of them act.
				if focusTargetLog != c.SessionID {
					focusTargetLog = c.SessionID
					focusTargetHWND = 0
				}
				if ws.playerHWND != focusTargetHWND {
					if ws.playerHWND != 0 {
						logf("watchdog: session %d: focus target: %q window (hwnd %#x) - %s", c.SessionID, ws.playerClass, ws.playerHWND, ws.playerWhy)
					} else if focusTargetHWND != 0 {
						logf("watchdog: session %d: focus target lost - the player window is gone", c.SessionID)
					}
					focusTargetHWND = ws.playerHWND
				}
				// The hand-off cue for the resident launcher: a
				// player sighting has stamped for this session
				// (sighting.go - the editor frame is up from app
				// start and must never stamp this). Stamped once
				// per session; the log names the sighting rule.
				if c.GameWindowSeenUnix == 0 {
					if sighted, rule := gameWindowExists(c.GamePID, c.SessionID); sighted {
						logf("watchdog: game window up (pid %d), session %d (sighting: %s)", c.GamePID, c.SessionID, rule)
						writeContractMerged(func(mc *Contract) {
							if mc.GameWindowSeenUnix == 0 && (mc.SessionState == "loading" || mc.SessionState == "live") {
								mc.GameWindowSeenUnix = time.Now().Unix()
							}
						})
					}
				}
				// The resident launcher's hand-off cue: the
				// game's table RUNTIME exists (runtime.go).
				// The sighting above stamps seconds earlier -
				// off the editor's own canvas - while a real
				// load is still running, so the launcher waits
				// for THIS stamp before it leaves the room.
				// Stamped once per session, sighting-style.
				if c.RuntimeSeenUnix == 0 {
					if runtimeUp, runtimeRule := gameRuntimeExists(c.GamePID, c.SessionID); runtimeUp {
						if runtimeRule == runtimeRuleVPPlayer {
							logf("watchdog: game runtime up (pid %d), session %d (signature: %s)", c.GamePID, c.SessionID, runtimeRule)
						} else {
							logf("watchdog: game runtime up (pid %d), session %d", c.GamePID, c.SessionID)
						}
						writeContractMerged(func(mc *Contract) {
							if mc.RuntimeSeenUnix == 0 && (mc.SessionState == "loading" || mc.SessionState == "live") {
								mc.RuntimeSeenUnix = time.Now().Unix()
							}
						})
					}
				}
				// A loading session whose supervising launcher has
				// died is unsupervised: promote it to live, so the
				// game's death still brings a launcher back instead
				// of stranding the player at a desktop.
				promoted := false
				if c.SessionState == "loading" && c.LauncherPID > 0 && !processAlive(c.LauncherPID) {
					logf("watchdog: supervising launcher gone during load, session %d; promoting to live", c.SessionID)
					writeContractMerged(func(mc *Contract) {
						if mc.SessionState == "loading" {
							mc.SessionState = "live"
						}
					})
					promoted = true
				}
				// The focus sequence's anchor: the first tick
				// this watchdog observes the session's runtime
				// stamp (tracked in either session state - the
				// stamp lands during loading, while the
				// sequence's resolutions land near the
				// hand-off and after).
				if actRuntimeSession != c.SessionID {
					actRuntimeSession = c.SessionID
					actRuntimeMs = 0
				}
				if actRuntimeMs == 0 {
					if runtimeUp, _ := gameRuntimeExists(c.GamePID, c.SessionID); runtimeUp {
						actRuntimeMs = time.Now().UnixMilli()
					}
				}
				// (FIX175's load cover stood here: a
				// bridge hold requested at this settle
				// mark. FIX178 removes it — a session
				// created inside VPX's bring-up killed
				// VPX in the settle window. The load
				// stand is requested at LAUNCH instead;
				// the wiring lives at the session's
				// take-up tick, beside the header. No
				// request is written at the settle.)
				// The hand-off tick (focus.go): the first tick
				// the session is live with the supervising
				// launcher observed gone. The sequence
				// evaluates it immediately - the foreground at
				// that moment belongs to whatever the
				// launcher's exit left in front.
				handoff := (c.SessionState == "live" || promoted) && c.LauncherPID > 0 && !processAlive(c.LauncherPID)
				// The launch focus sequence (focus.go): fed
				// every tick of the session while the
				// focus_herding switch is on (the switch gates
				// the whole focus family, FIX116). It asserts
				// to the resolved player HWND only, verifies
				// by read-back, and ends the launch in a
				// logged FocusLocked or FocusUnresolved. An
				// assertion it orders - and the hand-off tick
				// itself - is recorded with the exit detector
				// (notePush: the detector counts excursions
				// from facts after our last foreground touch),
				// and it runs BEFORE the detector's tick
				// below, so the record precedes the reading.
				if c.FocusHerding && !sessionDiag.herdOff {
					nowMs := time.Now().UnixMilli()
					// The player-thread focus feed (fgwatch.go):
					// the player window's thread focus, logged
					// the moment it changes - the before/after
					// picture of every delivery below, and the
					// evidence that settles the next field
					// report whether or not any delivery
					// fires. A failed reader reports once per
					// session, and only while a target stands.
					if changed, failed := sessionFocusTracker.observe(c.SessionID, ws); failed {
						logf("watchdog: session %d: player thread focus: the focus reader is unavailable this session - focus duties run as in 1.1.6", c.SessionID)
					} else if changed {
						logf("watchdog: session %d: player thread focus: %s", c.SessionID, playerFocusDesc(ws))
					}
					// The FIX118 active-window feed (fgwatch.go):
					// the player thread's ACTIVE window, the
					// second half of the same reading, logged
					// the moment it changes - the state
					// FIX117's focus-only picture could not
					// show. Instrumentation only.
					if sessionActiveTracker.observe(c.SessionID, ws) {
						logf("watchdog: session %d: player thread active window: %s", c.SessionID, playerActiveDesc(ws))
					}
					res := sessionFocus.tick(nowMs, c.SessionID, actRuntimeMs, focusInputs{ws: ws, state: c.SessionState, handoff: handoff, actuationRung: actuationRung, actuationProbe: c.FocusActuationProbe})
					if res.notePush {
						sessionCloser.notePush(c.SessionID, nowMs)
					}
					switch res.action {
					case seqAssert:
						attempted, ok := activatePlayerWindow(c.GamePID, ws.playerHWND)
						if attempted {
							sessionCloser.notePush(c.SessionID, nowMs)
						}
						verdict := "refused"
						if ok {
							verdict = "accepted"
						}
						if sessionFocus.beforeIsGameFamily() {
							logf("watchdog: session %d: focus sequence: asserted the player window (foreground was %s - game window, not the player window - asserting; SetForegroundWindow %s)", c.SessionID, sessionFocus.before(), verdict)
						} else {
							logf("watchdog: session %d: focus sequence: asserted the player window (foreground was %s; SetForegroundWindow %s)", c.SessionID, sessionFocus.before(), verdict)
						}
						if sessionFocus.noteAssert(nowMs, attempted) == seqLogNoTarget {
							logf("watchdog: session %d: focus sequence: no player window to assert (standing down this attempt)", c.SessionID)
						}
					case seqSettleAssert:
						// FIX156: the settle guard's answer to
						// a grab - the same leaf, the same
						// exit-detector record, no verify
						// phase (the next tick's snapshot is
						// the read-back). The line names the
						// grabber and the player hold it
						// interrupted.
						attempted, ok := activatePlayerWindow(c.GamePID, ws.playerHWND)
						if attempted {
							sessionCloser.notePush(c.SessionID, nowMs)
						}
						verdict := "refused"
						if ok {
							verdict = "accepted"
						}
						if interrupted := sessionFocus.settleInterrupted(); interrupted > 0 {
							logf("watchdog: session %d: focus settle guard: answered %s (interrupted a %.1fs player hold) - asserting the player window; SetForegroundWindow %s", c.SessionID, sessionFocus.settleGrab(), float64(interrupted)/1000, verdict)
						} else {
							logf("watchdog: session %d: focus settle guard: answered %s (the player had not yet held the foreground) - asserting the player window; SetForegroundWindow %s", c.SessionID, sessionFocus.settleGrab(), verdict)
						}
					case seqLogSettleYield:
						logf("watchdog: session %d: focus settle guard: %s survived %d re-assertions - deliberate use; the guard stands down for this session", c.SessionID, sessionFocus.settleGrab(), settleYieldSurvivals)
					case seqDeliverFocus:
						// The FIX117 delivery: the rung leaf
						// performs the act; the line names the
						// rung and where the focus sat, so a
						// field log shows which act was used
						// and what it was working against.
						attempted, ok := deliverPlayerFocus(c.GamePID, ws.playerHWND, sessionFocus.deliverRung(), ws.machineryHWND)
						sessionFocus.noteDeliver(attempted)
						if attempted {
							verdict := "refused"
							if ok {
								verdict = "accepted"
							}
							// FIX118: the blind hand-off order
							// names itself inside the line.
							unconditionalWord := ""
							if sessionFocus.deliverWasUnconditional() {
								unconditionalWord = ", unconditional"
							}
							logf("watchdog: session %d: focus sequence: delivered focus to the player window (rung %d%s; focus was %s; leaf %s)", c.SessionID, sessionFocus.deliverRung(), unconditionalWord, sessionFocus.focusDesc(), verdict)
						} else {
							logf("watchdog: session %d: focus sequence: no player window to deliver focus to (standing down this attempt)", c.SessionID)
						}
					case seqProbe:
						// The FIX117 message probe (diagnostic
						// only, the contract's probe flag): the
						// line says "probe" outright so it can
						// never be mistaken for a real delivery.
						attempted := probePlayerFocus(c.GamePID, ws.playerHWND)
						sessionFocus.noteDeliver(attempted)
						if attempted {
							// FIX118: the blind hand-off probe
							// names itself inside the line.
							unconditionalWord := ""
							if sessionFocus.deliverWasUnconditional() {
								unconditionalWord = "; unconditional"
							}
							logf("watchdog: session %d: focus sequence: probe - posted activation messages to the player window (focus was %s; diagnostic only%s)", c.SessionID, sessionFocus.focusDesc(), unconditionalWord)
						} else {
							logf("watchdog: session %d: focus sequence: probe - no player window to probe (standing down this attempt)", c.SessionID)
						}
					case seqLogFocusNotDelivered:
						attemptsWord := "deliveries"
						if c.FocusActuationProbe {
							attemptsWord = "probes"
						}
						logf("watchdog: session %d: focus not delivered - the player window holds the foreground, but its thread focus stayed on %s after %d %s", c.SessionID, playerFocusDesc(ws), focusMaxAttempts, attemptsWord)
					case seqLogLocked:
						// FIX175/FIX178: the focus lock is
						// the load stand's designed end —
						// VPX is presenting, the hand-off
						// has landed, the bridge steps
						// aside.
						if seq, _ := endLoadHold(&sessionBridgeLoad); seq != 0 {
							logf("watchdog: session %d: load stand released (seq %d): focus locked - VPX is presenting; the bridge steps aside", c.SessionID, seq)
							// FIX179: the stand has ended; the
							// bridge that stood it has now held
							// a session up to another app's
							// focus — the recycle latch is
							// asked, and the service replaces
							// the bridge while the table plays.
							sessionRecycle.ask("the load stand released at the focus lock")
						}
						if sessionFocus.settleLockUsed() {
							logf("watchdog: session %d: focus locked - the player window (%q) holds the foreground (settle guard: locked %.1fs after runtime-up, %d grabs answered)", c.SessionID, sessionFocus.playerClass(), float64(sessionFocus.settleLockElapsed())/1000, sessionFocus.settleAssertCount())
						} else {
							logf("watchdog: session %d: focus locked - the player window (%q) holds the foreground", c.SessionID, sessionFocus.playerClass())
						}
					case seqLogUnresolved:
						logf("watchdog: session %d: focus unresolved - %s", c.SessionID, sessionFocus.reason())
					case seqLogReopen:
						logf("watchdog: session %d: focus sequence reopened - the player window lost the foreground inside the launch window", c.SessionID)
					}
				}
				// Focus herding serves the loading phase's
				// spawn settle ONLY (herdingAllowed): once the
				// session is live it never runs - on the VR rig
				// its only anchor there is the editor frame,
				// which it was caught forcing to the foreground
				// mid-play, polluting the exit detector's
				// signal below. Its assertion target is the
				// resolved player HWND when one exists.
				// FIX156: while the launch sequence's settle
				// guard is on duty it is the loading era's only
				// assertion path - it answers in one tick what
				// herding answers on a 2 s grace / 3 s interval,
				// and two brains never assert in the same era.
				// Herding resumes when the guard stands down -
				// except after a guard yield, when it stays
				// down for the session (deliberate use won;
				// herdBrain's own yield latch is session-wide
				// the same way).
				if herdingAllowed(c.FocusHerding && !sessionDiag.herdOff, c.SessionState) &&
					!sessionFocus.settleOnDuty() && !sessionFocus.settleYielded() {
					herdTick(c.GamePID, c.SessionID, time.Now(), ws.playerHWND)
				}
				// Foreground-change forensics (fgwatch.go):
				// in a live session, log every change of
				// foreground identity, from this tick's
				// snapshot - the blind-spot fix for the
				// mid-play input-loss reports (pad and
				// keyboard dead in bursts while the table
				// rendered fine; the inventory lines print
				// only when the game's window SET changes,
				// and the set is static mid-play, so a
				// foreground flicker left no trace). The
				// tracker is fed live ticks only; the load's
				// shuffle stays the inventory lines' story.
				// Logging only: no behavior reads it. FIX116:
				// a change also logs the new owner's window
				// inventory (noteForegroundOwner) - a thief's
				// identity used to stop at its class.
				// FIX191: the owner inventory is a census
				// dump, so its call is DEFERRED to the
				// flush point after the closer's fire
				// branch (fgOwnerNote below) — on the fire
				// tick the CLOSE_APP send precedes it.
				fgOwnerNote := false
				if c.SessionState == "live" {
					if ch, changed := sessionFGTracker.observe(c.SessionID, ws); changed {
						logf("watchdog: session %d: foreground changed: %s -> %s", c.SessionID, ch.oldSide(), ch.newSide())
						fgOwnerNote = true
					}
				}
				// The live-session focus guard (guard.go):
				// once the launch sequence has ended and the
				// session is live, take the foreground back
				// only from known bystanders and the game's
				// own window family - never the editor, never
				// against deliberate-use evidence, never past
				// the per-window cap - under the same switch.
				// It pauses while either close ladder is in
				// flight. A reclamation is recorded with the
				// exit detector exactly like the sequence's
				// assertions, and it likewise runs BEFORE the
				// detector's tick below.
				if c.FocusHerding && !sessionDiag.herdOff && c.SessionState == "live" && sessionFocus.done() {
					nowMs := time.Now().UnixMilli()
					closerBusy := sessionCloser.stage == 1 || sessionCloser.stage == 2 ||
						sessionHold.stage == 1 || sessionHold.stage == 2
					gres := sessionGuard.tick(nowMs, c.SessionID, ws, closerBusy)
					switch gres.action {
					case guardAssert:
						attempted, _ := activatePlayerWindow(c.GamePID, ws.playerHWND)
						if attempted {
							sessionCloser.notePush(c.SessionID, nowMs)
							logf("watchdog: session %d: focus guard: %s", c.SessionID, gres.detail)
						}
					case guardLog:
						logf("watchdog: session %d: focus guard: %s", c.SessionID, gres.detail)
					}
				}
				// Session-close duty (closer.go) - the only exit
				// path in play, and unconditional: the exit
				// detector watches the foreground (in a live,
				// sighted session that has seen play take the
				// foreground away from the editor, the editor
				// holding the foreground across the confirm
				// tick means the table exit landed there) and asks VPX to
				// close - orderly, escalating, never a kill.
				// The decision is shared logic; the sends are
				// platform leaves. When VPX dies, the ordinary
				// death path below relaunches the launcher.
				sightedNow, _ := gameWindowExists(c.GamePID, c.SessionID)
				// FIX191: the FEC target cache is fed from
				// every closer tick's snapshot, silently —
				// the editor handle the fire tick sends to
				// is the one the session's snapshots have
				// resolved all along (closer.go's
				// fecTargetCache).
				sessionFECTarget.note(c.SessionID, ws.editorHWND)
				// FIX174: the bridge front stage (bridge.go)
				// stands in front of the closer's CLOSE_APP.
				// While a stage waits for this session, the
				// closer does not tick at all — its stage
				// clock stands rewound at the pre-fire stage,
				// so when the wait ends the ladder's timing
				// base is the real send and the ladder runs
				// exactly as in 1.1.58, only later by the
				// wait. The wait's own facts come from this
				// tick's snapshot (the editor's foreground is
				// the exit's standing evidence) and the
				// bridge's status file. FIX191: a stage
				// WAITS only under the NC seam
				// (PVLDS_FIX191_NC=bookworkfirst) — the
				// shipping order sends first and begins the
				// stage standing-only in the fire branch
				// below, so this branch is the seam's road
				// and a shipping run never enters it.
				closerNowMs := time.Now().UnixMilli()
				var act closeAction
				var armedNow bool
				closerTicked := false // FIX175: the suspicion stage below feeds only on ticks the closer consumed
				if sessionBridgeStage.waiting && sessionBridgeStage.sessionID == c.SessionID {
					holdingNow := sessionBridge.holding(sessionBridgeStage.seq)
					switch sessionBridgeStage.poll(closerNowMs, ws.fgIsEditor, holdingNow) {
					case bridgeStageWait:
						act, armedNow = closeNone, false
					case bridgeStageEvaporate:
						// The exit is not standing: cancel
						// the hold and resume the ordinary
						// watch below (the tick resets the
						// sustain on the same facts).
						cancelBridgeHold()
						sessionBridgeStage.standing = false
						logf("watchdog: session %d: bridge hold (seq %d) cancelled - the editor lost the foreground during the wait; the exit is not standing", c.SessionID, sessionBridgeStage.seq)
						// FIX179: the hold has ended on this
						// road — the recycle latch is asked.
						sessionRecycle.ask("the exit hold was cancelled in the wait")
						act, armedNow = sessionCloser.tick(closerNowMs, c.SessionID, c.SessionState, true, sightedNow, c.RuntimeSeenUnix > 0, ws)
						closerTicked = true
					case bridgeStageProceed:
						if holdingNow {
							logf("watchdog: session %d: the bridge is holding (seq %d); the close proceeds", c.SessionID, sessionBridgeStage.seq)
						} else {
							logf("watchdog: session %d: the bridge did not report holding within %dms; the close proceeds without it", c.SessionID, bridgeHoldWaitMs)
							// FIX179: the timeout is a hold
							// end on this side too (the
							// brief's census names it): the
							// bridge never reported holding —
							// it may be parked deaf, session
							// 538's shape exactly — so the
							// standing hold is closed out
							// seq-precisely and the recycle
							// is asked; the fresh bridge is
							// awake for the next episode.
							// (The holding-proceed road above
							// is untouched: a hold the bridge
							// IS presenting stands until the
							// bridge's own rules end it, and
							// the observer recycles after it.)
							if cancelHoldSeq(sessionBridgeStage.seq) {
								sessionRecycle.ask("the bridge did not report holding")
							}
							sessionBridgeStage.standing = false
						}
						act, armedNow = sessionCloser.tick(closerNowMs, c.SessionID, c.SessionState, true, sightedNow, c.RuntimeSeenUnix > 0, ws)
						closerTicked = true
					}
				} else {
					act, armedNow = sessionCloser.tick(closerNowMs, c.SessionID, c.SessionState, true, sightedNow, c.RuntimeSeenUnix > 0, ws)
					closerTicked = true
					if (act == closeFEC || act == closeNeverPlayed) && bridgeGateArmed(sessionDiag.bridgeOff, sessionBridge.live) {
						if !fix191BookworkFirst {
							// FIX191: exit detected — the SEND
							// goes first, this tick, ahead of
							// the adoption and every census
							// line the tick still owes.
							// runExitFire owns the order: the
							// send closure sends (the cached
							// handle first) and writes the
							// send line; the bookwork closure
							// then adopts or requests the
							// hold and begins the stage
							// STANDING-ONLY — the hold stands
							// for the return, but no wait
							// ever freezes the closer again,
							// so the ladder's grace clock
							// runs from the real send.
							fireAct := act
							fireAck := runExitFire(func() bool {
								ack := closeAppSend(c.GamePID, sessionFECTarget.hwndFor(c.SessionID))
								logCloseAppSent(c.SessionID, fireAct, &sessionCloser, ack)
								return ack
							}, func() {
								seq := sessionSuspect.take(c.SessionID)
								adopted := seq != 0
								if !adopted {
									seq = requestBridgeHold(cardPathForHold(c, sessionDiag.bridgeNoart))
								}
								sessionBridgeStage.beginStanding(c.SessionID, seq)
								if adopted {
									logf("watchdog: session %d: exit detected; CLOSE_APP sent - the suspicion hold (seq %d) stands adopted for the return", c.SessionID, seq)
								} else {
									logf("watchdog: session %d: exit detected; CLOSE_APP sent - bridge hold requested (seq %d) for the return", c.SessionID, seq)
								}
							})
							// FIX192: the closer learns the
							// fire's outcome - an
							// unacknowledged fire leaves
							// stage 1 standing on the
							// repeat road for the ticks
							// that follow (the switch's
							// closeFECRepeat case).
							sessionCloser.noteFECResult(fireAck)
							act = closeNone
						} else {
							// NC seam (PVLDS_FIX191_NC=bookworkfirst):
							// FIX190's order exactly. Exit detected:
							// the hold goes FIRST.
							// The closer is rewound to its
							// pre-fire stage (its sustain and
							// arming facts stand; only the fire
							// is un-spent), the send is suppressed
							// this tick, and the stage polls from
							// the next tick on. When the wait
							// ends, the resumed tick re-fires on
							// the standing sustain and the switch
							// below sends, unchanged.
							// FIX175: a standing SUSPICION hold is
							// adopted — its seq, no second
							// request (the bridge is already
							// presenting it; a fresh request
							// would restart the hold it holds).
							seq := sessionSuspect.take(c.SessionID)
							adopted := seq != 0
							if !adopted {
								seq = requestBridgeHold(cardPathForHold(c, sessionDiag.bridgeNoart))
							}
							sessionBridgeStage.begin(c.SessionID, seq, closerNowMs)
							sessionCloser.stage = 0
							sessionCloser.actionAtMs = 0
							if adopted {
								logf("watchdog: session %d: exit detected; the suspicion hold (seq %d) stands adopted ahead of CLOSE_APP", c.SessionID, seq)
							} else {
								logf("watchdog: session %d: exit detected; bridge hold requested (seq %d) ahead of CLOSE_APP", c.SessionID, seq)
							}
							act = closeNone
						}
					}
				}
				// FIX175: the suspicion stage (bridge.go).
				// Fed on the ticks the closer consumed,
				// while no exit stage waits (a waiting
				// stage owns the episode — its hold was
				// adopted or requested at the fire): the
				// detector's suspicion, read off the state
				// its tick just left, requests the hold at
				// the episode's first tick — the whole
				// confirm ahead of the fire — and its
				// breaking cancels the hold again (the
				// evaporation road). bridge=confirm stands
				// the stage down: holds then come only
				// from the fire above, as in 1.1.59.
				if closerTicked && !sessionBridgeStage.waiting &&
					bridgeSuspectGateArmed(sessionDiag.bridgeOff, sessionDiag.bridgeConfirm, sessionBridge.live) {
					switch sessionSuspect.observe(c.SessionID, sessionCloser.suspicion(ws.playerHWND == 0), cardPathForHold(c, sessionDiag.bridgeNoart)) {
					case suspectRequested:
						logf("watchdog: session %d: exit suspected; bridge hold requested (seq %d) ahead of the detector's confirmation", c.SessionID, sessionSuspect.seqStanding())
					case suspectCancelled:
						logf("watchdog: session %d: the suspicion evaporated; bridge hold cancelled - the closer resumes its ordinary watch", c.SessionID)
						// FIX179: the hold has ended on this
						// road — the recycle latch is asked.
						sessionRecycle.ask("the suspicion hold was cancelled")
					}
				}
				if armedNow {
					logf("watchdog: session %d: exit detector armed", c.SessionID)
				}
				switch act {
				case closeFEC:
					// The ungated road (no bridge bookkeeping
					// in front of it): the send is the tick's
					// act here too — FIX191's cached-handle
					// send, the standing send line. FIX192:
					// the closer learns the outcome (an
					// unacknowledged send leaves the repeat
					// road standing).
					ack := closeAppSend(c.GamePID, sessionFECTarget.hwndFor(c.SessionID))
					logCloseAppSent(c.SessionID, act, &sessionCloser, ack)
					sessionCloser.noteFECResult(ack)
				case closeNeverPlayed:
					// FIX153: the never-played bound - the
					// table failed into its editor and no
					// play ever latched. The same orderly
					// request; when VPX dies the death path
					// below relaunches the launcher. FIX192:
					// the bound enters the same stage 1, so
					// its send is noted the same way and
					// the repeat road covers it uniformly.
					ack := closeAppSend(c.GamePID, sessionFECTarget.hwndFor(c.SessionID))
					logCloseAppSent(c.SessionID, act, &sessionCloser, ack)
					sessionCloser.noteFECResult(ack)
				case closeFECRepeat:
					// FIX192: stage 1 stands unacknowledged
					// - the fire's shot (and any repeats
					// since) timed out against the editor
					// thread's teardown work and was lost.
					// Send again, through the same FIX191
					// road (the cached handle first, the
					// enumeration fallback), and note the
					// outcome: an ack ends the repeats,
					// another miss leaves the road standing
					// for the next tick, until the grace
					// boundary hands the episode back to
					// the ladder. No bridge bookkeeping
					// rides a repeat: the stage already
					// stands adopted from the fire.
					ack := closeAppSend(c.GamePID, sessionFECTarget.hwndFor(c.SessionID))
					attempt := sessionCloser.noteFECResult(ack)
					logCloseAppRepeat(c.SessionID, attempt, ack)
				case closeWMClose:
					ok := sendEditorClose(ws.editorHWND)
					logf("watchdog: session %d: VPX still open after the FrontEndControls request; sent WM_CLOSE to the editor window (posted: %v)", c.SessionID, ok)
				case closeGiveUp:
					logf("watchdog: session %d: VPX did not close after FrontEndControls + WM_CLOSE; leaving VPX alone", c.SessionID)
					// FIX166: the closer's session-end
					// judgement is final even though the
					// editor still stands — a HOLDING
					// launcher resumes on the judgement, not
					// on the editor closing (return_logic.go
					// carries the law and its recorded
					// consequence). Not holding: the give-up
					// stays log-only, exactly as today.
					if decideReturnSignal(c.SessionState, c.HoldResident, launcherAlive(c, 0)) {
						signalReturn(c, "the closer gave up on the standing editor - the session-end judgement stands")
						// FIX182: the signal completes the
						// exit EPISODE, but no road cancels
						// the exit hold at a completion any
						// more (FIX181 did, here and at the
						// two death sites below — the card
						// dropped seconds before the room
						// presented, and the field saw the
						// desktop). A standing exit hold
						// ends at the stamp watch (the room
						// stamp passing its request, or the
						// bound), at the bridge's own
						// release, or as the next run's
						// inherited hold.
					} else if !fix167OldLog {
						// FIX167: the give-up site confesses a
						// refusal too (the census's second
						// site — it was silent when the gate
						// refused, exactly like the death path
						// was; return_logic.go names the law).
						logf("watchdog: session %d: the return was not signalled (%s); the session stands consumed by the closer's judgement alone", c.SessionID, refusalWithDeath(c, sessionDeathWatch))
					}
				}
				// FIX191: the tick's deferred census dumps
				// print here — the snapshot's staged window
				// inventory and the foreground owner's —
				// after the closer's fire branch, so on the
				// fire tick the CLOSE_APP send line precedes
				// them both. On every other tick they print
				// at this same point: one home, no drift.
				flushWindowInventory()
				if fgOwnerNote {
					noteForegroundOwner(c.SessionID, ws)
				}
				// Hold-exit (HOLD-EXIT): the hold watch has
				// fired for this session — the player held
				// D-pad right through the threshold, the
				// deliberate shut-everything-down gesture.
				// Stamp the contract (the app-exit signal a
				// resident launcher consumes) and drive the
				// same orderly ladder at VPX. When VPX dies,
				// the death path below reads the fired latch
				// and stands the works down instead of
				// relaunching; if the ladder gives up, the
				// session simply continues — the player is
				// never left with a dead watch.
				if holdW.firedForSession(c.SessionID) {
					nowMs := time.Now().UnixMilli()
					if sessionHold.sessionID != c.SessionID {
						sessionHold = holdLadder{sessionID: c.SessionID, stage: 1, actionAtMs: nowMs}
						writeContractMerged(func(mc *Contract) {
							if mc.SessionID == c.SessionID && mc.HoldExitFiredUnix == 0 {
								mc.HoldExitFiredUnix = time.Now().Unix()
							}
						})
						ack := sendFrontEndControlsClose(c.GamePID)
						logf("watchdog: session %d: hold-exit fired (D-pad right held %dms) - signal stamped in the contract; sent PinSim::FrontEndControls CLOSE_APP (acknowledged: %v)", c.SessionID, holdExitThresholdMs, ack)
					} else if sessionHold.stage == 1 && nowMs-sessionHold.actionAtMs >= fecGraceMs {
						sessionHold.stage = 2
						sessionHold.actionAtMs = nowMs
						ok := sendEditorClose(ws.editorHWND)
						logf("watchdog: session %d: hold-exit: VPX still open after the FrontEndControls request; sent WM_CLOSE to the editor window (posted: %v)", c.SessionID, ok)
					} else if sessionHold.stage == 2 && nowMs-sessionHold.actionAtMs >= closeGiveUpMs {
						sessionHold.stage = 3
						logf("watchdog: session %d: hold-exit: VPX did not close after FrontEndControls + WM_CLOSE; leaving VPX alone (the session continues)", c.SessionID)
					}
				}
			} else if sawGameAlive {
				sawGameAlive = false
				// FIX175/FIX178 census: a load stand
				// standing at the game's death spans the
				// load (the lock never landed) — the
				// session it covered is over, on every
				// road below alike (the failed-load mark,
				// the return signal, the relaunch, the
				// hold-exit disarm), so the cancel is
				// written here, ahead of the split. (A
				// suspicion or exit-stage hold is NOT
				// cancelled here or at any completion
				// road below — FIX182: it stands across
				// the return and ends at the stamp
				// watch, at the bound, at the bridge's
				// own release, or as the next run's
				// inherited hold; the failed-load mark
				// and the hold-exit disarm are covered
				// by the census at bridge.go's stamp
				// watch.)
				if seq, _ := endLoadHold(&sessionBridgeLoad); seq != 0 {
					logf("watchdog: session %d: load stand released (seq %d): the game died during the load", c.SessionID, seq)
					// FIX179: the stand has ended on this
					// road too — the recycle latch is asked;
					// the service replaces the bridge once
					// no hold is wanted (a suspicion or
					// exit-stage hold standing for the
					// return defers it past that hold's own
					// end, by the gate's law).
					sessionRecycle.ask("the load stand released at the game's death")
				}
				// FIX174: a bridge stage waiting on this
				// session's close ends its wait here — the
				// close it stood in front of will never be
				// sent (the game died on its own).
				// FIX182 carries the hold's story from
				// here: the death completes the exit
				// EPISODE, and the roads below (the
				// return signal, the relaunch) set the
				// room in motion — but the hold itself
				// is not ended at any of them. It stands
				// across the return and ends at the
				// stamp watch (bridge.go's
				// observeExitHoldFinish), at the bound,
				// or at the bridge's own release (the
				// observer closes those ends out).
				// FIX181 cancelled at the completion
				// roads and the field saw the desktop
				// in the seconds before the room
				// presented; FIX174's reliance on the
				// bridge seeing the stamp unaided is
				// what the watch replaces — this side
				// now reads the same stamp and finishes
				// the hold itself. The hold-exit disarm
				// road above is the stated exemption:
				// the contract disarms in the same write
				// and this process stands down — the
				// bridge's disarm rule ends the hold,
				// and the next run's start census
				// judges whatever bridge still shows
				// one.
				if sessionBridgeStage.sessionID == c.SessionID {
					sessionBridgeStage.endWait()
				}
				if holdW.firedForSession(c.SessionID) {
					// HOLD-EXIT: VPX died under a fired hold —
					// the works stand down, no return trip. The
					// disarm names the gesture; the deferred
					// PINemHi close at this process's exit is
					// the watcher's end, as for any true exit.
					logf("watchdog: game process died, session %d; the hold-exit was fired - disarming (hold exit) and standing down", c.SessionID)
					writeContractMerged(func(mc *Contract) {
						mc.Armed = false
						mc.DisarmReason = "hold exit"
						mc.SessionState = "idle"
						mc.GamePID = 0
					})
					return
				}
				if c.SessionState == "loading" && c.LauncherPID > 0 && processAlive(c.LauncherPID) {
					// Died during the load, and the resident launcher
					// is right there to show the failure. Terminal:
					// mark it failed and NEVER relaunch for it.
					logf("watchdog: game died during load, session %d; marking failed (launcher resident)", c.SessionID)
					writeContractMerged(func(mc *Contract) {
						if mc.SessionState == "loading" {
							mc.SessionState = "failed"
							mc.GamePID = 0
						}
					})
				} else if decideReturnSignal(c.SessionState, c.HoldResident, launcherAlive(c, 0)) {
					// FIX166: the launcher never left — it is
					// resident and holding for exactly this
					// moment (return_logic.go). Signal the
					// return through the contract instead of
					// spawning a twin beside it; the resident
					// room resumes in place. A resident that
					// is NOT alive fails the decision's third
					// conjunct and takes the relaunch below,
					// exactly as today.
					logf("watchdog: game process died, session %d; the launcher is resident (stay-in-VR hold)", c.SessionID)
					signalReturn(c, "game exited")
					// FIX182: the signal completes the
					// exit EPISODE, not the exit HOLD —
					// FIX181 cancelled the hold here and
					// the card dropped before the room
					// presented. The hold stands across
					// the return: the resident's own
					// resume stamps the room focus, and
					// the stamp watch finishes the hold
					// when it observes that stamp pass
					// (or at the bound, or the bridge's
					// own release ends it first). Sessions
					// 542-546 never reached this road
					// (their launcher died in the load);
					// the relaunch road below is the one
					// their shape exercises.
					continue
				} else {
					logf("watchdog: game process died, session %d; relaunching launcher", c.SessionID)
					// FIX167: a LIVE session's death on this
					// road confesses why the return was not
					// signalled (return_logic.go's
					// returnRefusal) — session 496's plain
					// line above was identical for three
					// different gates. The standing line is
					// untouched; this is its footnote.
					if c.SessionState == "live" && !fix167OldLog {
						logf("watchdog: session %d: the return was not signalled (%s); the standing relaunch road stands", c.SessionID, refusalWithDeath(c, sessionDeathWatch))
					}
					// FIX182: the relaunch completes the
					// exit EPISODE, not the exit HOLD —
					// the game is over and the room is
					// coming back, but the hold stands
					// across the return and ends at the
					// stamp watch: this process observes
					// the relaunched room's stamp if it
					// lives that long, and if the
					// twin-instance handover kills it
					// first, the next run inherits the
					// hold at its start census and its
					// watch finishes it there. This is
					// the road sessions 542-546 took five
					// times running — on FIX181's law the
					// cancel here dropped their cards
					// seconds before their rooms
					// presented, and the field saw the
					// desktop in the gap.
					relaunch(c, "game exited")
					continue
				}
			} else if c.GameStartedUnix > 0 && now-c.GameStartedUnix > pendingTimeoutSec && !launcherAlive(c, 0) {
				// The launcher spawned... something that never
				// appeared, and the launcher is gone too. Bring the
				// player back rather than stranding them at a desktop.
				logf("watchdog: session %d never materialised in %ds; relaunching launcher", c.SessionID, pendingTimeoutSec)
				relaunch(c, "session never materialised")
				continue
			}
		} else {
			sawGameAlive = false
		}

		// FIX154: the name window's expiry judgement
		// (namewindow.go) - one per tick, fed the
		// session's latched B2S sighting (the tracker's
		// latch read only when it belongs to THIS
		// session, so a previous session's sighting is
		// never spent on this one's window). The ticks
		// that `continue` above judge a tick late; the
		// stand-down returns are covered by the deferred
		// drop.
		b2sSeen := sessionB2S.sessionID == c.SessionID && sessionB2S.seenUnix() != 0
		judgeNameWindow(c, b2sSeen, time.Now())

		// ---- PINemHi watcher duty (pinemhi.go) ------------------
		// APPRUN (2026-11-17): the watcher starts - or is
		// adopted - at the run's FIRST table session and then
		// stays up for the whole app run: across tables, room
		// idles and desk sojourns. Nothing in this duty ever
		// closes it; the only close is the deferred exit close
		// at stand-down (true app exit), which covers started
		// and adopted alike. The run latch is fed every tick.
		// Off means this block does nothing at all.
		// WATCHERFIX: the failed-start latch follows the contract's
		// manage/folder values - a change to either is a new spell.
		pinemhiLatch.sync(c.PinemhiManage, c.PinemhiFolder)
		pinemhiWanted := pinemhiRun.wanted(sessionActive)
		if c.PinemhiManage && pinemhiWanted && c.PinemhiWatcherState == "" {
			exe := pinemhiExePath(c.PinemhiFolder)
			if !pinemhiFileExists(exe) {
				if !pinemhiMissingLog {
					pinemhiMissingLog = true
					if exe == "" {
						logf("watchdog: pinemhi: management is on but no PINemHi folder is in the contract; leaving the watcher alone")
					} else {
						logf("watchdog: pinemhi: management is on but %s is not there; leaving the watcher alone", exe)
					}
				}
			} else {
				pinemhiMissingLog = false
				pids := findPIDsByExe(exe)
				running := len(pids) > 0
				switch pinemhiDecide(c.PinemhiManage, c.PinemhiWatcherState, running) {
				case pinemhiAdopt:
					pid := pids[0]
					logf("watchdog: pinemhi: watcher already running (pid %d); adopted - PVLDS closes it when the app exits, like one it started", pid)
					writeContractMerged(func(mc *Contract) {
						if mc.PinemhiWatcherState == "" {
							mc.PinemhiWatcherState = "adopted"
							mc.PinemhiWatcherPID = pid
						}
					})
				case pinemhiStart:
					// WATCHERFIX: the watcher starts INSIDE its own
					// folder (it resolves pinemhi.ini relative to its
					// working directory), and a failed start latches
					// for the spell - logged once, never retried per
					// tick. A latched spell stays quiet here; the
					// adopt check above still runs every tick.
					if !pinemhiLatch.mayStart() {
						// latched: a start already failed this spell
					} else if pid, serr := startDetachedInDir(exe, nil, c.PinemhiFolder); serr != nil {
						pinemhiLatch.recordFailure()
						logf("watchdog: pinemhi: could not start the watcher at %s: %v", exe, serr)
					} else {
						logf("watchdog: pinemhi: started the watcher (pid %d); it stays up for the whole app run - PVLDS closes it when the app exits", pid)
						writeContractMerged(func(mc *Contract) {
							if mc.PinemhiWatcherState == "" {
								mc.PinemhiWatcherState = "started"
								mc.PinemhiWatcherPID = pid
							}
						})
					}
				}
			}
		}
		// The NC seam's session-end close (pinemhi.go): under
		// the law pinemhiCloseAtSessionEnd always answers false
		// and this block never fires - a table's end closes
		// nothing. Under PVLDS_PINEMHI_NC=closeearly an adopted
		// watcher is closed the moment no session is active,
		// and the integration smoke's no-early-close leg fails
		// by name. Production never sets the seam.
		if c.PinemhiManage && !sessionActive && pinemhiCloseAtSessionEnd(c.PinemhiManage, c.PinemhiWatcherState) {
			if c.PinemhiWatcherPID > 0 && processAlive(c.PinemhiWatcherPID) {
				closePinemhiProcess(c.PinemhiWatcherPID, "session over")
			}
			writeContractMerged(func(mc *Contract) {
				if mc.PinemhiWatcherState == "adopted" {
					mc.PinemhiWatcherState = ""
					mc.PinemhiWatcherPID = 0
				}
			})
		}
		// A watcher on record that died on its own - started or
		// adopted, mid-session or at idle: the record is a stale
		// fact. Clear it (under management only - off means the
		// record is never touched either) so the duty above
		// re-decides: with the run latch set, a fresh watcher is
		// started or adopted in its place, keeping the run's
		// watch continuous even when the process was not. A
		// leftover record from a crashed run clears the same
		// way on this watchdog's first ticks.
		if c.PinemhiManage && c.PinemhiWatcherState != "" && c.PinemhiWatcherPID > 0 && !processAlive(c.PinemhiWatcherPID) {
			logf("watchdog: pinemhi: the watcher on record (pid %d, %s) is gone; clearing ownership", c.PinemhiWatcherPID, c.PinemhiWatcherState)
			writeContractMerged(func(mc *Contract) {
				if mc.PinemhiWatcherState != "" && mc.PinemhiWatcherPID > 0 && !processAlive(mc.PinemhiWatcherPID) {
					mc.PinemhiWatcherState = ""
					mc.PinemhiWatcherPID = 0
				}
			})
		}

		// ---- stale watch ----------------------------------------
		if !alive && !launcherAlive(c, relaunchedPID) && c.LastCheckinUnix > 0 && now-c.LastCheckinUnix > staleTimeoutSec {
			logf("watchdog: no launcher check-in for %ds; stale watch, standing down", now-c.LastCheckinUnix)
			return
		}
	}
}
