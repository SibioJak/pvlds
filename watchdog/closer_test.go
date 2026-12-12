package main

import "testing"

// The exit detector (closer.go), exercised on Linux. The
// foreground facts are scripted here exactly as the integration
// smokes script them (window_linux.go's foreground marker); the
// Windows message leaves are compile-verified only - what these
// tests prove is when the detector arms, sustains, fires,
// escalates, and stops.
//
// The detector's trigger is the FOREGROUND (field forensics,
// sessions 25/26, 2026-10-23): the old player-gone + editor-
// present composite can never complete on Chris's rig because
// the window the sighting stamps off - a hidden "CVFrame" - is
// VPX's editor canvas and persists in the editor state. The
// detector arms on (sighting stamped) + (a play excursion:
// the player window holding the foreground - FIX153; a merely
// non-editor foreground is the load's own cycling and arms
// nothing), then fires when a suspicion reading persists one
// guard tick (FIX190: editorForegroundConfirmMs - the editor
// holding the foreground, or the player window gone). A session that never latches
// play and never stamps its runtime is closed at the
// never-played bound instead (FIX153's editor landing). The duty
// is unconditional (no switch, no hold gesture - both stricken
// 2026-10-22): tick() takes no enabled flag.

// tickIn is one scripted tick's inputs to the detector.
type tickIn struct {
	state    string
	alive    bool
	sighted  bool
	runtime  bool // the session's runtime has been sighted (FIX150's loading witness half)
	fgEd     bool // the foreground is the editor window
	fgPlayer bool // the foreground is the player window itself
	// FIX190: the player window is gone from the game's
	// window set this tick (the snapshot carries no player
	// target). Default false: a standing player target
	// (playerHWND 777 in drive) - the shape on Chris's rig,
	// where the SDL window persists behind the editor.
	playerGone bool
}

var (
	// FIX153: the excursion tick is the PLAYER WINDOW holding
	// the foreground - the fixture now actually sets fgPlayer
	// (it never did: the old tests scripted a generic
	// non-editor foreground, the exact looseness FIX153
	// removes from the live latch).
	fgPlayer  = tickIn{state: "live", alive: true, sighted: true, fgEd: false, fgPlayer: true}
	fgEditor  = tickIn{state: "live", alive: true, sighted: true, fgEd: true}
	fgLoading = tickIn{state: "loading", alive: true, sighted: false, fgEd: true}
)

// drive runs n identical ticks at stepMs spacing starting at
// fromMs, returning the actions produced and how many arm
// events fired.
func drive(c *closer, session int, fromMs int64, n int, stepMs int64, in tickIn) ([]closeAction, int) {
	var out []closeAction
	arms := 0
	for i := 0; i < n; i++ {
		ws := windowState{fgIsEditor: in.fgEd, fgIsPlayer: in.fgPlayer, editorHWND: 99, playerHWND: 777}
		if in.playerGone {
			ws.playerHWND = 0
		}
		a, armed := c.tick(fromMs+int64(i)*stepMs, session, in.state, in.alive, in.sighted, in.runtime, ws)
		if a != closeNone {
			out = append(out, a)
		}
		if armed {
			arms++
		}
	}
	return out, arms
}

// arm walks the prologue every firing sequence has: one live
// tick with the player window holding the foreground (the
// excursion), with the sighting already stamped. Asserts the
// arm event fired exactly once.
func arm(t *testing.T, c *closer, session int, atMs int64) {
	t.Helper()
	_, arms := drive(c, session, atMs, 1, 100, fgPlayer)
	if arms != 1 {
		t.Fatalf("excursion tick did not arm the detector (arms=%d)", arms)
	}
}

// wantFireThenRepeats asserts the action stream a drive
// that crosses a fire produces under FIX192: the fire
// itself, then a repeat on every later tick inside the
// grace. drive never notes a send's result back, so the
// episode stands unacknowledged throughout - main.go's
// shape exactly when no send has landed.
func wantFireThenRepeats(t *testing.T, got []closeAction, repeats int) {
	t.Helper()
	if len(got) != repeats+1 || got[0] != closeFEC {
		t.Fatalf("actions = %v, want the fire then %d repeats", got, repeats)
	}
	for _, a := range got[1:] {
		if a != closeFECRepeat {
			t.Fatalf("actions = %v, want repeats after the fire", got)
		}
	}
}

// The arm latches on the excursion tick, the confirm runs on
// elapsed time, and the close fires at editorForegroundConfirmMs
// after the editor foreground begins - not a tick inside it
// (FIX190: the one-tick confirm, not the old 1200ms sustain).
func TestDetectorArmsAndFiresOnSustain(t *testing.T) {
	c := &closer{}
	arm(t, c, 1, 0)
	// Editor foreground from t=100: nothing while the elapsed
	// is inside the confirm (ticks at 100..100+confirm-100).
	if got, _ := drive(c, 1, 100, int(editorForegroundConfirmMs/100), 100, fgEditor); len(got) != 0 {
		t.Fatalf("fired inside the confirm: %v", got)
	}
	got, arms := drive(c, 1, 100+editorForegroundConfirmMs, 1, 100, fgEditor)
	if len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC at the confirm boundary, got %v", got)
	}
	if arms != 0 {
		t.Fatalf("arm event fired twice")
	}
}

// A sub-confirm editor blip (a dialog shuffle, a focus flicker)
// breaks the confirm clock; a later genuine landing starts it
// fresh and fires on its own full confirm. (FIX190: the blip
// is now anything under one guard tick - the persistence is
// the protection the 1200ms sustain used to provide.)
func TestDetectorSustainResetsWhenForegroundLeaves(t *testing.T) {
	c := &closer{}
	arm(t, c, 1, 0)
	// A blip: editor foreground that leaves one tick before
	// the confirm would complete (elapsed peaks at
	// confirm-100).
	drive(c, 1, 100, int(editorForegroundConfirmMs/100)-1, 100, fgEditor)
	drive(c, 1, 100+editorForegroundConfirmMs-100, 1, 100, fgPlayer) // leaves: clock resets
	// The fresh landing: nothing inside its own confirm...
	if got, _ := drive(c, 1, 100+editorForegroundConfirmMs, int(editorForegroundConfirmMs/100), 100, fgEditor); len(got) != 0 {
		t.Fatalf("fired on the stale confirm after the reset: %v", got)
	}
	// ...and the fire at its boundary.
	if got, _ := drive(c, 1, 100+2*editorForegroundConfirmMs, 1, 100, fgEditor); len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC after the fresh full confirm, got %v", got)
	}
}

