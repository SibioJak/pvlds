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
//
// FIX179 (the field's verdict on the load stand,
// session 538): the stand WORKED — and the exit
// then flashed, because the bridge never saw the
// exit hold at all. The bridge's hold loop polls
// events and the contract at the top, then blocks
// in xrWaitFrame; once VPX took focus, VD parked
// the unfocused bridge's frame wait and the loop
// never turned again — no release line for the
// stand, no sight of the exit request, the watchdog
// waited its 1500 ms and closed uncovered. A
// bridge that has held a session through another
// app's focus is deaf afterwards. The bridge
// program is Claude's and stays untouched; this
// side routes around the deafness by RECYCLE:
// every hold is served by a bridge that has never
// been parked. A bridgeRecycle latch is asked by
// every road that ends a hold (the census is in
// main.go where the roads live, and in the
// observer below for the ends the bridge writes
// itself) and serviced once per tick only when no
// hold is wanted anywhere — it terminates the
// run's bridge and spawns a fresh one, which idles
// awake for whatever comes next. The run start
// gains the same census (prepareAtStart): a
// previous incarnation's bridge still alive is
// adopted when its status proves it awake, and
// cleared before the spawn when it is wedged.
// And the holding read gains the bridge's pid, so
// a recycled-away process's last status can never
// satisfy a new hold's wait.
//
// FIX180 (Chris's call): the card stops being a
// blank slab — it shows the launched table's art.
// The launcher owns the art: at perform_launch it
// writes the prepared face image beside the
// contract and names it in its own contract field,
// game_card_art_path (cleared at check-in, like
// game_table_path). This side never originates
// that field; on EVERY hold request — the load
// stand and the exit holds alike, the session's
// game being the same at both ends — the request
// copies it into bridge_card_path, this side's own
// field, through the one decision cardPathForHold:
// the session's bridge=noart latch (diag.go) reads
// "" instead, restoring the plain dark card without
// touching any other bridge behaviour. A game with
// no art leaves the launcher's field empty, and
// the copy is empty with it.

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

// bridgeExePathOverride is a bench seam (the
// swapBridgeContract pattern — a package global a
// test swaps and restores): when set, bridgeExePath
// answers it, so a leg can stand a fake bridge
// where the recycle machinery can reach it.
// Production never sets it.
var bridgeExePathOverride string

