package main

import "os"

// Session-close duty: the exit detector (platform-free decision
// logic, unit-tested on Linux) plus the orderly close ladder it
// fires. The window/foreground snapshot and the message-sending
// are platform leaves (closer_windows.go / closer_other.go,
// herd_windows.go / window_linux.go).
//
// Why this exists: VPX has no exit-after-table flag. The "-exit"
// once shipped in the launcher's default template came from
// frontend folklore; in vpinball's own parser the token is
// OPTION_FRONTEND_EXIT, commented "(ab)used by frontend, not
// handled by us" (src/core/AppCommands.cpp in vpinball/vpinball).
// The ecosystem's real pattern (PinballY) is that THE FRONTEND
// CLOSES VPX after a table exit. So when a live session's table
// exit lands the player in the VPX editor, the watchdog asks VPX
// to close, orderly, and the ordinary process-death machinery
// brings the launcher back.
//
// THE TRIGGER IS THE FOREGROUND (field forensics, Chris's rig,
// sessions 25/26, 2026-10-23). The previous trigger - player
// window gone AND editor window present - can never fire on his
// rig: the sighting stamps reliably now, but off a hidden
// "CVFrame" 1401x809 window that PERSISTS in the editor state
// after a table exits. CVFrame is VPX's editor canvas, not the
// player, so player-presence never drops and the composite never
// completes. What IS clean in his window data is the foreground:
// during load and play it cycles Virtual Desktop's window, the
// loading dialog, the SDL window, PinMAME - the editor window
// holds it only at the spawn instant and again exactly when a
// table exit lands. So the detector reads exactly that:
//
//   ARMING (both, observed in a live session): (a) the sighting
//   has stamped for this session (sighting.go; the table
//   demonstrably loaded - the editor frame is up from VPX's
//   start, so an unstamped session is a load, not an exit), and
//   (b) an EXCURSION: the PLAYER WINDOW has held the foreground
//   (play demonstrably took the foreground story away from the
//   editor; without one, an editor foreground is just the spawn
//   state continuing, and a silent exit inside it is
//   undetectable BY DESIGN - the detector stays unarmed rather
//   than guess).
//
//   FIX153 (session 329, 2026-11-21): the excursion witness used
//   to be any live tick whose foreground was not the editor.
//   On the cold-spawn road the session is promoted to live ~1s
//   after spawn, so most of a load runs under that loose law:
//   the "Preparing Table" dialog (not the editor) latched the
//   excursion, the detector armed mid-load, and the editor's
//   ordinary mid-load foreground hold completed the sustain
//   and killed the table 2s after its runtime stamped - the
//   player window appeared in the same second as the firing.
//   The loading-phase latch (FIX150) already required the one
//   witness a load cannot counterfeit - the player window
//   itself in the foreground - and the live latch now requires
//   the same witness, so both phases share one law. The
//   sighting + runtime pair is deliberately NOT a latch: in
//   329 both had stamped mid-load, before the player window
//   existed in the foreground story, so they cannot tell a
//   load from play on this rig.
//
//   THE NEVER-PLAYED BOUND (FIX153): a live session that has
//   neither latched the excursion nor stamped its runtime has
//   no evidence a table ever existed - the table failed into
//   its editor (an editor landing). The standing
//   never-materialised law (main.go's pendingTimeoutSec) covers
//   a game that never APPEARED; an editor landing's process is
//   alive, which is the one shape it cannot reach. So at
//   neverPlayedBoundMs of live time the detector fires the
//   same close ladder under its own action (closeNeverPlayed),
//   and the ordinary death path brings the launcher back. A
//   session whose runtime stamped is never the bound's subject
//   (a table demonstrably exists), and neither is one that
//   latched play (its exits are the armed detector's business,
//   or undetectable by the design above).
//
//   THE PUSH GUARD (the one-shot focus handoff, main.go): at
//   the hand-off the watchdog deliberately pushes the
//   foreground to the game process once - and if the push
//   lands on the game's SDL window, the foreground being away
//   from the editor on the push's own tick is OUR doing, not
//   play's. An excursion therefore counts only when observed
//   at a tick strictly AFTER the recorded push tick: play
//   holding the foreground on its own, one tick later, is the
//   genuine article. A session with no push counts excursions
//   from the live transition, exactly as before the handoff
//   existed (notePush is simply never called for it).
//
//   FIRE (FIX190): the suspicion only has to PERSIST one
//   guard tick. The editor holding the foreground across one
//   tick boundary (editorForegroundConfirmMs of elapsed time,
//   ~400ms at the watchdog's cadence) fires the close; so
//   does the player window's absence (playerGone) persisting
//   the same span, wherever the foreground then lies. Any
//   tick that breaks a reading resets its clock - elapsed
//   time is compared, never tick counts, so cadence jitter
//   cannot stretch or shrink the confirm.
//
//   WHY ONE TICK (the race the 1200ms sustain lost, field
//   conviction 2026-12-12): Virtual Desktop Streamer
//   terminates VPX ~2s after a table hands back to the
//   editor (SilentProcessExit record, termination code
//   4294967295 - the same actor that killed LaunchPin.exe
//   on 2026-12-03). VPinMAME writes the table's nvram only
//   during VPX's graceful shutdown, so a fire that waits
//   out the old editorForegroundSustainMs lands inside the
//   kill window and the score dies with the process (every
//   Pin-Bot session from 2026-12-07 to the conviction).
//   The graceful shutdown completes sub-second once
//   triggered (session 581: CLOSE_APP and death the same
//   second, the write landed), so one tick of persistence
//   is all the confirmation the fire needs, and it leaves
//   most of the kill window unused. The sustain's old
//   rationale - blip protection - is now served by the
//   one-tick persistence itself (a one-tick editor blip, a
//   dialog shuffle, a herding flicker still cannot fire:
//   session 578's dialog tick broke the episode exactly as
//   before) plus the playerGone corroboration. The NC seam
//   PVLDS_FIX190_NC=lateclose restores the pre-FIX190
//   judgement exactly (the sustain fire, no player-gone
//   road).
//
//   SEND FIRST (FIX191, session 587, 2026-12-12): FIX190 moved
//   the DECISION to the confirm tick, but in 587 the command
//   was still never sent: the bridge front stage intercepted
//   the fire (hold adoption, closer rewound, send suppressed),
//   and the resumed tick a tick later no longer stood on the
//   editor foreground - VPX was already dying - so the ladder
//   never re-fired, and a 9,499,280 game died with the process.
//   The judgement is not the send. So at the fire tick the
//   CLOSE_APP send is now the tick's FIRST act (runExitFire's
//   order, wired in main.go): the send goes out via the cached
//   editor handle (below), the send line logs, and only then
//   does the tick's bookkeeping run - the hold adoption, begun
//   standing-only so it never freezes the ladder - with the
//   snapshot's census dumps flushed after the fire branch.
//   Chris's ruling on the trade: the score outranks a possible
//   desktop flash; the bridge adoption must not gate the send.
//   The NC seam PVLDS_FIX191_NC=bookworkfirst restores the
//   FIX190 order exactly (interception, rewind, waiting stage,
//   resumed re-fire, enumeration send).
//
//   KEEP FIRING (FIX192, session 588, 2026-12-12): FIX191's
//   send went out first, +516ms after the editor took the
//   foreground - and the log answered "acknowledged: false".
//   VPX died in the same second; the nvram never moved. The
//   two sessions where a write ever landed (569, 581) had
//   answered "acknowledged: true" to the same command, sent
//   ~1.5-2s after the editor appeared. VPX 10.8.0's own
//   source settles what the ack means: the FrontEndControls
//   handler sits on the editor frame and replies 1
//   UNCONDITIONALLY when its thread processes the message -
//   there is no refusal path. So ack:false never meant
//   refused; it meant never processed. The send leaf is the
//   mechanism of the loss: SendMessageTimeout with a 100ms
//   budget (fecTimeoutMs, closer_windows.go) - one shot, and
//   in the seconds right after a table closes the editor
//   thread is busy with the player's teardown, so the
//   message sits undispatched, the timeout expires, and
//   the shot is lost. A single shot into a busy thread is
//   a lost shot. So the fire is no longer a single shot:
//   while stage 1 stands UNACKNOWLEDGED, every guard tick
//   re-sends (closeFECRepeat) through the same send-first
//   road - on any live tick, editor foreground or not,
//   because the stage-1 pause (the ladder waiting out a
//   foreground departure) must not starve the repeat: the
//   external terminator's ~2s window runs regardless of
//   where the foreground flickers. The handler is
//   idempotent (an acked shot closes the app; unprocessed
//   shots simply time out), so the early repeats are
//   harmless, and the first shot after the editor thread
//   frees up lands. The grace clock still runs from the
//   FIRST send: repeats stop at the fecGraceMs boundary
//   and the ladder then advances exactly as before (the
//   WM_CLOSE and give-up stages keep their editor-tick
//   behaviour). The closer learns each send's outcome
//   through noteFECResult - before FIX192 it never did,
//   and stage 1 waited out the grace blind. The NC seam
//   PVLDS_FIX192_NC=singleshot restores the FIX191
//   behaviour exactly: one send at the fire, no repeats,
//   the grace from that send.
//
// THE LADDER (unchanged from the window-trigger era): (1) the
// PinSim::FrontEndControls terminate request (published
// protocol; PinballY's Application.cpp is the reference sender:
// RegisterWindowMessage("PinSim::FrontEndControls"), wParam 2 =
// CLOSE_APP, a reply of 1 acks); (2) after a grace, WM_CLOSE to
// the editor main window - which VP's own editor refuses while
// a player is open (WinEditor::OnClose: "Reject close if player
// was not closed before"), so step 2 cannot kill a live table.
// Never a hard process kill. If neither lands, log and leave
// VPX alone; the detector stands down for the session.