// Defensive core: the editor holds the foreground from the
// spawn instant and never leaves it. Even with the sighting
// stamped, the detector never arms - there was no excursion -
// so a silent exit inside that state is undetectable BY
// DESIGN and the duty must not guess at it. (What happens
// when this state outlives the never-played bound is
// FIX153's editor-landing leg, below - the bound is a
// separate judgement, not an arm; this drive stays well
// inside it.)
func TestDetectorNoExcursionNeverArms(t *testing.T) {
	c := &closer{}
	// 60s of editor foreground, sighted the whole time.
	got, arms := drive(c, 1, 0, 600, 100, fgEditor)
	if arms != 0 || len(got) != 0 {
		t.Fatalf("armed/fired without an excursion (arms=%d, actions=%v)", arms, got)
	}
}

// The other arming half: excursions aplenty, but the sighting
// never stamps (the table never loaded - editor-only from
// birth, the mid-load-kill shape). Never arms, never fires.
func TestDetectorNoSightingNeverArms(t *testing.T) {
	c := &closer{}
	unsighted := fgPlayer
	unsighted.sighted = false
	if _, arms := drive(c, 1, 0, 10, 100, unsighted); arms != 0 {
		t.Fatalf("armed without a sighting")
	}
	unsightedEd := fgEditor
	unsightedEd.sighted = false
	if got, arms := drive(c, 1, 1000, 600, 100, unsightedEd); arms != 0 || len(got) != 0 {
		t.Fatalf("armed/fired without a sighting (arms=%d, actions=%v)", arms, got)
	}
}

// Arming observations are a live-session story: the same inputs
// during loading arm nothing, and the sustain clock does not
// pre-run there - it starts when the (now armed) detector first
// sees the editor foreground in live.
func TestDetectorInertDuringLoading(t *testing.T) {
	c := &closer{}
	drive(c, 1, 0, 50, 100, fgLoading) // VPX up, loading, editor foreground
	// Sighted + excursion inputs, but still loading: inert.
	loadPlay := tickIn{state: "loading", alive: true, sighted: true, fgEd: false}
	if _, arms := drive(c, 1, 5000, 5, 100, loadPlay); arms != 0 {
		t.Fatalf("armed during loading")
	}
	loadEd := tickIn{state: "loading", alive: true, sighted: true, fgEd: true}
	if got, _ := drive(c, 1, 5500, 50, 100, loadEd); len(got) != 0 {
		t.Fatalf("fired during loading: %v", got)
	}
	// Live now, editor foreground held from before: still no
	// excursion observed in live, so no arm and no fire...
	if got, arms := drive(c, 1, 10500, 50, 100, fgEditor); arms != 0 || len(got) != 0 {
		t.Fatalf("armed/fired on a live continuation without a live excursion (arms=%d, actions=%v)", arms, got)
	}
	// ...until a live excursion happens, after which a fresh
	// full confirm fires.
	arm(t, c, 1, 15500)
	if got, _ := drive(c, 1, 15600, int(editorForegroundConfirmMs/100), 100, fgEditor); len(got) != 0 {
		t.Fatalf("fired inside the post-arm confirm: %v", got)
	}
	if got, _ := drive(c, 1, 15600+editorForegroundConfirmMs, 1, 100, fgEditor); len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC after the post-arm confirm, got %v", got)
	}
}

// FIX150 (the hand-off gate era): the gate holds the
// launcher's exit while the table is already playing, so a
// fast table's whole play phase - and its exit landing -
// can happen inside the loading phase. The excursion may
// therefore latch during loading, but only on the witness
// the load cannot counterfeit: the runtime has been
// sighted AND the foreground is the player window itself.
// Nothing arms or fires during loading; the arm completes
// on the first live tick, the confirm runs from there, and
// the close fires on it - the pre-gate choreography,
// restored for a table that exited during the hold.
func TestDetectorLoadingWitnessLatches(t *testing.T) {
	c := &closer{}
	// Loading: runtime sighted, the player window holds the
	// foreground (play, witnessed). Inert: no arm, no fire.
	loadPlay := tickIn{state: "loading", alive: true, sighted: true, runtime: true, fgPlayer: true}
	if got, arms := drive(c, 1, 0, 30, 100, loadPlay); arms != 0 || len(got) != 0 {
		t.Fatalf("armed/fired during loading on the witness (arms=%d, actions=%v)", arms, got)
	}
	// The table lands in its editor, still loading: inert,
	// and the confirm does not pre-run.
	loadEd := tickIn{state: "loading", alive: true, sighted: true, runtime: true, fgEd: true}
	if got, arms := drive(c, 1, 3000, 30, 100, loadEd); arms != 0 || len(got) != 0 {
		t.Fatalf("armed/fired during loading on the landing (arms=%d, actions=%v)", arms, got)
	}
	// Live, the editor still holding the foreground: the
	// arm completes on the first live tick (the latched
	// excursion + the sighting), the confirm runs its full
	// length from there, then the close fires.
	if got, arms := drive(c, 1, 6000, int(editorForegroundConfirmMs/100), 100, fgEditor); arms != 1 || len(got) != 0 {
		t.Fatalf("expected exactly the arm inside the confirm (arms=%d, actions=%v)", arms, got)
	}
	if got, _ := drive(c, 1, 6000+editorForegroundConfirmMs, 1, 100, fgEditor); len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC at the confirm boundary, got %v", got)
	}
}

// The witness is a conjunction - either half alone latches
// nothing. Player foreground during loading WITHOUT the
// runtime is the load's own story (the focus sequence puts
// it there while the table is still coming up); the
// runtime without the player foreground is a table up
// behind a dialog. After either, a live editor continuation
// arms nothing - the inert-during-loading law, unchanged
// for every input the witness does not cover.
func TestDetectorLoadingNoWitnessNoLatch(t *testing.T) {
	noRuntime := &closer{}
	loadPlay := tickIn{state: "loading", alive: true, sighted: true, fgPlayer: true}
	drive(noRuntime, 1, 0, 30, 100, loadPlay)
	if got, arms := drive(noRuntime, 1, 3000, 50, 100, fgEditor); arms != 0 || len(got) != 0 {
		t.Fatalf("armed/fired without the runtime witness (arms=%d, actions=%v)", arms, got)
	}
	noPlayer := &closer{}
	loadBehind := tickIn{state: "loading", alive: true, sighted: true, runtime: true}
	drive(noPlayer, 1, 0, 30, 100, loadBehind)
	if got, arms := drive(noPlayer, 1, 3000, 50, 100, fgEditor); arms != 0 || len(got) != 0 {
		t.Fatalf("armed/fired without the player-foreground witness (arms=%d, actions=%v)", arms, got)
	}
}

