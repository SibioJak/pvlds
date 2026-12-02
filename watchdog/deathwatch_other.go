//go:build !windows && !linux

package main

import "errors"

// FIX170: no death-watch leaf off Windows/Linux — the
// open fails, and the main loop's once-per-session line
// says the manner of death will not be recorded. The
// recorder and its readings (deathwatch.go) are
// platform-free and unit-tested on Linux.

func openLauncherHandle(_ int) (launcherExitHandle, error) {
	return nil, errors.New("openLauncherHandle: unsupported platform")
}