// windowState is one snapshot of the game process's window and
// foreground facts, classified by the platform leaf.
type windowState struct {
	fgIsEditor bool    // the foreground window IS the game pid's editor frame
	editorHWND uintptr // the editor frame (Windows WM_CLOSE target); 0 elsewhere
	// The wider foreground facts (the focus duties read them;
	// the exit detector above reads only fgIsEditor). fgPID is
	// the foreground window's owner (0 = no foreground window)
	// and fgClass its Win32 class ("" likewise). fgIsGame says
	// the owner is the game process - at PROCESS level; session
	// 35 taught the difference between that and the right
	// WINDOW holding it. FIX116 made that window a first-class
	// resolved target (target.go): playerHWND/playerClass name
	// THE window that owns input for this build (SDL_app on
	// GL, VPPlayer on BGFX, a persisted candidate elsewhere),
	// and fgIsPlayer is HWND equality with it - the identity
	// every focus duty now keys on. fgIsSDL remains as the
	// class-level fact (the foreground is an SDL window of the
	// game pid) for the log lines that speak in classes.
	fgClass  string
	fgPID    int
	fgHWND   uintptr // the foreground window itself (0 = no foreground window); fgwatch.go's change identity
	fgIsGame bool
	fgIsSDL  bool
	sdlHWND  uintptr // an SDL window of the game pid (the pre-FIX116 activation target); 0 elsewhere

	// FIX116 snapshot facts. playerHWND is the resolved player
	// target (target.go) for this snapshot: 0 = no target in
	// the game pid's current window set. playerClass is its
	// class and playerWhy the resolver rank that chose it (the
	// target-bookkeeping log line's wording). fgIsPlayer is
	// HWND equality: fgHWND == playerHWND, both nonzero.
	playerHWND  uintptr
	playerClass string
	playerWhy   string
	fgIsPlayer  bool
	// The foreground holder's fuller identity (fgwatch.go's
	// lines and the focus guard's bystander matching read
	// them): the window's title and its owning process's image
	// basename. "" where a leaf cannot know them.
	fgTitle    string
	fgProcName string
	// Input provenance for the focus duties' deliberate-use
	// tests: inputAgeMs is the age of the last DESKTOP
	// keyboard/mouse input (GetLastInputInfo on Windows -
	// gamepad input does not advance it), -1 = the leaf
	// cannot know. altWinEdge says an Alt/Win/mouse-button
	// key was down at this tick or the previous one (a
	// deliberate foreground move's fingerprints).
	inputAgeMs int64
	altWinEdge bool
	// FIX117 focus snapshot: the PLAYER WINDOW'S THREAD focus,
	// read by the leaf through GetGUIThreadInfo (the state
	// VPX's SDL layer actually gates joystick input on -
	// INVESTIGATION in ~/workspace/pvlds-actuation). focusRead
	// says what the leaf knows: focusReadUnknown (no player
	// target to read, or a leaf with no reader), focusReadOK
	// (playerFocusHWND/playerFocusClass are the thread's focus
	// window - possibly the ZERO window: "the thread has no
	// focus window" is a real reading, droscoe's state), or
	// focusReadFailed (the read was attempted and failed).
	// focusIsPlayer is HWND equality with the resolved player
	// target. machineryHWND is a game-family window of the
	// game pid that is neither the player target nor the
	// editor - the activation-cycle nudge's excursion target
	// (focus.go's rung 3); 0 when the game pid has none.
	focusRead        int
	playerFocusHWND  uintptr
	playerFocusClass string
	focusIsPlayer    bool
	machineryHWND    uintptr
	// FIX118 active-window snapshot: the player window's
	// THREAD ACTIVE window (GetGUIThreadInfo's hwndActive -
	// the same call that produces the focus reading above,
	// and focusRead is the shared read state for both). SDL's
	// activation bookkeeping keys on the active window, the
	// one thread state FIX117 never read; this round it is
	// logged alongside the focus reading and NOTHING gates
	// on it - instrumentation only. activeIsPlayer is HWND
	// equality with the resolved player target.
	playerActiveHWND  uintptr
	playerActiveClass string
	activeIsPlayer    bool
}