// The ladder still escalates on elapsed time (FEC, +4s WM_CLOSE,
// +12s give up, exactly once), and a foreground departure
// mid-ladder pauses the ESCALATION instead of advancing it:
// the WM_CLOSE and give-up stages only advance while the
// editor holds the foreground. (FIX192 re-pin: the away
// stretch is no longer silent - the stage-1 repeat road
// fires there, on any foreground, until the grace boundary.
// A repeat is not an escalation: it is the same stage-1
// send again, and the escalation still waits for the
// editor's return, as the second half of this leg pins.)
func TestDetectorEscalatesPausesAndGivesUpOnce(t *testing.T) {
	c := &closer{}
	arm(t, c, 1, 0)
	drive(c, 1, 100, int(editorForegroundConfirmMs/100), 100, fgEditor) // confirm runs
	got, _ := drive(c, 1, 100+editorForegroundConfirmMs, 1, 100, fgEditor)
	if len(got) != 1 || got[0] != closeFEC { // FEC at the confirm boundary (t=500)
		t.Fatalf("expected FEC, got %v", got)
	}
	// Foreground leaves for a long stretch. Inside the
	// grace (the fire's +4s, to t=4500) every away tick
	// carries a repeat - the pause does not starve it.
	if got, _ := drive(c, 1, 200+editorForegroundConfirmMs, 39, 100, fgPlayer); len(got) != 39 {
		t.Fatalf("expected a repeat on every away tick inside the grace, got %v", got)
	} else {
		for _, a := range got {
			if a != closeFECRepeat {
				t.Fatalf("the away stretch escalated inside the grace: %v", got)
			}
		}
	}
	// Past the grace boundary the repeats stop too, and
	// the ladder simply waits: no escalation while the
	// foreground is away.
	if got, _ := drive(c, 1, 4500, 61, 100, fgPlayer); len(got) != 0 {
		t.Fatalf("ladder advanced while the foreground was away: %v", got)
	}
	// The editor state returns; the grace is long past, so the
	// escalation lands on the first editor tick.
	if got, _ := drive(c, 1, 10200+editorForegroundConfirmMs, 1, 100, fgEditor); len(got) != 1 || got[0] != closeWMClose {
		t.Fatalf("expected WM_CLOSE on the ladder's return, got %v", got)
	}
	// Give up 12s later, and never anything again.
	if got, _ := drive(c, 1, 10300+editorForegroundConfirmMs, 119, 100, fgEditor); len(got) != 0 {
		t.Fatalf("gave up early: %v", got)
	}
	if got, _ := drive(c, 1, 22200+editorForegroundConfirmMs, 1, 100, fgEditor); len(got) != 1 || got[0] != closeGiveUp {
		t.Fatalf("expected the give-up, got %v", got)
	}
	if got, _ := drive(c, 1, 22300+editorForegroundConfirmMs, 200, 100, fgEditor); len(got) != 0 {
		t.Fatalf("acted after giving up: %v", got)
	}
}

// The push guard: the watchdog's one-shot focus handoff can
// itself place the foreground on a non-editor game window, so
// an excursion manufactured by the push must not arm the
// detector. Excursions at the push tick (and any latched
// before it) do not count; the first excursion at a tick AFTER
// the push arms as usual, and the full sequence then fires.
func TestDetectorPushGuard(t *testing.T) {
	c := &closer{}
	// Arm BEFORE the push (the launcher marked the session
	// live while still exiting; play's excursion latched on
	// its own evidence): the push does NOT revoke a latched
	// arm, and a sustained editor foreground still fires.
	drive(c, 1, 0, 1, 100, fgPlayer) // excursion -> arm
	c.notePush(1, 100)
	if !c.armed {
		t.Fatalf("the push revoked a latched arm")
	}
	// The fire lands at the confirm (t=600); the drive's
	// remaining ticks carry FIX192's repeats (the episode
	// stands unacknowledged - drive notes no result).
	if got, _ := drive(c, 1, 200, 13, 100, fgEditor); len(got) == 0 || got[0] != closeFEC {
		t.Fatalf("pre-push arm did not survive the push: %v", got)
	} else {
		wantFireThenRepeats(t, got, 8)
	}

	// The strict sequence: push recorded first, then the
	// foreground away at the push's own tick and before it
	// could be play's doing.
	c2 := &closer{}
	c2.notePush(1, 1000)
	// Tick AT the push time with the foreground away (what
	// the push itself may have manufactured): no excursion.
	if _, arms := drive(c2, 1, 1000, 1, 100, fgPlayer); arms != 0 {
		t.Fatalf("armed on the push tick's own excursion")
	}
	// A full editor sustain right after cannot fire - the
	// detector never armed.
	if got, _ := drive(c2, 1, 1100, 30, 100, fgEditor); len(got) != 0 {
		t.Fatalf("fired without a post-push excursion: %v", got)
	}
	// Play takes the foreground at a tick after the push:
	// arms now, and the landing after it fires (then the
	// FIX192 repeats, as above).
	arm(t, c2, 1, 4200)
	if got, _ := drive(c2, 1, 4300, 13, 100, fgEditor); len(got) == 0 || got[0] != closeFEC {
		t.Fatalf("expected FEC after the post-push arm + sustain, got %v", got)
	} else {
		wantFireThenRepeats(t, got, 8)
	}
}

// The push guard and session freshness: a push noted for a
// new session resets the detector like any other session
// change (no excursion, sighting, or sustain leaks across).
func TestDetectorPushGuardNewSession(t *testing.T) {
	c := &closer{}
	arm(t, c, 1, 0)
	c.notePush(2, 5000)
	if got, arms := drive(c, 2, 5100, 30, 100, fgEditor); arms != 0 || len(got) != 0 {
		t.Fatalf("session 2 inherited state across notePush (arms=%d, actions=%v)", arms, got)
	}
}

