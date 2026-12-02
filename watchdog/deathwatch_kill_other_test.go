//go:build !windows && !linux

package main

import (
	"os"
	"testing"
)

// FIX170 test leaf (other platforms): the dummy is
// killed through os.Process; a signal death carries no
// exit code, as on Linux.

func killDummy(t *testing.T, pid int) {
	t.Helper()
	p, err := os.FindProcess(pid)
	if err != nil {
		t.Fatalf("killDummy: FindProcess: %v", err)
	}
	if err := p.Kill(); err != nil {
		t.Fatalf("killDummy: Kill: %v", err)
	}
}

func assertTerminateReading(t *testing.T, d *launcherDeath) {
	t.Helper()
	if d.hasCode {
		t.Errorf("a signal death recorded a code (0x%08X); want unreadable", d.code)
	}
}

func assertLeafReading(t *testing.T, code uint32, hasCode bool) {
	t.Helper()
	if hasCode {
		t.Errorf("leaf read a code (0x%08X); want unreadable", code)
	}
}