// The focusRead values (windowState.focusRead).
const (
	focusReadUnknown = iota
	focusReadOK
	focusReadFailed
)

// closeAction is what one detector tick decided.
type closeAction int

const (
	closeNone        closeAction = iota
	closeFEC                     // send the FrontEndControls CLOSE_APP request now
	closeWMClose                 // send WM_CLOSE to the editor window now
	closeGiveUp                  // nothing landed; log it and leave VPX alone
	closeNeverPlayed             // FIX153: the never-played bound fired; send the FEC request now (the ladder then advances exactly as for closeFEC)
	closeFECRepeat               // FIX192: stage 1 stands unacknowledged; re-send the FEC request now (the repeat road - see the header's KEEP FIRING paragraph)
)

const (
	// FIX190: how long a suspicion reading must PERSIST before
	// the close fires: one guard tick of elapsed time (~400ms
	// at the watchdog's cadence). The editor-foreground road
	// and the player-gone road both judge on this span, each
	// on its own clock. See the header's FIRE paragraph for
	// the race this wins and why one tick is safe.
	editorForegroundConfirmMs = 400
	// The pre-FIX190 fire threshold: the editor holding the
	// foreground continuously for this long. It survives only
	// as the NC seam's restored law (PVLDS_FIX190_NC=lateclose
	// judges the editor road on it and stands the player-gone
	// road down - the old judgement exactly).
	editorForegroundSustainMs = 1200
	// Grace after the FrontEndControls request before escalating
	// to WM_CLOSE (an acked request still needs a moment to act).
	fecGraceMs = 4000
	// After WM_CLOSE, wait this long for the process to die
	// before concluding the close did not land.
	closeGiveUpMs = 12000
	// FIX153: how long a live session may run with no play
	// excursion latched and no runtime stamped before it is
	// judged an editor landing and closed on the ladder. The
	// scale deliberately mirrors main.go's pendingTimeoutSec -
	// the standing never-materialised bound - and real loads
	// (~8s) sit two orders of magnitude inside it.
	neverPlayedBoundMs = pendingTimeoutSec * 1000
)