// FIX153 leg (a) - the session 329 replay, and the NC against
// the pre-FIX153 law. A cold-spawn session, live from the
// spawn's first seconds: the sighting stamps off the editor
// canvas, the runtime stamps, the foreground cycles editor ->
// Preparing Table dialog -> editor, and the editor then holds
// the foreground well past the sustain while the table is
// STILL LOADING. Under the old live latch the dialog tick
// (merely not-the-editor) armed the detector and the editor's
// hold killed the table; here nothing may arm and nothing may
// fire. Leg (b) rides the same session: the player foreground
// arrives late (the load finished), play proceeds, and a
// genuine exit landing afterwards fires on the confirm
// (FIX190's timing; the arming law is FIX153's, unchanged).
func TestFix153Session329Replay(t *testing.T) {
	c := &closer{}
	// Spawn instant: live (promoted), editor foreground, the
	// sighting not yet stamped.
	spawn := tickIn{state: "live", alive: true, sighted: false, fgEd: true}
	if got, arms := drive(c, 1, 0, 10, 100, spawn); arms != 0 || len(got) != 0 {
		t.Fatalf("acted at the spawn instant (arms=%d, actions=%v)", arms, got)
	}
	// The sighting stamps; the editor still holds the
	// foreground mid-load.
	loadEd := tickIn{state: "live", alive: true, sighted: true, fgEd: true}
	if got, arms := drive(c, 1, 1000, 10, 100, loadEd); arms != 0 || len(got) != 0 {
		t.Fatalf("armed on the mid-load editor foreground (arms=%d, actions=%v)", arms, got)
	}
	// The runtime stamps and the Preparing Table dialog takes
	// the foreground for a tick - the old law's arming tick.
	dialog := tickIn{state: "live", alive: true, sighted: true, runtime: true, fgEd: false}
	if got, arms := drive(c, 1, 2000, 1, 100, dialog); arms != 0 || len(got) != 0 {
		t.Fatalf("the dialog tick armed the detector (arms=%d, actions=%v)", arms, got)
	}
	// The editor resumes and holds for 3s - past the sustain,
	// with the sighting AND the runtime both stamped. This is
	// the exact window session 329 died in: no arm, no fire.
	loadEdRt := tickIn{state: "live", alive: true, sighted: true, runtime: true, fgEd: true}
	if got, arms := drive(c, 1, 2100, 30, 100, loadEdRt); arms != 0 || len(got) != 0 {
		t.Fatalf("fired on a loading table (arms=%d, actions=%v)", arms, got)
	}
	if c.armed {
		t.Fatalf("detector armed during the load")
	}
	// The player window takes the foreground - the load
	// finished. NOW the excursion latches and the arm lands.
	play := tickIn{state: "live", alive: true, sighted: true, runtime: true, fgPlayer: true}
	if got, arms := drive(c, 1, 5100, 10, 100, play); arms != 1 || len(got) != 0 {
		t.Fatalf("expected exactly the arm when play took the foreground (arms=%d, actions=%v)", arms, got)
	}
	// A genuine exit landing: the editor holds the foreground
	// and the close fires on the full confirm (leg (b)).
	exitEd := tickIn{state: "live", alive: true, sighted: true, runtime: true, fgEd: true}
	if got, _ := drive(c, 1, 6100, int(editorForegroundConfirmMs/100), 100, exitEd); len(got) != 0 {
		t.Fatalf("fired inside the post-play confirm: %v", got)
	}
	if got, _ := drive(c, 1, 6100+editorForegroundConfirmMs, 1, 100, exitEd); len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC after the post-play confirm, got %v", got)
	}
}

// FIX153 leg (c) - the editor landing: live from spawn, the
// sighting stamped (the editor canvas qualifies), the runtime
// NEVER stamps, the player foreground NEVER happens, the
// editor holds the foreground throughout. The exit detector
// never arms (nothing to arm on), and at the never-played
// bound the landing resolves on the standing ladder - its own
// action first, then the ordinary escalation and give-up -
// instead of hanging forever. One tick before the bound:
// still nothing.
func TestFix153EditorLandingBound(t *testing.T) {
	c := &closer{}
	landing := tickIn{state: "live", alive: true, sighted: true, fgEd: true}
	// 400ms cadence (the watchdog's real tick) up to one tick
	// before the bound: no arm, no action.
	if got, arms := drive(c, 1, 0, 300, 400, landing); arms != 0 || len(got) != 0 {
		t.Fatalf("acted before the bound (arms=%d, actions=%v)", arms, got)
	}
	if c.armed {
		t.Fatalf("an editor landing armed the exit detector")
	}
	// The bound tick (t=120000): the landing fires, in its
	// own words.
	got, arms := drive(c, 1, 120000, 1, 400, landing)
	if arms != 0 || len(got) != 1 || got[0] != closeNeverPlayed {
		t.Fatalf("expected the never-played fire at the bound, got arms=%d actions=%v", arms, got)
	}
	// The ladder completes unarmed: WM_CLOSE after the FEC
	// grace, the give-up after its window, then silence.
	// (FIX192 re-pin: the grace itself now carries the
	// repeat road - the bound's send stands unacknowledged
	// here, so every grace tick re-sends; the escalation
	// still waits out the full grace, as the next drive
	// pins.)
	if got, _ := drive(c, 1, 120400, 9, 400, landing); len(got) != 9 {
		t.Fatalf("expected a repeat on every grace tick, got %v", got)
	} else {
		for _, a := range got {
			if a != closeFECRepeat {
				t.Fatalf("escalated inside the grace: %v", got)
			}
		}
	}
	if got, _ := drive(c, 1, 124000, 1, 400, landing); len(got) != 1 || got[0] != closeWMClose {
		t.Fatalf("expected WM_CLOSE after the grace, got %v", got)
	}
	if got, _ := drive(c, 1, 124400, 29, 400, landing); len(got) != 0 {
		t.Fatalf("gave up early: %v", got)
	}
	if got, _ := drive(c, 1, 136000, 1, 400, landing); len(got) != 1 || got[0] != closeGiveUp {
		t.Fatalf("expected the give-up, got %v", got)
	}
	if got, _ := drive(c, 1, 136400, 50, 400, landing); len(got) != 0 {
		t.Fatalf("acted after the landing's give-up: %v", got)
	}
}

// FIX153 bound exclusions: the bound judges ONLY the
// never-became-a-table shape. A session whose runtime stamped
// (a table demonstrably exists, however invisible its play)
// sits in the editor past the bound untouched - its landing
// is the standing undetectable-by-design case, not a landing
// to close on a clock. And a session that latched play but
// never sighted (no arm possible) is likewise untouched: play
// happened, so it is not the bound's subject either.
func TestFix153BoundExclusions(t *testing.T) {
	runtimeUp := &closer{}
	rtEd := tickIn{state: "live", alive: true, sighted: true, runtime: true, fgEd: true}
	if got, arms := drive(runtimeUp, 1, 0, 400, 400, rtEd); arms != 0 || len(got) != 0 {
		t.Fatalf("the bound fired on a runtime-stamped session (arms=%d, actions=%v)", arms, got)
	}
	latched := &closer{}
	playBlind := tickIn{state: "live", alive: true, sighted: false, fgPlayer: true}
	drive(latched, 1, 0, 5, 400, playBlind) // play latches; no sighting, no arm
	edBlind := tickIn{state: "live", alive: true, sighted: false, fgEd: true}
	if got, arms := drive(latched, 1, 2000, 400, 400, edBlind); arms != 0 || len(got) != 0 {
		t.Fatalf("the bound fired on a play-latched session (arms=%d, actions=%v)", arms, got)
	}
}

