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
	}
}