// FIX190 NC seam: PVLDS_FIX190_NC=lateclose restores the
// pre-FIX190 fire judgement exactly (the editor road judged
// on editorForegroundSustainMs, no player-gone road). A var,
// not a const, so the harness can flip it in-process.
var fix190LateClose = os.Getenv("PVLDS_FIX190_NC") == "lateclose"

// fireAfterMs is the stage-0 editor road's threshold in
// force: the FIX190 one-tick confirm, or the pre-FIX190
// sustain under the NC seam.
func (cl *closer) fireAfterMs() int64 {
	if fix190LateClose {
		return editorForegroundSustainMs
	}
	return editorForegroundConfirmMs
}

// FIX191 NC seam: PVLDS_FIX191_NC=bookworkfirst restores
// the FIX190 fire-tick order exactly (the bridge stage's
// interception and adoption wait before the send, the
// enumeration send). A var, not a const, so the harness
// can flip it in-process.
var fix191BookworkFirst = os.Getenv("PVLDS_FIX191_NC") == "bookworkfirst"

// FIX192 NC seam: PVLDS_FIX192_NC=singleshot restores
// the FIX191 behaviour exactly (one send at the fire,
// no repeats, the grace from that send; the ack note
// still records, inert). A var, not a const, so the
// harness can flip it in-process.
var fix192SingleShot = os.Getenv("PVLDS_FIX192_NC") == "singleshot"