// Bounds: a dead process never fires (and its ticks do not run
// the sustain), and a new session starts completely fresh -
// its own sighting and excursion are required before anything
// can fire.
func TestDetectorBoundsAndNewSession(t *testing.T) {
	c := &closer{}
	dead := fgEditor
	dead.alive = false
	if got, arms := drive(c, 1, 0, 300, 100, dead); arms != 0 || len(got) != 0 {
		t.Fatalf("acted against a dead process (arms=%d, actions=%v)", arms, got)
	}
	// Burn session 1 to give-up...
	arm(t, c, 1, 30000)
	drive(c, 1, 30100, 12, 100, fgEditor)
	drive(c, 1, 31300, 1, 100, fgEditor)   // FEC
	drive(c, 1, 31400, 40, 100, fgEditor)  // grace
	drive(c, 1, 35400, 1, 100, fgEditor)   // WM_CLOSE
	drive(c, 1, 35500, 120, 100, fgEditor) // give-up window
	drive(c, 1, 47500, 1, 100, fgEditor)   // give up
	// ...session 2 must not inherit the arm: editor foreground
	// sustained, sighted, but no excursion yet in THIS session.
	if got, arms := drive(c, 2, 100000, 600, 100, fgEditor); arms != 0 || len(got) != 0 {
		t.Fatalf("session 2 inherited session 1's arm (arms=%d, actions=%v)", arms, got)
	}
	arm(t, c, 2, 160000)
	// Session 2 fires on its own arm (then FIX192's
	// repeats - the fresh episode stands unacknowledged,
	// nothing inherited from session 1's ack state).
	if got, _ := drive(c, 2, 160100, 13, 100, fgEditor); len(got) == 0 || got[0] != closeFEC {
		t.Fatalf("session 2 did not fire on its own arm + sustain: %v", got)
	} else {
		wantFireThenRepeats(t, got, 8)
	}
}

// ---- FIX190 legs: the one-tick confirm (the race against
// the external terminator, convicted 2026-12-12). ----

// FIX190 leg (a): at the watchdog's real 400ms cadence, an
// editor foreground that persists to the NEXT tick fires -
// the close lands at the confirm (~400ms), not at the old
// 1200ms sustain. The fire's recorded facts name the road
// and the elapsed that crossed.
func TestFix190FiresAtConfirmNotSustain(t *testing.T) {
	c := &closer{}
	arm(t, c, 1, 0)
	// The suspicion tick: the editor takes the foreground.
	if got, _ := drive(c, 1, 1000, 1, 400, fgEditor); len(got) != 0 {
		t.Fatalf("fired on the suspicion tick itself: %v", got)
	}
	// The next guard tick: the reading persisted - fire.
	got, _ := drive(c, 1, 1000+editorForegroundConfirmMs, 1, 400, fgEditor)
	if len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC one tick after the suspicion, got %v", got)
	}
	if c.fireByPlayerGone || c.fireElapsedMs != editorForegroundConfirmMs {
		t.Fatalf("the fire's facts = (elapsed %d, byPlayerGone %v), want (%d, false)", c.fireElapsedMs, c.fireByPlayerGone, editorForegroundConfirmMs)
	}
}

// FIX190 leg (b): a one-tick editor blip fires nothing - the
// session 578 shape (an editor tick, then a dialog tick
// inside the same second). The blip's clock is broken by
// the non-editor tick exactly as the sustain clock was; a
// later genuine hold fires on its own fresh confirm.
func TestFix190OneTickBlipFiresNothing(t *testing.T) {
	c := &closer{}
	arm(t, c, 1, 0)
	fgDialog := tickIn{state: "live", alive: true, sighted: true} // a non-editor, non-player foreground; the player window stands
	if got, _ := drive(c, 1, 1000, 1, 400, fgEditor); len(got) != 0 {
		t.Fatalf("fired on the blip's first tick: %v", got)
	}
	if got, _ := drive(c, 1, 1400, 1, 400, fgDialog); len(got) != 0 {
		t.Fatalf("fired on the dialog tick that broke the blip: %v", got)
	}
	// A fresh hold starts a fresh clock: nothing on its
	// first tick, the fire on its second.
	if got, _ := drive(c, 1, 1800, 1, 400, fgEditor); len(got) != 0 {
		t.Fatalf("fired on the fresh hold's first tick (a stale clock would have): %v", got)
	}
	if got, _ := drive(c, 1, 2200, 1, 400, fgEditor); len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC on the fresh hold's confirm, got %v", got)
	}
}

// FIX190 leg (c): the player-gone road. The reading is a
// raw per-tick census, so it must PERSIST the same one
// tick: a single gone tick fires nothing, the reading
// standing at the next tick fires on that tick - with the
// foreground on a bystander, not the editor (the shape on
// a rig whose player window actually closes). A gone blip
// (gone one tick, back the next) likewise fires nothing,
// and a later standing reading fires on its own clock.
func TestFix190PlayerGoneFiresWhenPersisted(t *testing.T) {
	fgGone := tickIn{state: "live", alive: true, sighted: true, playerGone: true}
	c := &closer{}
	arm(t, c, 1, 0)
	if got, _ := drive(c, 1, 1000, 1, 400, fgGone); len(got) != 0 {
		t.Fatalf("fired on the first gone tick (an unpersisted census): %v", got)
	}
	got, _ := drive(c, 1, 1000+editorForegroundConfirmMs, 1, 400, fgGone)
	if len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC on the persisted gone reading, got %v", got)
	}
	if !c.fireByPlayerGone || c.fireElapsedMs != editorForegroundConfirmMs {
		t.Fatalf("the fire's facts = (elapsed %d, byPlayerGone %v), want (%d, true)", c.fireElapsedMs, c.fireByPlayerGone, editorForegroundConfirmMs)
	}
	// The blip: gone, back, gone - no fire until the second
	// standing reading completes its own persistence.
	c2 := &closer{}
	arm(t, c2, 1, 0)
	drive(c2, 1, 1000, 1, 400, fgGone)
	if got, _ := drive(c2, 1, 1400, 1, 400, fgPlayer); len(got) != 0 {
		t.Fatalf("fired as the gone blip broke: %v", got)
	}
	if got, _ := drive(c2, 1, 1800, 1, 400, fgGone); len(got) != 0 {
		t.Fatalf("fired on the fresh gone reading's first tick: %v", got)
	}
	if got, _ := drive(c2, 1, 2200, 1, 400, fgGone); len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC on the fresh gone reading's confirm, got %v", got)
	}
}

