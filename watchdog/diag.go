package main

// pvlds_diag.txt (FIX151): the field diagnostic seam's
// second life. FIX145 introduced the file (spawn and herd
// seams) and FIX148 removed its readers when the spawn
// shape settled; FIX151 brings back exactly one key:
//
//	herd=off   for the session, the whole focus family
//	           stands down - no focus herding, no
//	           activation cycle, no focus sequence, no
//	           focus guard. Sightings, supervision, exit
//	           detection and the closer are untouched.
//
// FIX174 adds the second key:
//
//	bridge=off the VR bridge stands down - at run start
//	           no pvlds_bridge.exe is spawned, and no
//	           session requests a hold: the exit order
//	           is exactly 1.1.58's. Read at run start
//	           (the spawn decision) and latched per
//	           session like herd (the hold decision), so
//	           a file dropped in mid-run arms the NEXT
//	           session, never a half-changed one.
//
// FIX175 adds the bridge's three mode keys, each of
// which restores one piece of 1.1.59 behaviour:
//
//	bridge=lazy    the bridge spawns WITHOUT --warm -
//	               its OpenXR instance is created at
//	               the first hold, as in 1.1.59. Read
//	               at run start (the spawn decision).
//	bridge=confirm no suspicion stage: the exit hold
//	               is requested only on the detector's
//	               confirmed fire, as in 1.1.59.
//	               Latched per session like bridge=off.
//	bridge=noload  no load stand: no bridge hold is
//	               requested at a session's launch
//	               (FIX178; in FIX175 this key gated
//	               the settle-time load cover).
//	               Latched per session like bridge=off.
//
// FIX180 adds a fourth mode key:
//
//	bridge=noart   the bridge card stands plain dark:
//	               every hold request writes an empty
//	               bridge_card_path, so the launched
//	               game's art (the contract's
//	               game_card_art_path) is never copied
//	               onto the card. No other bridge
//	               behaviour changes — holds, stands,
//	               recycling and the seams all stand.
//	               Latched per session like bridge=off.
//
// bridge=off dominates the modes (no spawn, no holds
// of any kind); the modes combine freely otherwise.
//
// (FIX152's spawn_delay_sec key stood here in
// 1.1.37–1.1.39: the cold spawn's settle delay. FIX155
// removed the cold spawn, and the key died with it -
// a diag file still carrying it is parsed past, like
// any unknown key.)
//
// The file lives beside the contract (the app data dir -
// the place the FIX145 protocol used and the place the
// FIX151 field protocol puts it). An absent file is the
// default: today's behaviour exactly. The state is read
// fresh at each session's first tick and latched for
// that session, so a file dropped in mid-run arms the
// NEXT session, never a half-changed one. A file that is
// present but unreadable or malformed changes nothing:
// a corrupt diag must never change behaviour.

import (
	"os"
	"path/filepath"
	"strings"
)

// diagState is what one read of pvlds_diag.txt decided.
type diagState struct {
	present       bool // the file was there (its contents may still be junk)
	herdOff       bool // it carries herd=off
	bridgeOff     bool // FIX174: it carries bridge=off
	bridgeLazy    bool // FIX175: it carries bridge=lazy (spawn without --warm)
	bridgeConfirm bool // FIX175: it carries bridge=confirm (no suspicion stage)
	bridgeNoload  bool // FIX175: it carries bridge=noload (no load stand, FIX178)
	bridgeNoart   bool // FIX180: it carries bridge=noart (the card stands plain dark)
}

// readDiag reads and parses the diag file in dir.
func readDiag(dir string) diagState {
	data, err := os.ReadFile(filepath.Join(dir, "pvlds_diag.txt"))
	if err != nil {
		return diagState{}
	}
	st := diagState{present: true}
	for _, line := range strings.Split(string(data), "\n") {
		k, v, ok := parseDiagLine(line)
		if !ok {
			continue
		}
		if k == "herd" && v == "off" {
			st.herdOff = true
		}
		if k == "bridge" && v == "off" {
			st.bridgeOff = true
		}
		if k == "bridge" && v == "lazy" {
			st.bridgeLazy = true
		}
		if k == "bridge" && v == "confirm" {
			st.bridgeConfirm = true
		}
		if k == "bridge" && v == "noload" {
			st.bridgeNoload = true
		}
		if k == "bridge" && v == "noart" {
			st.bridgeNoart = true
		}
	}
	return st
}

// parseDiagLine splits one "key=value" line, tolerating
// whitespace, case, and # comments (whole-line and
// trailing). Anything malformed is not a setting.
func parseDiagLine(line string) (string, string, bool) {
	if i := strings.Index(line, "#"); i >= 0 {
		line = line[:i]
	}
	line = strings.TrimSpace(line)
	i := strings.Index(line, "=")
	if i < 0 {
		return "", "", false
	}
	k := strings.ToLower(strings.TrimSpace(line[:i]))
	v := strings.ToLower(strings.TrimSpace(line[i+1:]))
	if k == "" || v == "" {
		return "", "", false
	}
	return k, v, true
}