// fecTargetCache is the per-session cache of the
// FrontEndControls target window (FIX191): the editor
// frame's handle, resolved by the standing snapshot
// machinery (windowState.editorHWND — the largest visible
// VPinball-class window, the ladder's WM_CLOSE target).
// The editor frame is created at the game process's start
// and never recreated, so the handle is stable for the
// process's life; the cache is nevertheless refreshed
// silently from every closer tick's snapshot, so any
// surprise heals on the next tick at no log cost. Fed
// only through note (never logged); a zero reading never
// erases a standing handle, and a new session resets.
type fecTargetCache struct {
	sessionID int
	hwnd      uintptr
}

// note records this tick's resolved editor handle for
// the session. A session change resets the cache
// wholesale (the new session's first nonzero reading
// is its handle).
func (c *fecTargetCache) note(sessionID int, editorHWND uintptr) {
	if sessionID != c.sessionID {
		*c = fecTargetCache{sessionID: sessionID}
	}
	if editorHWND != 0 {
		c.hwnd = editorHWND
	}
}

// hwndFor returns the cached target for the session, 0
// when none stands (the caller then takes the fresh
// enumeration road).
func (c *fecTargetCache) hwndFor(sessionID int) uintptr {
	if sessionID != c.sessionID {
		return 0
	}
	return c.hwnd
}

// The send leaves, var-seamed so the bench can fake them
// (the real ones are platform code: closer_windows.go /
// closer_other.go). fecSendAll is today's fire-path send
// (every top-level window of the process, in enumeration
// order, until one acks); fecSendTo is the cached-handle
// send (the one resolved window).
var (
	fecSendTo  = sendFrontEndControlsCloseTo
	fecSendAll = sendFrontEndControlsClose
)

// sendCloseApp is FIX191's fire-tick send: the cached
// handle first — one message to the window the session
// has been resolving all along — and on any non-ack the
// fallback to today's exact path (the fresh enumeration
// send), so the worst case is the pre-FIX191 send plus
// one cheap refused message.
func sendCloseApp(gamePID int, cachedHWND uintptr) bool {
	if cachedHWND != 0 && fecSendTo(cachedHWND) {
		return true
	}
	return fecSendAll(gamePID)
}

// closeAppSend is the send in force for a fire tick: the
// cached-handle road, or — under the NC seam — today's
// enumeration send alone (the FIX190 order restored
// whole, sends included).
func closeAppSend(gamePID int, cachedHWND uintptr) bool {
	if fix191BookworkFirst {
		return fecSendAll(gamePID)
	}
	return sendCloseApp(gamePID, cachedHWND)
}

// runExitFire performs one fire tick's two acts in the
// order in force and returns the send's ack. send
// performs the CLOSE_APP send and writes the send line
// (the caller owns its wording); bookwork performs the
// tick's remaining bookkeeping (the bridge adoption and
// its log lines). FIX191's order: the send is the tick's
// first observable act, the bookkeeping follows. The NC
// seam restores FIX190's: bookkeeping (the interception
// and the adoption wait) before the send.
func runExitFire(send func() bool, bookwork func()) bool {
	if fix191BookworkFirst {
		bookwork()
		return send()
	}
	ack := send()
	bookwork()
	return ack
}

