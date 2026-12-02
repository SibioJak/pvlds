package main

import (
	"errors"
	"syscall"
	"unsafe"
)

// FIX170: the Windows death-watch leaf — the field's
// code reader. The handle is opened with
// PROCESS_QUERY_LIMITED_INFORMATION (proc_windows.go's
// constant), which is all GetExitCodeProcess asks for,
// and held for the session's life: the code is read
// through it after the death, which is the whole design
// (a process opened after it died cannot be asked).
// STILL_ACTIVE (259) is the living reading; a process
// that genuinely exits WITH code 259 reads as alive —
// the standing ambiguity of this API, accepted: such a
// death would be found by the snapshot roads as today
// and simply go unrecorded.

var procGetExitCodeProcess = kernel32.NewProc("GetExitCodeProcess")

const stillActive = 259

type launcherHandle struct {
	h syscall.Handle
}

func openLauncherHandle(pid int) (launcherExitHandle, error) {
	if pid <= 0 {
		return nil, errors.New("openLauncherHandle: no pid")
	}
	h, err := syscall.OpenProcess(processQueryLimitedInformation, false, uint32(pid))
	if err != nil {
		return nil, err
	}
	return &launcherHandle{h: h}, nil
}

func (l *launcherHandle) poll() (bool, uint32, bool) {
	var code uint32
	r, _, _ := procGetExitCodeProcess.Call(uintptr(l.h), uintptr(unsafe.Pointer(&code)))
	if r == 0 {
		// The read itself failed: report alive rather
		// than invent a death. A valid held handle does
		// not fail this call in practice.
		return false, 0, false
	}
	if code == stillActive {
		return false, 0, false
	}
	return true, code, true
}

func (l *launcherHandle) close() {
	syscall.CloseHandle(l.h)
}