// ---- FIX191 legs: send first (the fire tick's act
// order, the cached FEC handle, the fallback). ----

// fakeFECLeaves swaps the send leaves for recorders and
// restores them after the test. toAck / allAck are the
// acks the fakes return.
func fakeFECLeaves(t *testing.T, toAck, allAck bool) (to *[]uintptr, all *[]int) {
	t.Helper()
	toCalls := &[]uintptr{}
	allCalls := &[]int{}
	wasTo, wasAll := fecSendTo, fecSendAll
	fecSendTo = func(hwnd uintptr) bool {
		*toCalls = append(*toCalls, hwnd)
		return toAck
	}
	fecSendAll = func(gamePID int) bool {
		*allCalls = append(*allCalls, gamePID)
		return allAck
	}
	t.Cleanup(func() { fecSendTo, fecSendAll = wasTo, wasAll })
	return toCalls, allCalls
}

// FIX191 leg (the order): on the fire tick the send is
// the FIRST act and the bookkeeping follows — the order
// runExitFire owns and main.go's fire branch rides. (Run
// under PVLDS_FIX191_NC=bookworkfirst this leg fails by
// name: the seam restores the bookkeeping-first order,
// and TestFix191BookworkFirstRestoresOrder pins it.)
func TestFix191SendFirstOrder(t *testing.T) {
	var order []string
	ack := runExitFire(func() bool {
		order = append(order, "send")
		return true
	}, func() {
		order = append(order, "bookwork")
	})
	if !ack {
		t.Fatal("runExitFire lost the send's ack")
	}
	if len(order) != 2 || order[0] != "send" || order[1] != "bookwork" {
		t.Fatalf("the fire tick's order = %v, want [send bookwork]", order)
	}
}

// FIX191 leg (the NC seam): PVLDS_FIX191_NC=bookworkfirst's
// in-process twin — with the seam flipped, the order is
// FIX190's exactly (bookkeeping before the send), and
// the fire tick's send is the plain enumeration send:
// the cached handle is never consulted.
func TestFix191BookworkFirstRestoresOrder(t *testing.T) {
	was := fix191BookworkFirst
	fix191BookworkFirst = true
	defer func() { fix191BookworkFirst = was }()

	var order []string
	runExitFire(func() bool {
		order = append(order, "send")
		return false
	}, func() {
		order = append(order, "bookwork")
	})
	if len(order) != 2 || order[0] != "bookwork" || order[1] != "send" {
		t.Fatalf("the NC fire tick's order = %v, want [bookwork send]", order)
	}
	toCalls, allCalls := fakeFECLeaves(t, true, true)
	if !closeAppSend(4242, 777) {
		t.Fatal("the NC send lost the enumeration ack")
	}
	if len(*toCalls) != 0 {
		t.Fatalf("the NC send consulted the cached handle: %v", *toCalls)
	}
	if len(*allCalls) != 1 || (*allCalls)[0] != 4242 {
		t.Fatalf("the NC send = %v, want the enumeration send for pid 4242", *allCalls)
	}
}

// FIX191 leg (the cached handle): with a cached target
// standing, the fire tick's send goes to THAT window —
// one message, no enumeration — and its ack is the
// send's answer.
func TestFix191CachedHandleSend(t *testing.T) {
	toCalls, allCalls := fakeFECLeaves(t, true, false)
	if !sendCloseApp(4242, 777) {
		t.Fatal("the cached send's ack was lost")
	}
	if len(*toCalls) != 1 || (*toCalls)[0] != 777 {
		t.Fatalf("the cached send went to %v, want [777]", *toCalls)
	}
	if len(*allCalls) != 0 {
		t.Fatalf("the enumeration send ran behind an acked cached send: %v", *allCalls)
	}
}

// FIX191 leg (the fallback): an empty cache takes the
// enumeration road untouched, and a cached window that
// does not ack falls back to it — the worst case is
// today's send plus the one refused message.
func TestFix191SendFallback(t *testing.T) {
	toCalls, allCalls := fakeFECLeaves(t, false, true)
	if !sendCloseApp(4242, 0) {
		t.Fatal("the empty-cache send lost the enumeration ack")
	}
	if len(*toCalls) != 0 {
		t.Fatalf("an empty cache still sent to a window: %v", *toCalls)
	}
	if len(*allCalls) != 1 {
		t.Fatalf("the empty-cache send = %v, want one enumeration send", *allCalls)
	}
	if !sendCloseApp(4242, 777) {
		t.Fatal("the fallback send lost the enumeration ack")
	}
	if len(*toCalls) != 1 || (*toCalls)[0] != 777 {
		t.Fatalf("the refused cached send went to %v, want [777]", *toCalls)
	}
	if len(*allCalls) != 2 {
		t.Fatalf("the fallback = %v enumeration sends, want 2", *allCalls)
	}
}

// FIX191 leg (the cache): the handle is the session's
// own — a zero reading never erases a standing handle,
// a fresh reading replaces it, another session reads
// nothing, and a new session's cache starts empty.
func TestFix191FECTargetCache(t *testing.T) {
	var cache fecTargetCache
	cache.note(5, 777)
	if got := cache.hwndFor(5); got != 777 {
		t.Fatalf("the cached handle = %d, want 777", got)
	}
	cache.note(5, 0)
	if got := cache.hwndFor(5); got != 777 {
		t.Fatalf("a zero reading erased the handle: %d", got)
	}
	cache.note(5, 888)
	if got := cache.hwndFor(5); got != 888 {
		t.Fatalf("the refreshed handle = %d, want 888", got)
	}
	if got := cache.hwndFor(6); got != 0 {
		t.Fatalf("another session read a handle: %d", got)
	}
	cache.note(6, 0)
	if got := cache.hwndFor(6); got != 0 {
		t.Fatalf("the new session's cache is not empty: %d", got)
	}
	cache.note(6, 999)
	if got := cache.hwndFor(5); got != 0 {
		t.Fatalf("the old session read the new session's handle: %d", got)
	}
}

// ---- FIX192 legs: keep firing (the repeat road - one
// 100ms shot into the busy editor thread is a lost shot,
// so stage 1 re-sends until the ack or the grace). ----

