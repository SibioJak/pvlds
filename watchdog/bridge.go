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
// FIX181 (the field's verdict on 1.1.65, sessions
// 542-546): the exits all covered and the first load
// did — then loads 2-6 showed the desktop. The chain:
// the launcher died during every load, so every exit
// completed on the relaunch road; the exit hold was
// a suspicion hold, and NO road closed it out on
// this side — the observer waits for a bridge-written
// end, and the bridge, parked at the return when the
// relaunched room took focus, never wrote one (no
// release line for holds 21/23/25/27). So no post-exit
// recycle ever fired; the post-STAND recycle (this
// side's own bookkeeping) did, and its fresh bridge
// served the next exit — while the next load stand
// was addressed to the parked bridge and never
// appeared in its log at all. Two changes:
//   - EXIT-EPISODE COMPLETION (endExitHold, wired in
//     main.go): when this process completes an exit
//     episode — the return signalled, or the relaunch
//     road taken — it cancels the exit hold itself,
//     seq-precisely, against whichever tracker owns
//     it, and asks the recycle. The bridge-side
//     release roads (the room stamp, the cap) stay
//     as the bridge's own safety, and the observer
//     stays for the ends it can see.
//   - THE START CENSUS hardens: a standing bridge
//     whose status shows ANY hold in progress is
//     wedged by definition — a new incarnation has
//     no tracker for that hold and can never
//     release-manage it. FIX179's mid-hold adoption
//     (a wanted hold within cap + grace reads
//     "awake") is removed: sessions 542-546's parked
//     bridge passed exactly that test. Adoption
//     remains only for idle / failed — the states
//     that prove the bridge's loop turned after its
//     last hold.
//
// FIX182 (the field's verdict on 1.1.66): loads now
// stay in VR for multiple tries — the FIX181 census
// works — but the exit shows the art for a few
// seconds, then DESKTOP, then the room. FIX181's
// cancel-at-completion dropped the card the moment
// the exit episode completed; the relaunched room
// needs a few more seconds to present, and the gap
// showed the desktop. The cancel point moves to
// where the evidence is — the room stamp:
//   - NO road cancels an exit hold at an episode's
//     completion any more. The hold stays wanted
//     and tracked across the return, and the stamp
//     watch (observeExitHoldFinish) finishes it
//     when this process OBSERVES the contract's
//     room_focused_unix_ms advance past the hold's
//     request time — the same stamp the bridge
//     releases on — then asks the recycle. The
//     bridge's own release (the stamp, its cap)
//     and the observer's close-out race it
//     seq-precisely; either winner is correct.
//   - THE BOUND: a stamp that never comes cannot
//     pin the card forever. Past the hold's cap
//     (the written bridge_max_hold_ms, else the
//     bridge's 45 s default) plus a plain grace,
//     the watch cancels anyway and asks the
//     recycle. The bound shadows the bridge's own
//     cap, never undercuts it.
//   - THE INHERITED HOLD: the start census gains
//     the one case FIX181's hardness would have
//     killed mid-return. A standing bridge holding
//     a hold the contract still requests, whose
//     stamp has NOT passed and whose bound has NOT
//     expired, is not wedged — it is mid-return,
//     holding the card for a room that has not
//     come back yet, and its watchdog died first
//     (the twin-instance handover). The new
//     incarnation ADOPTS it as an inherited hold:
//     it tracks the hold's seq and finishes it by
//     the same stamp watch, then recycles. A
//     holding bridge whose stamp HAS passed or
//     whose bound HAS expired is wedged exactly as
//     FIX181 ruled — clear + spawn. Idle / failed
//     adoption is unchanged.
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

// bridgeDefaultMaxHoldMs is the bridge's own
// safety cap when a hold request writes no cap
// (bridge_max_hold_ms 0 — every exit hold): the
// bridge lets go 45 s after the hold starts,
// whatever the contract says. This side never
// sets the bridge's cap; it only needs the number
// to judge a hold's age (the FIX182 bound and the
// start census's inherited-hold test).
const bridgeDefaultMaxHoldMs = 45000

// bridgeExitHoldGraceMs is the watchdog-side grace
// past an exit hold's cap in the FIX182 bound (and
// in the start census's inherited-hold test, which
// applies the same bound to a previous run's
// hold): the bridge releases AT its cap and writes
// its end to the status file, and the observer
// reads that file every tick — a live bridge's end
// is visible within a tick or two of the cap, so
// 15 s (~35 ticks) is far beyond any write/read
// lag, while a wedged hold still ends about a
// minute after its request instead of pinning the
// card and the process. The bound shadows the
// bridge's cap; it never undercuts it.
const bridgeExitHoldGraceMs = 15000

