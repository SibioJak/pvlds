package main

import (
	"fmt"
	"time"
)

// FIX166: the return signal — the stay-in-VR hold's watchdog
// half. With the hold_resident dial ON the launcher never
// exits at the hand-off: it stays resident in its room for
// the whole session, frozen on its launch state. When the
// session ends, somebody has to tell it — and the contract
// it already shares with this process is the channel (no
// new one was built). The watchdog stamps
// return_signalled_unix and consumes the session (state
// "returned", game pid cleared — the relaunch road's own
// consume shape) in one merged write; the resident polls
// the stamp for its session and resumes the room in place.
//
// The decision law (decideReturnSignal) has exactly three
// conjuncts, each load-bearing:
//   - state "live": a "loading" session's death is the
//     resident launcher's own failure to show (the death
//     path's standing branch marks it "failed" and never
//     signals or relaunches); only a handed-off session
//     has a return to signal.
//   - holdResident: the contract's mirror of the config
//     dial, stamped by the launcher at check-in / launch.
//     Off (or absent — an older launcher's contract) the
//     session ends the way it always has: the death path
//     relaunches a fresh launcher.
//   - launcherAlive: the resident must actually be there
//     to receive the signal. A launcher closed or crashed
//     during play gets the standing road — the relaunch —
//     exactly as today.
//
// The signal fires on TWO session-end judgements, and the
// distinction is the brief's section 7:
//   - the game process died (the death path in main.go) —
//     the ordinary road, most of all the closer's success:
//     the closer asks VPX to close, VPX dies, the return
//     is signalled;
//   - the closer's ladder GAVE UP (the closeGiveUp action
//     in main.go): the closer judged the table exit landed
//     in the editor, asked orderly twice, and leaves VPX
//     alone — the process still stands, but the SESSION
//     is over by the only judgement that ever decides it.
//     A holding launcher resumes on that judgement, not on
//     the editor closing; without this road a player whose
//     VPX refuses to close is stranded in the editor with
//     the room frozen behind a session that never "ends".
//     The session is consumed either way: a table
//     re-entered from that editor afterwards is unwatched
//     (no exit detection, no second signal) — the room is
//     already back, which is the player's landing in both
//     worlds, and the alternative strands the player the
//     road exists for.
//
// The closer's judgements themselves (FIX153's play-latch
// law, the editor sustain, the ladder's timing) are NOT
// inputs this file touches: the signal rides the actions
// the closer already returns and the death the main loop
// already sees.

// decideReturnSignal is the whole law above, pure so the
// watchdog's tests can hold it: a holding session whose
// launcher stands gets the signal; anything else gets the
// standing roads.
func decideReturnSignal(sessionState string, holdResident bool, launcherAlive bool) bool {
	return sessionState == "live" && holdResident && launcherAlive
}

// returnRefusal names the FIRST conjunct that refused the
// signal (FIX167), in the decision's own order — or ""
// when the decision fires. It exists because the field
// failure that named this round was SILENT: session 496
// (2026-12-02) ended on the plain relaunch line, a line
// identical for "dial off", "resident dead", and "not
// live", and two logs had to be dug through to learn the
// dial stood off in the contract. The death path and the
// closer's give-up site both log the refusal this returns
// whenever a live session's end is not signalled, so the
// next field log convicts its own gate in one line. Pure,
// like the decision it explains; the tests hold the pair
// together (a refusal exists exactly when the decision
// refuses).
func returnRefusal(sessionState string, holdResident bool, launcherAlive bool) string {
	switch {
	case sessionState != "live":
		return fmt.Sprintf("session state is %q, not \"live\"", sessionState)
	case !holdResident:
		return "the stay-in-VR dial is off in the contract"
	case !launcherAlive:
		return "the launcher is not standing"
	}
	return ""
}

// signalReturn consumes the standing session and stamps
// the return for its resident launcher, in one merged
// write (the relaunch road's consume shape: state
// "returned", game pid cleared). The session/state guard
// inside the merge keeps a stale tick from consuming a
// NEWER session the launcher armed in the meantime.
func signalReturn(c *Contract, road string) {
	logf("watchdog: session %d: return signalled to the resident launcher (%s) - no relaunch; the room resumes in place", c.SessionID, road)
	writeContractMerged(func(mc *Contract) {
		if mc.SessionID == c.SessionID && mc.SessionState == "live" {
			mc.ReturnSignalledUnix = time.Now().Unix()
			mc.SessionState = "returned"
			mc.GamePID = 0
		}
	})
}