// bridgeExePath is the bridge's home: beside THIS
// executable (the install folder), never the contract
// folder — the app data dir holds no binaries.
func bridgeExePath() string {
	if bridgeExePathOverride != "" {
		return bridgeExePathOverride
	}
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

// cardPathForHold is the one card-face decision
// every hold request shares (FIX180), kept pure
// for the bench: the face a hold's card wears is
// the contract's game_card_art_path — the launched
// game's art, the launcher's field, which this
// process only reads — unless the session's diag
// latched bridge=noart, which restores the plain
// dark card ("") without touching any other
// bridge behaviour. A game with no art has an
// empty field, and the answer is empty with it.
func cardPathForHold(c *Contract, noart bool) string {
	if noart || c == nil {
		return ""
	}
	return c.GameCardArtPath
}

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
// earlier hold left standing. FIX180: bridge_card_
// path rides the same discipline — cardPath (the
// caller's cardPathForHold answer) is written in
// the same write, so no hold inherits an earlier
// hold's face either; empty is the plain dark
// card. Returns the seq the bridge will report
// against.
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
// FIX180: cardPath is the caller's cardPathForHold
// answer — the card shows the leaving table's art.
func requestBridgeHold(cardPath string) (seq int64) {
	return requestBridgeHoldCap(cardPath, 0)
}

// requestLoadStand asks the bridge to stand for a
// LOAD (FIX178): the request goes out on the
// session's take-up tick, and its cap is
// bridgeLoadMaxHoldMs — a slow table must not hit
// the 45 s default mid-load. FIX180: cardPath is
// the caller's cardPathForHold answer — the card
// shows the entering table's art through the load.
func requestLoadStand(cardPath string) (seq int64) {
	return requestBridgeHoldCap(cardPath, bridgeLoadMaxHoldMs)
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

// readBridgeStatus reads the bridge's status file,
// the bridge's only report. ok is false when the
// file is absent or unreadable — a bridge that has
// not written yet (or is gone) has said nothing,
// and every reader treats silence as not-holding,
// not-ended, not-awake.
func readBridgeStatus() (bridgeStatus, bool) {
	data, err := os.ReadFile(bridgeStatusPath())
	if err != nil {
		return bridgeStatus{}, false
	}
	var st bridgeStatus
	if err := json.Unmarshal(data, &st); err != nil {
		return bridgeStatus{}, false
	}
	return st, true
}

// bridgeHolding reports the bridge's own word: its
// status file says state "holding" for THIS seq —
// its first frame is up and the headset is covered.
// FIX179: the status must also name the bridge
// process the caller answers for (bridgePID, 0 =
// no pid discipline). After a recycle the status
// file still stands exactly as the dead process
// left it until its replacement writes its own —
// a stale "holding" naming the old pid must never
// satisfy a new hold's wait, and the pid is what
// tells the two processes' words apart (the seq
// alone cannot: the file is shared ground).
func bridgeHolding(seq int64, bridgePID int) bool {
	st, ok := readBridgeStatus()
	if !ok {
		return false
	}
	if st.State != "holding" || st.HoldSeq != seq {
		return false
	}
	if bridgePID > 0 && st.PID != bridgePID {
		return false
	}
	return true
}

// holding is bridgeHolding judged against the
// bridge THIS run answers for (bridgeRun.pid) —
// the exit stage's wait reads the status through
// it, so a recycled-away bridge's word is void.
func (b *bridgeRun) holding(seq int64) bool {
	return bridgeHolding(seq, b.pid)
}

// bridgeRun is the run's bridge spawn state: one
// spawn attempt per watchdog run, its outcome latched
// (a failed or absent bridge is never retried per
// tick — the run simply proceeds without it).
// FIX179: the run also records the bridge process
// it answers for (pid — spawned here, or adopted
// at the start census) and the spawn mode it used
// (warm), because the recycle terminates that pid
// and respawns in the same mode, and the holding
// read judges the status file against that pid.
type bridgeRun struct {
	attempted bool
	live      bool
	pid       int
	warm      bool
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

// spawnNow performs the one spawn act — the bridge
// exe beside this one, in the run's recorded mode —
// and records the outcome on the run. Shared by the
// run start (ensureSpawned / prepareAtStart) and
// the recycle. Absent exe or a failed start logs
// and the run proceeds without the bridge, the exit
// order unchanged: a missing bridge degrades to
// the pre-bridge behaviour, never a blocked close.
func (b *bridgeRun) spawnNow() {
	exe := bridgeExePath()
	if exe == "" || !pinemhiFileExists(exe) {
		logf("watchdog: bridge: pvlds_bridge.exe is not beside the watchdog; running without the bridge (the exit order is unchanged)")
		return
	}
	pid, err := startDetached(exe, bridgeSpawnArgs(b.warm))
	if err != nil {
		logf("watchdog: bridge: could not start %s: %v; running without the bridge (the exit order is unchanged)", exe, err)
		return
	}
	b.live = true
	b.pid = pid
	mode := "lazy"
	if b.warm {
		mode = "warm"
	}
	logf("watchdog: bridge: started pvlds_bridge.exe (pid %d, %s); it idles on the contract until a hold is requested", pid, mode)
}

// ensureSpawned makes the run's one spawn attempt:
// the bridge exe beside this one, in warm mode
// (FIX175: the instance is created at start; the
// diag's bridge=lazy restores the lazy spawn, where
// the instance is created at the first hold).
func (b *bridgeRun) ensureSpawned(warm bool) {
	if b.attempted {
		return
	}
	b.attempted = true
	b.warm = warm
	b.spawnNow()
}

// bridgeDefaultMaxHoldMs mirrors the bridge's own
// default safety cap (45 s), which it runs under
// when a hold request writes bridge_max_hold_ms 0.
// The start census's staleness bound is built from
// it (and from the contract's written cap when one
// stands).
const bridgeDefaultMaxHoldMs = 45000

// bridgeWedgedGraceMs is the slack the start census
// allows a standing hold's status beyond the hold's
// own cap before the bridge is judged parked inside
// it: the bridge polls its release rules ~10 times
// a second, so a responsive bridge is never this
// late letting go.
const bridgeWedgedGraceMs = 30000

// bridgeRecycleWaitMs bounds the wait for a
// terminated bridge to actually die — the bridge's
// one-bridge-per-folder mutex frees only at its
// death, so a respawn into a still-held mutex would
// bounce off and exit, leaving the run bridgeless
// while believing otherwise.
const bridgeRecycleWaitMs = 1000

// bridgeStartDecision is the start census's verdict
// on a bridge process a previous watchdog
// incarnation left behind.
type bridgeStartDecision int

const (
	bridgeStartSpawn bridgeStartDecision = iota // no live bridge: spawn, as always
	bridgeStartAdopt                            // a live bridge, awake: it takes this run's holds
	bridgeStartClear                            // a live bridge, wedged: terminate it, then spawn
)

// decideBridgeStart is the start census's whole
// law, kept pure for the bench: given the bridge's
// status file (nil when unreadable), the live
// bridge processes, the contract as it stands, and
// now, it answers spawn / adopt / clear, the pid
// the verdict names, and the reason in plain words
// (the caller logs it — the decision is field
// evidence either way). "Ours and awake" is proven
// from exactly two facts: the status file's pid IS
// one of the live bridge processes, and its state
// is one a responsive bridge can be in:
//
//   - idle / failed: awake, between holds (failed
//     is the bridge's word for a hold it could not
//     start; it idles on and retries the runtime at
//     the next hold) — adopt.
//   - holding / starting for the seq the contract
//     still requests, within that hold's cap (the
//     contract's written cap, else the 45 s
//     default) + the grace: mid-hold on a wanted
//     hold — adopt; its ends are the standing
//     roads and the recycle follows them.
//   - holding / starting for a seq the contract no
//     longer requests, or past the cap + grace: the
//     bridge holds something nobody wants, or has
//     outlived its own release rules — it is parked
//     inside the hold (session 538's shape) — clear.
//   - exited, or a state with no meaning here: a
//     live process whose word is its own obituary
//     is on its way out or is not the file's owner
//     — clear.
//   - no readable status, or a status naming a pid
//     that is not live: the file describes nothing
//     the live process can be judged by — clear.
func decideBridgeStart(st *bridgeStatus, live []int, c *Contract, nowMs int64) (bridgeStartDecision, int, string) {
	if len(live) == 0 {
		return bridgeStartSpawn, 0, "no bridge process is running"
	}
	if st == nil {
		return bridgeStartClear, live[0], "a bridge process is running but its status file cannot be read"
	}
	livePID := false
	for _, p := range live {
		if p == st.PID {
			livePID = true
			break
		}
	}
	if !livePID {
		return bridgeStartClear, live[0], "its status names a pid that is not the live bridge process"
	}
	switch st.State {
	case "idle", "failed":
		return bridgeStartAdopt, st.PID, "it is awake between holds"
	case "holding", "starting":
		if c != nil && c.BridgeHold && c.BridgeHoldSeq == st.HoldSeq {
			capMs := c.BridgeMaxHoldMs
			if capMs <= 0 {
				capMs = bridgeDefaultMaxHoldMs
			}
			if nowMs-st.UpdatedUnixMs > capMs+bridgeWedgedGraceMs {
				return bridgeStartClear, st.PID, "it is parked inside a hold that has outlived its own cap"
			}
			return bridgeStartAdopt, st.PID, "it is mid-hold on the hold the contract still requests"
		}
		return bridgeStartClear, st.PID, "it shows a hold standing that the contract no longer requests"
	default:
		return bridgeStartClear, st.PID, "its status state is not one a responsive bridge can be in"
	}
}

// waitBridgeGone polls the named processes until
// every one is dead or the bound runs out. The
// bound is short and the poll fine: a terminated
// bridge dies promptly, and the caller treats a
// survivor as a plain failure, never a hang.
func waitBridgeGone(pids []int, boundMs int64) bool {
	deadline := time.Now().UnixMilli() + boundMs
	for {
		gone := true
		for _, p := range pids {
			if processAlive(p) {
				gone = false
				break
			}
		}
		if gone {
			return true
		}
		if time.Now().UnixMilli() >= deadline {
			return false
		}
		time.Sleep(25 * time.Millisecond)
	}
}

// prepareAtStart is the run start's bridge census
// (FIX179), replacing the bare spawn the earlier
// rounds made: a bridge a previous incarnation
// left behind is judged by decideBridgeStart
// before any spawn — adopted when its status
// proves it awake (the pid is recorded, so this
// run's holds, holding reads and recycles answer
// for it), cleared when wedged (terminated, the
// bounded wait for its death, then the spawn).
// With no bridge running it is the old spawn,
// unchanged. bridge=off never reaches here (the
// run-start diag read stands the whole bridge
// duty down, census included).
func (b *bridgeRun) prepareAtStart(warm bool) {
	if b.attempted {
		return
	}
	b.attempted = true
	b.warm = warm
	exe := bridgeExePath()
	if exe == "" || !pinemhiFileExists(exe) {
		logf("watchdog: bridge: pvlds_bridge.exe is not beside the watchdog; running without the bridge (the exit order is unchanged)")
		return
	}
	live := findPIDsByExe(exe)
	if len(live) == 0 {
		b.spawnNow()
		return
	}
	st, ok := readBridgeStatus()
	var stp *bridgeStatus
	if ok {
		stp = &st
	}
	c, _ := readContract()
	decision, pid, why := decideBridgeStart(stp, live, c, time.Now().UnixMilli())
	switch decision {
	case bridgeStartAdopt:
		b.live = true
		b.pid = pid
		logf("watchdog: bridge: the bridge already running (pid %d) is adopted - %s; it takes this run's holds", pid, why)
	case bridgeStartClear:
		logf("watchdog: bridge: the bridge already running (pid %d) is wedged - %s; clearing it before the spawn", pid, why)
		for _, p := range live {
			terminateProcess(p)
		}
		if !waitBridgeGone(live, bridgeRecycleWaitMs) {
			logf("watchdog: bridge: the wedged bridge did not exit; running without a bridge this run (the exit order is unchanged)")
			return
		}
		b.spawnNow()
	default:
		b.spawnNow()
	}
}

// bridgeRecycle is the recycle latch (FIX179): a
// hold-end road asks, the per-tick service performs
// — once, when the gate is clear. The first ask's
// reason is the one the log names.
type bridgeRecycle struct {
	pending bool
	why     string
}

// ask records a hold end's request for a recycle.
// Repeated asks while one stands are the same
// fact; the first reason stands.
func (r *bridgeRecycle) ask(why string) {
	if !r.pending {
		r.pending = true
		r.why = why
	}
}

// bridgeRecycleClear is the service's gate, kept
// pure for the bench: a recycle may fire only when
// NO hold is wanted anywhere — the contract
// requests none, the exit stage neither waits on
// nor stands behind one, no suspicion hold stands,
// no load stand stands. The gate is the brief's
// "never during a hold" made mechanical: every
// input is a place a hold can be wanted, and any
// one of them standing defers the recycle to a
// later tick (the ask stays latched).
func bridgeRecycleClear(contractHold bool, stageWaiting bool, stageStanding bool, suspectStanding bool, standStanding bool) bool {
	return !contractHold && !stageWaiting && !stageStanding && !suspectStanding && !standStanding
}

// service performs a latched recycle when the gate
// is clear, and leaves the latch standing when it
// is not. Called once per tick from the main loop,
// ahead of the session duties — a recycle therefore
// lands while the table plays or the room stands,
// and a hold requested later in the same tick is
// served by the fresh bridge.
func (r *bridgeRecycle) service(b *bridgeRun, clear bool) {
	if !r.pending || !clear {
		return
	}
	why := r.why
	r.pending = false
	r.why = ""
	b.recycleNow(why)
}

// recycleNow is the recycle itself: terminate the
// bridge this run answers for, wait the bounded
// beat for its death (the one-per-folder mutex
// frees only then), and spawn a fresh bridge in
// the run's mode. A bridge that will not die is
// logged plainly and the run proceeds without one
// — a missing bridge degrades to the pre-bridge
// behaviour, never a blocked close. Called by the
// service, and directly by the one road that must
// recycle BEFORE its next act (the load stand's
// supersession, in main.go).
func (b *bridgeRun) recycleNow(why string) {
	if !b.live || b.pid <= 0 {
		return
	}
	old := b.pid
	logf("watchdog: bridge: recycling the bridge (pid %d): %s - a fresh bridge takes the next hold", old, why)
	terminateProcess(old)
	b.live = false
	b.pid = 0
	if !waitBridgeGone([]int{old}, bridgeRecycleWaitMs) {
		logf("watchdog: bridge: the old bridge (pid %d) did not exit; running without a bridge until the next start (holds degrade to the pre-bridge order, never a blocked close)", old)
		return
	}
	b.spawnNow()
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
// hold whose wait ended in a PROCEED (the close went
// ahead under its cover, or the session died under
// it) still stands in the contract until the bridge's
// own rules end it — the watchdog cancels a standing
// hold only on the evaporation road, where the exit
// itself proved false, and (FIX179) on the wait's
// timeout, where the bridge never reported holding
// at all: that road now closes the hold out on this
// side too and asks the recycle, so the next episode
// is served by a bridge that has never been parked.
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
// FIX180: cardPath is the caller's cardPathForHold
// answer for this tick's contract — the request
// carries the leaving table's art like every hold.
func (s *bridgeSuspect) observe(sessionID int, suspicion bool, cardPath string) bridgeSuspectEvent {
	if s.sessionID != sessionID {
		*s = bridgeSuspect{sessionID: sessionID}
	}
	if suspicion && !s.standing {
		s.seq = requestBridgeHold(cardPath)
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

// bridgeStatusEndsHold is the observer's whole
// reading law, kept pure for the bench: the status
// reports hold seq OVER when it carries that seq
// in one of the bridge's post-hold states — "idle"
// (written as every hold's last act, whatever the
// end: the room stamp, the cap, a cancel the bridge
// saw, a lost runtime), "failed" (a wanted hold
// that could not even start — the bridge marked
// the seq done and idles on), or "exited" (the
// bridge itself is gone; its holds are over with
// it). "starting" and "holding" are a hold in
// force, and a status for any other seq is another
// hold's story entirely.
func bridgeStatusEndsHold(st bridgeStatus, seq int64) bool {
	if seq == 0 || st.HoldSeq != seq {
		return false
	}
	switch st.State {
	case "idle", "failed", "exited":
		return true
	}
	return false
}

// bridgeHoldEnd is one hold the bridge ended on
// its own, as the observer closed it out: its seq,
// which tracker owned it, and the bridge's own
// word for the end (the status's why — "released:
// room focused", "released: safety cap", ...).
type bridgeHoldEnd struct {
	seq  int64
	kind string
	why  string
}

// observeBridgeEnds is the FIX179 hold-end
// observer: once per tick it reads the bridge's
// status against the three hold trackers, and a
// hold the BRIDGE ended on its own — the room
// stamp's release, the safety cap, a lost runtime
// — is closed out on this side too: the tracker
// forgets it and the contract's hold is cleared
// seq-precisely. The clear is load-bearing, not
// tidiness: a fresh bridge honours a hold the
// contract still requests, so a finished seq left
// standing would be resurrected by the recycle's
// respawn (the room-stamp end is the one road the
// bridge's own wanted-check also refuses — its
// stamp comparison — and the observer clears it
// anyway, uniformly). Ends the watchdog wrote
// itself never reach here (their roads clear the
// trackers as they go); what remains for the
// observer is exactly the bridge's own endings.
// A seq the exit stage is currently WAITING on is
// skipped: the stage's poll and its 1.5 s deadline
// own that window, and its roads (proceed, timeout,
// evaporation) close the hold out themselves.
// Returns what ended, in tracker order, for the
// caller's log lines and recycle asks.
func observeBridgeEnds(load *bridgeLoadHold, stage *bridgeStage, suspect *bridgeSuspect) []bridgeHoldEnd {
	st, ok := readBridgeStatus()
	if !ok {
		return nil
	}
	var ends []bridgeHoldEnd
	if load.standing() && bridgeStatusEndsHold(st, load.seq) {
		seq, _ := endLoadHold(load)
		ends = append(ends, bridgeHoldEnd{seq: seq, kind: "load stand", why: st.Why})
	}
	if stage.standing && !stage.waiting && bridgeStatusEndsHold(st, stage.seq) {
		seq := stage.seq
		cancelHoldSeq(seq)
		stage.standing = false
		ends = append(ends, bridgeHoldEnd{seq: seq, kind: "exit hold", why: st.Why})
	}
	if suspect.standing && bridgeStatusEndsHold(st, suspect.seq) {
		seq := suspect.seq
		cancelHoldSeq(seq)
		suspect.standing = false
		suspect.seq = 0
		ends = append(ends, bridgeHoldEnd{seq: seq, kind: "suspicion hold", why: st.Why})
	}
	return ends
}