// bridgeEffectiveCapMs is the cap a hold actually
// runs under: the value its request wrote, or the
// bridge's default when it wrote 0.
func bridgeEffectiveCapMs(written int64) int64 {
	if written > 0 {
		return written
	}
	return bridgeDefaultMaxHoldMs
}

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
	bridgeStartSpawn   bridgeStartDecision = iota // no live bridge: spawn, as always
	bridgeStartAdopt                              // a live bridge, awake: it takes this run's holds
	bridgeStartClear                              // a live bridge, wedged: terminate it, then spawn
	bridgeStartInherit                            // a live bridge mid-hold for a room still coming back: adopt it AND its hold
)

// decideBridgeStart is the start census's whole
// law, kept pure for the bench: given the bridge's
// status file (nil when unreadable), the live
// bridge processes, the contract (nil when it
// cannot be read), and now, it answers spawn /
// adopt / clear / inherit, the pid the verdict
// names, and the reason in plain words (the caller
// logs it — the decision is field evidence either
// way). "Ours and awake" is proven from exactly
// two facts: the status file's pid IS one of the
// live bridge processes, and its state proves its
// loop turned after its last hold:
//
//   - idle / failed: awake, between holds (failed
//     is the bridge's word for a hold it could not
//     start; it idles on and retries the runtime at
//     the next hold) — adopt.
//   - holding / starting: a hold IN PROGRESS. Its
//     verdict turns on the hold's own facts, read
//     off the contract (FIX182):
//     · the contract still requests THIS hold (its
//     seq is the standing seq), the room stamp has
//     NOT passed the hold's request time, and the
//     hold's bound (cap + grace, the stamp watch's
//     own) has NOT expired: the bridge is
//     mid-return — the card is up for a room that
//     has not come back yet, and its watchdog died
//     in the twin-instance handover. INHERIT: the
//     process is adopted and the hold with it; the
//     new run tracks the seq and finishes it at
//     the room stamp (bridgeInheritedHold).
//     · the stamp HAS passed: the room came back
//     and the bridge never let go — parked, exactly
//     the sessions 542-546 shape — clear.
//     · the bound HAS expired: the room never came
//     back and the bridge outlived its own cap
//     without writing an end — clear.
//     · the contract no longer requests this hold
//     (its seq moved on, or no hold stands): the
//     hold's episode is over on every road that
//     owns it, and a bridge still showing it is
//     holding a corpse — clear. (FIX179 adopted
//     the wanted-and-within-cap shape blindly and
//     FIX181 cleared every hold in progress; the
//     stamp is what tells a mid-return bridge from
//     a parked one, so the stamp is what the law
//     reads.)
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
		if c == nil || !c.BridgeHold || c.BridgeHoldSeq != st.HoldSeq || st.HoldSeq == 0 {
			return bridgeStartClear, st.PID, "it shows a hold in progress the contract no longer requests - the episode is over and the hold is a corpse"
		}
		if c.RoomFocusedUnixMs > c.BridgeHoldUnixMs {
			return bridgeStartClear, st.PID, "it shows a hold whose room stamp has already passed - the room came back and it never let go"
		}
		if nowMs > c.BridgeHoldUnixMs+bridgeEffectiveCapMs(c.BridgeMaxHoldMs)+bridgeExitHoldGraceMs {
			return bridgeStartClear, st.PID, "it shows a hold past its cap and the watchdog's grace - the room never came back and it never let go"
		}
		return bridgeStartInherit, st.PID, "it holds an exit hold the room has not answered yet - this run inherits the hold and finishes it at the room stamp"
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

// bridgeInheritedHold is the minimal tracking an
// inherited exit hold needs (FIX182): a hold a
// previous incarnation requested, still standing
// in the contract and on the adopted bridge, whose
// episode this run did not live. The dead run's
// trackers (the stage, the suspicion stage) are
// gone with it; what the stamp watch needs is
// only the hold's seq — its request time and cap
// ride the contract, re-read every tick, exactly
// as for a hold this run requested itself. seq 0
// is no inherited hold.
type bridgeInheritedHold struct {
	seq int64
}

