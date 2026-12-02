package main

import (
	"syscall"
	"testing"
)

// FIX170 test leaf (Windows): the external terminate.
// The dummy is ended by TerminateProcess with a
// distinctive code — the manner must come back wearing
// exactly that code, through the child handle and the
// production leaf alike (both read the same process
// state the field's death will leave).

const dummyTerminateCode = 0xDEAD

func killDummy(t *testing.T, pid int) {
	t.Helper()
	h, err := syscall.OpenProcess(processTerminate, false, uint32(pid))
	if err != nil {
		t.Fatalf("killDummy: OpenProcess: %v", err)
	}
	defer syscall.CloseHandle(h)
	r, _, callErr := procTerminateProcess.Call(uintptr(h), dummyTerminateCode)
	if r == 0 {
		t.Fatalf("killDummy: TerminateProcess: %v", callErr)
	}
}

func assertTerminateReading(t *testing.T, d *launcherDeath) {
	t.Helper()
	if !d.hasCode || d.code != dummyTerminateCode {
		t.Errorf("terminate recorded code=0x%08X hasCode=%v, want the terminator's 0x%08X", d.code, d.hasCode, dummyTerminateCode)
	}
}

func assertLeafReading(t *testing.T, code uint32, hasCode bool) {
	t.Helper()
	if !hasCode || code != dummyTerminateCode {
		t.Errorf("production leaf read code=0x%08X hasCode=%v, want 0x%08X/readable", code, hasCode, dummyTerminateCode)
	}
}