// fecScript is a scripted send discipline for the FIX192
// legs: the cached-window leaf answers from the script,
// one entry per send attempt (the last entry repeats),
// and the enumeration leaf never acks behind it - so an
// attempt's ack is exactly the script's entry for it,
// and n counts the attempts (one closeAppSend each).
type fecScript struct {
	acks []bool
	n    int
}

func (s *fecScript) install(t *testing.T) {
	t.Helper()
	wasTo, wasAll := fecSendTo, fecSendAll
	fecSendTo = func(uintptr) bool {
		s.n++
		i := s.n - 1
		if i >= len(s.acks) {
			i = len(s.acks) - 1
		}
		return s.acks[i]
	}
	fecSendAll = func(int) bool { return false }
	t.Cleanup(func() { fecSendTo, fecSendAll = wasTo, wasAll })
}

// tickSend ticks the closer once on a scripted live tick
// and, when the tick orders a send (the fire, a repeat,
// the never-played bound), performs it the way main.go
// does - through sendCloseApp with the session's cached
// handle - and notes the outcome back into the closer.
// Returns the action and the send's attempt number (0
// when the tick ordered no send).
func tickSend(c *closer, nowMs int64, in tickIn) (closeAction, int) {
	ws := windowState{fgIsEditor: in.fgEd, fgIsPlayer: in.fgPlayer, editorHWND: 99, playerHWND: 777}
	if in.playerGone {
		ws.playerHWND = 0
	}
	act, _ := c.tick(nowMs, 1, in.state, in.alive, in.sighted, in.runtime, ws)
	if act == closeFEC || act == closeFECRepeat || act == closeNeverPlayed {
		return act, c.noteFECResult(sendCloseApp(4242, 99))
	}
	return act, 0
}

// FIX192 leg (repeat until ack): the sends answer miss,
// miss, hit - exactly three sends go out, each noted
// with its attempt number (the numbers the per-attempt
// send lines carry), and the ack stops the repeats: the
// ticks after it are silent until the ladder's own
// escalation at the grace.
func TestFix192RepeatUntilAck(t *testing.T) {
	script := &fecScript{acks: []bool{false, false, true}}
	script.install(t)
	c := &closer{}
	arm(t, c, 1, 0)
	if act, _ := tickSend(c, 1000, fgEditor); act != closeNone {
		t.Fatalf("the suspicion tick acted: %v", act)
	}
	// The fire (attempt 1, missed), then a repeat per
	// tick: attempt 2 missed, attempt 3 acked.
	if act, att := tickSend(c, 1400, fgEditor); act != closeFEC || att != 1 {
		t.Fatalf("the fire = (%v, attempt %d), want (closeFEC, 1)", act, att)
	}
	if act, att := tickSend(c, 1800, fgEditor); act != closeFECRepeat || att != 2 {
		t.Fatalf("the first repeat = (%v, attempt %d), want (closeFECRepeat, 2)", act, att)
	}
	if act, att := tickSend(c, 2200, fgEditor); act != closeFECRepeat || att != 3 {
		t.Fatalf("the second repeat = (%v, attempt %d), want (closeFECRepeat, 3)", act, att)
	}
	if !c.fecAcked {
		t.Fatal("the third send's ack was not recorded")
	}
	// No fourth send, ever: the rest of the grace is
	// silent, and the ladder escalates at the grace as
	// it does after any ack.
	for now := int64(2600); now < 1400+fecGraceMs; now += 400 {
		if act, _ := tickSend(c, now, fgEditor); act != closeNone {
			t.Fatalf("acted after the ack at %d: %v", now, act)
		}
	}
	if script.n != 3 {
		t.Fatalf("sends = %d, want exactly 3", script.n)
	}
	if act, _ := tickSend(c, 1400+fecGraceMs, fgEditor); act != closeWMClose {
		t.Fatalf("at the grace after the ack = %v, want closeWMClose", act)
	}
	if script.n != 3 {
		t.Fatalf("the escalation sent again: %d sends", script.n)
	}
}

// FIX192 leg (first-shot ack): a fire that lands at
// once never repeats - the whole grace passes with no
// second send, and the ladder completes exactly as it
// did before the repeat road existed.
func TestFix192AckOnFirstShotNoRepeat(t *testing.T) {
	script := &fecScript{acks: []bool{true}}
	script.install(t)
	c := &closer{}
	arm(t, c, 1, 0)
	if act, _ := tickSend(c, 1000, fgEditor); act != closeNone {
		t.Fatalf("the suspicion tick acted: %v", act)
	}
	if act, att := tickSend(c, 1400, fgEditor); act != closeFEC || att != 1 {
		t.Fatalf("the fire = (%v, attempt %d), want (closeFEC, 1)", act, att)
	}
	for now := int64(1800); now < 1400+fecGraceMs; now += 400 {
		if act, _ := tickSend(c, now, fgEditor); act != closeNone {
			t.Fatalf("repeated after a first-shot ack at %d: %v", now, act)
		}
	}
	if script.n != 1 {
		t.Fatalf("sends = %d, want exactly 1", script.n)
	}
	if act, _ := tickSend(c, 1400+fecGraceMs, fgEditor); act != closeWMClose {
		t.Fatalf("at the grace = %v, want closeWMClose", act)
	}
	if act, _ := tickSend(c, 1400+fecGraceMs+closeGiveUpMs, fgEditor); act != closeGiveUp {
		t.Fatalf("at the give-up = %v, want closeGiveUp", act)
	}
	if script.n != 1 {
		t.Fatalf("the ladder sent again: %d sends", script.n)
	}
}

// FIX192 leg (no ack, and the grace's clock): with no
// ack ever, the repeats run on every tick up to the
// fecGraceMs boundary and stop there - and the boundary
// is measured from the FIRST send (the fire at 1400),
// not from any repeat: the WM_CLOSE lands at
// fire+fecGraceMs, though the last repeat went out one
// tick before it.
func TestFix192RepeatsUntilGraceFromFirstSend(t *testing.T) {
	script := &fecScript{acks: []bool{false}}
	script.install(t)
	c := &closer{}
	arm(t, c, 1, 0)
	if act, _ := tickSend(c, 1000, fgEditor); act != closeNone {
		t.Fatalf("the suspicion tick acted: %v", act)
	}
	if act, att := tickSend(c, 1400, fgEditor); act != closeFEC || att != 1 {
		t.Fatalf("the fire = (%v, attempt %d), want (closeFEC, 1)", act, att)
	}
	// Repeats at +400 .. +3600 (attempts 2..10).
	for i, now := 2, int64(1800); now < 1400+fecGraceMs; i, now = i+1, now+400 {
		if act, att := tickSend(c, now, fgEditor); act != closeFECRepeat || att != i {
			t.Fatalf("the repeat at %d = (%v, attempt %d), want (closeFECRepeat, %d)", now, act, att, i)
		}
	}
	if script.n != 10 {
		t.Fatalf("sends inside the grace = %d, want 10 (the fire + 9 repeats)", script.n)
	}
	// The boundary tick: no eleventh send - the ladder
	// advances instead, on the first send's clock.
	if act, att := tickSend(c, 1400+fecGraceMs, fgEditor); act != closeWMClose || att != 0 {
		t.Fatalf("at the boundary = (%v, attempt %d), want (closeWMClose, 0)", act, att)
	}
	if script.n != 10 {
		t.Fatalf("a send escaped past the boundary: %d", script.n)
	}
}