// closer is the per-session exit detector + close ladder. The
// duty is unconditional - there is no switch - but it only acts
// in a live session with the game process alive: the exit
// judgement armed as described above, or the never-played
// bound (FIX153) for a session that never armed at all. It
// fires each escalation step at most once per session. A new
// sessionID resets everything.
type closer struct {
	sessionID     int
	excursion     bool  // arming half (b): the player window held the foreground - on a live tick (subject to the push guard), or on a loading tick carrying the runtime witness as well (FIX150/FIX153, see tick)
	armed         bool  // both arming halves latched; the arm is reported once, on its tick
	editorSinceMs int64 // first tick of the current sustained editor foreground; 0 = not in it
	// FIX190: the player-gone reading's persistence clock -
	// the first tick of the current continuous playerGone
	// reading (tick derives it from the snapshot's
	// playerHWND, the same fact the caller feeds
	// suspicion()); 0 = a player target stood in the last
	// tick's window set.
	playerGoneSinceMs int64
	stage             int   // 0 watching, 1 FEC sent, 2 WM_CLOSE sent, 3 gave up
	actionAtMs        int64 // when the current stage's action went out
	// FIX192: stage 1's acknowledgement state, fed by
	// noteFECResult after every send of the episode.
	// fecAcked latches on the first acknowledged send
	// and ends the repeat road; fecAttempts counts the
	// episode's sends (the fire is attempt 1) for the
	// caller's per-attempt send lines. Both are born
	// zero with the session and reset where stage 1 is
	// entered, so an episode always starts
	// unacknowledged with no attempts.
	fecAcked    bool
	fecAttempts int
	// FIX190: the stage-0 fire's own facts, recorded at the
	// fire so the caller's log line prints the timing that
	// actually fired: fireElapsedMs is the elapsed that
	// crossed the confirm (the editor hold, or the
	// player-gone persistence when fireByPlayerGone).
	fireElapsedMs    int64
	fireByPlayerGone bool
	pushMs           int64 // when this session's one-shot focus handoff fired; 0 = no push (yet)
	liveSinceMs      int64 // FIX153: the first live tick's clock - the never-played bound measures from here
	liveClocked      bool  // FIX153: liveSinceMs stands (a first live tick at t=0 must not read as unset)
}

// suspicion reports the detector's raw exit suspicion,
// judged from the state tick has just consumed: an
// armed session, its ladder not yet fired (stage 0),
// and either the editor holding the foreground with
// the sustain running (editorSinceMs stands - tick
// resets it on any non-editor tick) or the player
// window gone from the game's window set (playerGone,
// the caller's half of the reading). FIX175's bridge
// suspicion stage (bridge.go) keys on exactly this:
// the suspicion is the confirmation's first tick -
// the editor's foreground hold the confirm will judge
// for editorForegroundConfirmMs before it fires - so a
// hold requested on suspicion is already standing,
// and the bridge already presenting, when the fire
// lands. An unarmed session never suspects: without
// the excursion there is no episode to anticipate
// (an editor foreground is then just the spawn state
// continuing), and the never-played bound - the one
// fire an unarmed session can produce - is minutes
// out, far past any hold's safety cap.
func (cl *closer) suspicion(playerGone bool) bool {
	return cl.armed && cl.stage == 0 && (cl.editorSinceMs != 0 || playerGone)
}

// noteFECResult records the outcome of one CLOSE_APP
// send of the standing stage-1 episode (FIX192): the
// caller in main.go owns the sends and reports each
// one's acknowledgement back here - the feedback the
// closer never had before this round, when stage 1
// waited out the grace blind. An acknowledged send
// latches fecAcked and ends the repeat road (tick
// returns closeFECRepeat only while the episode stands
// unacknowledged); an unacknowledged one leaves the
// episode standing for the next tick's repeat. Returns
// the send's attempt number within the episode (the
// fire is 1) for the caller's per-attempt send line.
func (cl *closer) noteFECResult(ack bool) int {
	cl.fecAttempts++
	if ack {
		cl.fecAcked = true
	}
	return cl.fecAttempts
}

// notePush records the session's one-shot focus handoff (the
// caller in main.go performs it exactly once per session, at
// the hand-off). Excursions observed at or before this tick do
// not count toward arming - see the header's push guard: any
// excursion latched before the push is cleared, so arming
// always waits for play to hold the foreground on its own at
// a tick after the push. If play's foreground genuinely stays
// away, the very next tick re-latches it - the guard costs
// one tick, never the arm. (An already-latched ARM is not
// revoked: the push lands at the hand-off, and a session that
// armed before it armed on play's own evidence.)
func (cl *closer) notePush(sessionID int, nowMs int64) {
	if sessionID != cl.sessionID {
		*cl = closer{sessionID: sessionID}
	}
	cl.pushMs = nowMs
	cl.excursion = false
}