// standing reports whether an inherited hold is
// being tracked.
func (h *bridgeInheritedHold) standing() bool {
	return h.seq != 0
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
// duty down, census included). FIX182: an inherit
// verdict adopts the process AND its standing
// hold; the hold is returned for the caller's
// stamp watch to finish (the zero value when no
// hold was inherited).
func (b *bridgeRun) prepareAtStart(warm bool) bridgeInheritedHold {
	var inherited bridgeInheritedHold
	if b.attempted {
		return inherited
	}
	b.attempted = true
	b.warm = warm
	exe := bridgeExePath()
	if exe == "" || !pinemhiFileExists(exe) {
		logf("watchdog: bridge: pvlds_bridge.exe is not beside the watchdog; running without the bridge (the exit order is unchanged)")
		return inherited
	}
	live := findPIDsByExe(exe)
	if len(live) == 0 {
		b.spawnNow()
		return inherited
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
	case bridgeStartInherit:
		b.live = true
		b.pid = pid
		inherited = bridgeInheritedHold{seq: stp.HoldSeq}
		logf("watchdog: bridge: the bridge already running (pid %d) is adopted with its hold - %s (hold seq %d, requested %d ms ago); the stamp watch finishes it", pid, why, stp.HoldSeq, time.Now().UnixMilli()-c.BridgeHoldUnixMs)
	case bridgeStartClear:
		logf("watchdog: bridge: the bridge already running (pid %d) is wedged - %s; clearing it before the spawn", pid, why)
		for _, p := range live {
			terminateProcess(p)
		}
		if !waitBridgeGone(live, bridgeRecycleWaitMs) {
			logf("watchdog: bridge: the wedged bridge did not exit; running without a bridge this run (the exit order is unchanged)")
			return inherited
		}
		b.spawnNow()
	default:
		b.spawnNow()
	}
	return inherited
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
// law, kept pure for the bench: the fire tick runs
// its bridge bookkeeping (the hold adoption and the
// stage's begin) only when a bridge was spawned this
// run AND the session's latched diag does not say
// bridge=off. Either leg false and the exit order is
// exactly 1.1.58's — no request, no stage. (FIX191:
// the bookkeeping the gate arms now runs AFTER the
// send; the gate's pre-send interception survives
// only under PVLDS_FIX191_NC=bookworkfirst.)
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
// bridge's first frame. (FIX191: that waiting shape is
// now only the NC seam's — the shipping order sends
// CLOSE_APP first and begins the stage standing-only
// via beginStanding, so the wait never stands between
// the judgement and the send, and the ladder's clock
// runs from the real send.) standing outlives waiting: a
// hold whose wait ended in a PROCEED (the close went
// ahead under its cover, or the session died under
// it) still stands in the contract until an end
// closes it out — the evaporation road, where the
// exit itself proved false; (FIX179) the wait's
// timeout, where the bridge never reported holding
// at all; (FIX182) the stamp watch, when the room
// stamp passes the hold's request or the bound
// expires — never the episode's mere completion
// (FIX181 cancelled there and the field saw the
// desktop in the seconds before the room
// presented). The bridge's own rules (the room
// stamp, the cap) remain its safety throughout,
// and the observer closes the ends it can see.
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

// beginStanding opens the stage in its FIX191 shape:
// the hold stands for the episode, but no wait stands
// in front of anything — the CLOSE_APP send has already
// gone out on this tick (the fire branch's bookkeeping
// runs after it), the closer keeps ticking every tick,
// and the hold's ends are the standing machinery's (the
// stamp watch, the bridge's own ends, the observer),
// exactly as after a proceeded wait. poll is never
// called on a standing-only stage (the caller's waiting
// branch keys on waiting), so no deadline is set.
func (s *bridgeStage) beginStanding(sessionID int, seq int64) {
	*s = bridgeStage{
		sessionID: sessionID,
		seq:       seq,
		waiting:   false,
		standing:  true,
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
//     death completes the exit EPISODE, but the
//     hold is not ended there (FIX182 — FIX181's
//     cancel-at-completion dropped the card before
//     the returning room presented). The hold
//     stands across the return and ends at the
//     stamp watch (the room stamp passing its
//     request, or the bound), at the bridge's own
//     release (the stamp, the cap — the observer
//     closes those ends out), or, if this process
//     dies first, as the next run's inherited hold.
//     A hold whose session is replaced is left
//     behind for the next session's observe to
//     reset, with those same ends ahead of it.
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

// exitHoldFinishDue is the stamp watch's whole law
// for one standing EXIT hold, kept pure for the
// bench: given the hold's seq, this tick's contract
// and now, it answers whether the watchdog finishes
// the hold now, and why. The hold's facts ride the
// contract — its request time is BridgeHoldUnixMs
// (the very value the bridge compares the room
// stamp against) and its cap is BridgeMaxHoldMs
// under bridgeEffectiveCapMs — so a hold this run
// inherited is judged from exactly the same facts
// as one it requested itself. The two due roads:
//
//   - THE STAMP: the contract's room stamp is newer
//     than the hold's request — the room is
//     actually back (the same comparison the
//     bridge's own release rule makes).
//   - THE BOUND: the stamp has not passed within
//     the hold's cap plus the grace — a room that
//     never comes back cannot pin the card or the
//     bridge forever.
//
// A seq the contract's standing hold has moved
// past is not this watch's to finish: a later
// request superseded it, its own roads own its
// story, and clearing here would kill the NEW
// hold.
func exitHoldFinishDue(seq int64, c *Contract, nowMs int64) (bool, string) {
	if seq == 0 || c == nil || !c.BridgeHold || c.BridgeHoldSeq != seq {
		return false, ""
	}
	if c.RoomFocusedUnixMs > c.BridgeHoldUnixMs {
		return true, "the room stamp passed - the room is back"
	}
	if nowMs > c.BridgeHoldUnixMs+bridgeEffectiveCapMs(c.BridgeMaxHoldMs)+bridgeExitHoldGraceMs {
		return true, "the bound - the room stamp never passed within the hold's cap and grace"
	}
	return false, ""
}

// observeExitHoldFinish is the FIX182 stamp watch:
// once per tick it judges every standing EXIT hold
// this run tracks — the front stage's, the
// suspicion stage's, and an inherited hold adopted
// at the start census — against the room stamp and
// the bound (exitHoldFinishDue), and finishes the
// ones that are due: the tracker forgets the hold
// and the contract's clear is seq-precise. This is
// the ONLY watchdog-side end an exit hold gets
// after its episode completes (FIX181's
// cancel-at-completion is removed — it dropped the
// card seconds before the relaunched room
// presented, and the field saw the desktop in the
// gap); the bridge's own release roads (the stamp,
// its cap) and the observer's close-out of
// bridge-written ends race it, and either winner
// is correct. A seq the stage is currently WAITING
// on is skipped, like the observer: the stage's
// poll and its 1.5 s deadline own that window.
// An inherited hold whose seq the contract no
// longer requests was superseded by a hold this
// run asked for — the watch simply ends (there is
// nothing of the old hold left to cancel; the
// bridge's own seq law already ended it), and the
// caller hears of it so the tracker does not stand
// forever. Returns what finished, in tracker
// order, for the caller's log lines and recycle
// asks.
func observeExitHoldFinish(c *Contract, stage *bridgeStage, suspect *bridgeSuspect, inherited *bridgeInheritedHold, nowMs int64) []bridgeHoldEnd {
	var ends []bridgeHoldEnd
	if stage.standing && !stage.waiting {
		if due, why := exitHoldFinishDue(stage.seq, c, nowMs); due {
			seq := stage.seq
			cancelHoldSeq(seq)
			stage.standing = false
			ends = append(ends, bridgeHoldEnd{seq: seq, kind: "exit hold", why: why})
		}
	}
	if suspect.standing {
		if due, why := exitHoldFinishDue(suspect.seq, c, nowMs); due {
			seq := suspect.seq
			cancelHoldSeq(seq)
			suspect.standing = false
			suspect.seq = 0
			ends = append(ends, bridgeHoldEnd{seq: seq, kind: "suspicion hold", why: why})
		}
	}
	if inherited.standing() {
		seq := inherited.seq
		if c == nil || !c.BridgeHold || c.BridgeHoldSeq != seq {
			inherited.seq = 0
			ends = append(ends, bridgeHoldEnd{seq: seq, kind: "inherited hold", why: "the contract no longer requests it - a newer hold superseded it; the watch ends"})
		} else if due, why := exitHoldFinishDue(seq, c, nowMs); due {
			cancelHoldSeq(seq)
			inherited.seq = 0
			ends = append(ends, bridgeHoldEnd{seq: seq, kind: "inherited hold", why: why})
		}
	}
	return ends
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
