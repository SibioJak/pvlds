package main

import (
	"syscall"
	"testing"
)

// FIX170 test leaf (Linux): the external terminate. The
// dummy is ended by SIGKILL — a signal death carries no
// exit code on Linux, and the honest record is exactly
// that: death detected, code unreadable. (The field runs
// the Windows leaf, where a terminate leaves its code.)

func killDummy(t *testing.T, pid int) {
	t.Helper()
	if err := syscall.Kill(pid, syscall.SIGKILL); err != nil {
		t.Fatalf("killDummy: SIGKILL: %v", err)
	}
}

func assertTerminateReading(t *testing.T, d *launcherDeath) {
	t.Helper()
	if d.hasCode {
		t.Errorf("a signal death recorded a code (0x%08X); on Linux it must read unreadable", d.code)
	}
}

func assertLeafReading(t *testing.T, code uint32, hasCode bool) {
	t.Helper()
	if hasCode {
		t.Errorf("the pidfd leaf read a code (0x%08X); on Linux a stranger's code is unreadable by design", code)
	}
}
