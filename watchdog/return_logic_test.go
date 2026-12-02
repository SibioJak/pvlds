package main

import "testing"

// FIX166: the return-signal decision's legs. The law has
// three conjuncts (return_logic.go); each leg below drops
// exactly one and must answer no, and the standing roads
// (relaunch on death, mark-failed in loading, log-only
// give-up) keep every session the decision refuses.
func TestDecideReturnSignal(t *testing.T) {
	cases := []struct {
		name          string
		state         string
		holdResident  bool
		launcherAlive bool
		want          bool
	}{
		{"live + holding + resident alive: signal", "live", true, true, true},
		{"dial off: the standing relaunch road", "live", false, true, false},
		{"resident gone (closed or crashed): relaunch as today", "live", true, false, false},
		{"loading death is the resident's own failure: never signalled", "loading", true, true, false},
		{"an already-consumed session is not re-signalled", "returned", true, true, false},
		{"idle: no session, no signal", "idle", true, true, false},
		{"failed: terminal already", "failed", true, true, false},
	}
	for _, tc := range cases {
		if got := decideReturnSignal(tc.state, tc.holdResident, tc.launcherAlive); got != tc.want {
			t.Errorf("%s: decideReturnSignal(%q, %v, %v) = %v, want %v",
				tc.name, tc.state, tc.holdResident, tc.launcherAlive, got, tc.want)
		}
		// FIX167: the refusal exists exactly when the
		// decision refuses — the two can never drift.
		if refusal := returnRefusal(tc.state, tc.holdResident, tc.launcherAlive); (refusal == "") != tc.want {
			t.Errorf("%s: returnRefusal(%q, %v, %v) = %q, want empty=%v",
				tc.name, tc.state, tc.holdResident, tc.launcherAlive, refusal, tc.want)
		}
	}
}

// FIX167: the refusal names the FIRST refusing conjunct in
// the decision's order — the field case (session 496) was
// the dial's, and the line that names it is the whole fix.
func TestReturnRefusalNames(t *testing.T) {
	cases := []struct {
		name          string
		state         string
		holdResident  bool
		launcherAlive bool
		want          string
	}{
		{"signals: no refusal", "live", true, true, ""},
		{"the field case: the dial stood off", "live", false, false, "the stay-in-VR dial is off in the contract"},
		{"dial off, resident standing: still the dial", "live", false, true, "the stay-in-VR dial is off in the contract"},
		{"resident gone under an on dial", "live", true, false, "the launcher is not standing"},
		{"state outranks the dial", "loading", false, false, "session state is \"loading\", not \"live\""},
		{"consumed session: the state names itself", "returned", true, true, "session state is \"returned\", not \"live\""},
	}
	for _, tc := range cases {
		if got := returnRefusal(tc.state, tc.holdResident, tc.launcherAlive); got != tc.want {
			t.Errorf("%s: returnRefusal(%q, %v, %v) = %q, want %q",
				tc.name, tc.state, tc.holdResident, tc.launcherAlive, got, tc.want)
		}
	}
}