// FIX192 leg (the pause does not starve the repeat):
// with the fire missed, the foreground LEAVES the
// editor - the player retakes it, then a bystander
// holds it - and the repeats still fire on those
// ticks. The ladder's pause is untouched by this: it
// governs the escalation stages, and once the ack
// lands the away ticks go silent again.
func TestFix192RepeatFiresOffEditor(t *testing.T) {
	script := &fecScript{acks: []bool{false, false, true}}
	script.install(t)
	c := &closer{}
	arm(t, c, 1, 0)
	if act, _ := tickSend(c, 1000, fgEditor); act != closeNone {
		t.Fatalf("the suspicion tick acted: %v", act)
	}
	if act, att := tickSend(c, 1400, fgEditor); act != closeFEC || att != 1 {
		t.Fatalf("the fire = (%v, attempt %d), want (closeFEC, 1)", act, att)
	}
	// The player retakes the foreground: the ladder
	// would pause here - the repeat does not.
	if act, att := tickSend(c, 1800, fgPlayer); act != closeFECRepeat || att != 2 {
		t.Fatalf("the repeat on the player tick = (%v, attempt %d), want (closeFECRepeat, 2)", act, att)
	}
	// A bystander foreground (neither editor nor
	// player): the repeat fires there too, and lands.
	fgOther := tickIn{state: "live", alive: true, sighted: true}
	if act, att := tickSend(c, 2200, fgOther); act != closeFECRepeat || att != 3 {
		t.Fatalf("the repeat on the bystander tick = (%v, attempt %d), want (closeFECRepeat, 3)", act, att)
	}
	// Acked: the away ticks are silent again - no
	// repeat, and no escalation off the editor either.
	if act, _ := tickSend(c, 2600, fgPlayer); act != closeNone {
		t.Fatalf("acted on the away tick after the ack: %v", act)
	}
	if script.n != 3 {
		t.Fatalf("sends = %d, want exactly 3", script.n)
	}
}

// FIX192 leg (the NC seam): PVLDS_FIX192_NC=singleshot's
// in-process twin - with the seam flipped, the fire is
// a single shot again: no repeat on any tick, editor
// or away, and the ladder advances on that one send's
// grace exactly as FIX191 left it. (Run under the env
// seam, the repeat legs above fail by name and this
// one passes.)
func TestFix192SingleShotRestoresOneSend(t *testing.T) {
	was := fix192SingleShot
	fix192SingleShot = true
	defer func() { fix192SingleShot = was }()

	script := &fecScript{acks: []bool{false}}
	script.install(t)
	c := &closer{}
	arm(t, c, 1, 0)
	if act, _ := tickSend(c, 1000, fgEditor); act != closeNone {
		t.Fatalf("the suspicion tick acted: %v", act)
	}
	if act, att := tickSend(c, 1400, fgEditor); act != closeFEC || att != 1 {
		t.Fatalf("the fire = (%v, attempt %d), want (closeFEC, 1)", act, att)
	}
	// The whole grace, on editor and away ticks alike:
	// silence - the single shot stands alone.
	for now := int64(1800); now < 1400+fecGraceMs; now += 400 {
		if act, _ := tickSend(c, now, fgEditor); act != closeNone {
			t.Fatalf("repeated under NC at %d: %v", now, act)
		}
		if act, _ := tickSend(c, now+200, fgPlayer); act != closeNone {
			t.Fatalf("repeated under NC on the away tick at %d: %v", now+200, act)
		}
	}
	if script.n != 1 {
		t.Fatalf("sends under NC = %d, want exactly 1", script.n)
	}
	if act, _ := tickSend(c, 1400+fecGraceMs, fgEditor); act != closeWMClose {
		t.Fatalf("at the grace under NC = %v, want closeWMClose", act)
	}
}

// FIX190 leg (the NC seam): PVLDS_FIX190_NC=lateclose's
// in-process twin - with the seam flipped, the judgement
// is the pre-FIX190 one exactly: no fire at the confirm,
// the fire at the 1200ms sustain, and no player-gone road
// at all (a standing gone reading, however long, fires
// nothing; the session still closes on the editor road's
// old timing afterwards).
func TestFix190LateCloseRestoresSustain(t *testing.T) {
	was := fix190LateClose
	fix190LateClose = true
	defer func() { fix190LateClose = was }()

	c := &closer{}
	arm(t, c, 1, 0)
	// Editor ticks at the real cadence: nothing at the
	// confirm (400), nothing at 800, the fire at the
	// sustain (1200).
	if got, _ := drive(c, 1, 1000, 3, 400, fgEditor); len(got) != 0 {
		t.Fatalf("fired before the sustain under NC: %v", got)
	}
	got, _ := drive(c, 1, 1000+editorForegroundSustainMs, 1, 400, fgEditor)
	if len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC at the sustain under NC, got %v", got)
	}
	if c.fireByPlayerGone {
		t.Fatalf("the NC fire came by the player-gone road")
	}
	// The player-gone road is stood down: a long standing
	// reading fires nothing...
	c2 := &closer{}
	arm(t, c2, 1, 0)
	fgGone := tickIn{state: "live", alive: true, sighted: true, playerGone: true}
	if got, _ := drive(c2, 1, 1000, 5, 400, fgGone); len(got) != 0 {
		t.Fatalf("the player-gone road fired under NC: %v", got)
	}
	// ...and the editor road still closes the session on
	// the old timing.
	if got, _ := drive(c2, 1, 3000, 3, 400, fgEditor); len(got) != 0 {
		t.Fatalf("fired before the sustain under NC (second session): %v", got)
	}
	if got, _ := drive(c2, 1, 3000+editorForegroundSustainMs, 1, 400, fgEditor); len(got) != 1 || got[0] != closeFEC {
		t.Fatalf("expected FEC at the sustain under NC (second session), got %v", got)
	}
}