// tick advances the detector by one watchdog tick. sighted is
// the sighting gate's latch for this session (the contract's
// game_window_seen - arming half (a)). runtimeSighted is the
// session's runtime stamp (the contract's runtime_seen): the
// table's runtime demonstrably existed - the load was over
// and play began. The second return reports the arm event:
// true on exactly the tick the detector armed, so the caller
// can log it once per session.
func (cl *closer) tick(nowMs int64, sessionID int, state string, alive bool, sighted bool, runtimeSighted bool, ws windowState) (closeAction, bool) {
	if sessionID != cl.sessionID {
		*cl = closer{sessionID: sessionID}
	}
	if state != "live" || !alive {
		// Never fires while the launcher is resident/loading,
		// never against a dead process; the sustain clock
		// does not run here either. But ONE observation is
		// gathered in the loading phase (FIX150): the
		// excursion may latch, on play evidence the load
		// cannot counterfeit - the runtime has been sighted
		// (the table is genuinely up) AND the foreground is
		// the PLAYER window itself. Merely "not the editor"
		// is worth nothing here (the load's own foreground
		// cycling is all not-the-editor - the inert-during-
		// loading pin keeps that law), and the sighting
		// alone stamps off the editor canvas seconds into a
		// load. The hand-off gate (FIX149/150) holds the
		// launcher's exit while a table is already playing,
		// so a fast table can land in its editor before the
		// session ever goes live; without this latch its
		// excursion - which happened in here - would be
		// invisible, the detector would never arm, and the
		// editor would never be closed. The arm still
		// completes only in live (below), the sustain still
		// runs only in live, and the push guard still
		// clears a latch the one-shot handoff push precedes
		// (notePush) - a push that lands means the player
		// window took the foreground at the hand-off, and
		// the next live tick re-latches on play's own story.
		if state == "loading" && alive && runtimeSighted && ws.fgIsPlayer {
			cl.excursion = true
		}
		cl.editorSinceMs = 0
		cl.playerGoneSinceMs = 0
		return closeNone, false
	}
	// FIX153: the never-played bound's clock starts at the
	// session's first live tick (the cold-spawn road
	// promotes ~1s after spawn, so this is effectively
	// the game's age).
	if !cl.liveClocked {
		cl.liveSinceMs = nowMs
		cl.liveClocked = true
	}
	// FIX190: the player-gone reading's persistence clock.
	// The reading is the caller's raw per-tick census -
	// ws.playerHWND == 0, no player target in this tick's
	// window set (the same fact the caller feeds
	// suspicion()) - so one tick of it proves nothing: the
	// clock runs only while the reading stands
	// continuously, and any tick with a player target in
	// the set resets it, exactly as a non-editor tick
	// resets the sustain clock.
	if ws.playerHWND == 0 {
		if cl.playerGoneSinceMs == 0 {
			cl.playerGoneSinceMs = nowMs
		}
	} else {
		cl.playerGoneSinceMs = 0
	}
	// Arming. The excursion half registers on a live tick
	// whose foreground is the PLAYER WINDOW - before or
	// after the sighting stamps; both orders arm - EXCEPT
	// a tick at or before the session's recorded focus
	// push: that foreground may be the push's own
	// placement, not play's (the push guard, see the
	// header). FIX153: merely "not the editor" no longer
	// registers - a load's own foreground cycling (the
	// Preparing Table dialog, Virtual Desktop's window)
	// is all not-the-editor, and session 329 armed on
	// exactly that and killed a loading table.
	if ws.fgIsPlayer && !cl.excursion && (cl.pushMs == 0 || nowMs > cl.pushMs) {
		cl.excursion = true
	}
	armedNow := false
	if !cl.armed && sighted && cl.excursion {
		cl.armed = true
		armedNow = true
	}
	if cl.armed || cl.stage > 0 {
		// FIX192: the repeat road. Stage 1 stands and no
		// send of the episode has been acknowledged: the
		// close is re-sent on this tick, whatever the
		// foreground - the editor-foreground gate below
		// pauses the LADDER (the WM_CLOSE and give-up
		// stages keep that behaviour, and the grace
		// boundary below hands the episode back to it),
		// but it must not starve the repeat: the external
		// terminator's window runs from the editor's
		// appearance regardless of where the foreground
		// flickers, and the editor thread the repeat is
		// waiting on frees up on its own schedule, not
		// the foreground's. The grace clock runs from
		// the FIRST send (actionAtMs, set at the fire):
		// at the boundary the repeats stop and the
		// ladder advances on its existing law below.
		// Stood down whole under the NC seam
		// (PVLDS_FIX192_NC=singleshot): the single shot
		// and the blind grace, exactly as FIX191 left
		// them.
		if cl.stage == 1 && !cl.fecAcked && !fix192SingleShot && nowMs-cl.actionAtMs < fecGraceMs {
			return closeFECRepeat, armedNow
		}
		// FIX190: the player-gone road. The player window's
		// absence persisting the confirm span fires the close
		// on this tick, wherever the foreground lies - the
		// foreground cannot be the player (there is none),
		// and the table-exit shape on a rig whose player
		// window actually closes is exactly this: the editor
		// standing, the player gone, the foreground wherever
		// the desktop left it. (Stood down under the NC
		// seam: the pre-FIX190 judgement had no such road.)
		if cl.stage == 0 && !fix190LateClose && cl.playerGoneSinceMs != 0 && nowMs-cl.playerGoneSinceMs >= editorForegroundConfirmMs {
			cl.stage = 1
			cl.actionAtMs = nowMs
			cl.fecAcked = false
			cl.fecAttempts = 0
			cl.fireElapsedMs = nowMs - cl.playerGoneSinceMs
			cl.fireByPlayerGone = true
			return closeFEC, armedNow
		}
		// The confirm and the ladder. The stage half also
		// runs unarmed when a ladder is already in flight:
		// the never-played bound (below) starts one without
		// an arm, and its escalation and give-up must still
		// complete on editor ticks.
		if !ws.fgIsEditor {
			// The foreground left the editor: any sustain in
			// progress is broken, and a ladder already fired
			// pauses here (its stage waits for the editor state
			// to return, exactly as the window-trigger ladder
			// did) - it never advances against a foreground that
			// says the player is somewhere else.
			cl.editorSinceMs = 0
			return closeNone, armedNow
		}
		if cl.editorSinceMs == 0 {
			cl.editorSinceMs = nowMs
		}
		switch cl.stage {
		case 0:
			if nowMs-cl.editorSinceMs >= cl.fireAfterMs() {
				cl.stage = 1
				cl.actionAtMs = nowMs
				cl.fecAcked = false
				cl.fecAttempts = 0
				cl.fireElapsedMs = nowMs - cl.editorSinceMs
				cl.fireByPlayerGone = false
				return closeFEC, armedNow
			}
		case 1:
			if nowMs-cl.actionAtMs >= fecGraceMs {
				cl.stage = 2
				cl.actionAtMs = nowMs
				return closeWMClose, armedNow
			}
		case 2:
			if nowMs-cl.actionAtMs >= closeGiveUpMs {
				cl.stage = 3
				return closeGiveUp, armedNow
			}
		}
		return closeNone, armedNow
	}
	// FIX153, the never-played bound: live this long with
	// no play excursion latched and no runtime ever
	// stamped, the table demonstrably never became a
	// table - it failed into its editor. Close it on the
	// standing ladder (its own action, so the log tells
	// the landing apart from an exit) and let the death
	// path bring the launcher back. Judged only on an
	// editor-foreground tick: the landing state itself.
	if !cl.excursion && !runtimeSighted && ws.fgIsEditor && nowMs-cl.liveSinceMs >= neverPlayedBoundMs {
		cl.stage = 1
		cl.actionAtMs = nowMs
		cl.fecAcked = false
		cl.fecAttempts = 0
		return closeNeverPlayed, armedNow
	}
	// Unarmed, the editor holding the foreground is the
	// load/spawn state continuing - never an exit, and the
	// sustain clock does not run.
	cl.editorSinceMs = 0
	return closeNone, armedNow
}
