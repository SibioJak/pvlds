package main

import (
	"errors"
	"syscall"
	"unsafe"
)

// FIX170: the Linux death-watch leaf (the bench twin).
// A pidfd is the honest handle here: opened on the live
// pid, it refers to THAT process forever, so the death
// it reports can never be a recycled pid's. The death is
// pollable; the exit CODE is not readable — on Linux a
// dead process's exit status belongs to its parent
// alone, and the launcher is not this process's child —
// so poll reports hasCode=false and the record says the
// code could not be read. The field's code reader is the
// Windows leaf; this one proves the recorder's plumbing
// on the bench and keeps the twin's behaviour honest.
//
// Pure stdlib (the watchdog builds with no modules
// beyond the standard library), so poll(2) is a raw
// syscall with a hand-laid pollfd. The syscall numbers
// are amd64's — the only architecture this twin runs on.

const (
	sysPidfdOpen = 434 // pidfd_open
	sysPoll      = 7   // poll
	pollIn       = 0x1 // POLLIN: the pidfd reads readable at the process's death
)

type pollFd struct {
	fd      int32
	events  int16
	revents int16
}

type launcherHandle struct {
	fd int
}

func openLauncherHandle(pid int) (launcherExitHandle, error) {
	if pid <= 0 {
		return nil, errors.New("openLauncherHandle: no pid")
	}
	r, _, errno := syscall.RawSyscall(sysPidfdOpen, uintptr(pid), 0, 0)
	if errno != 0 {
		return nil, errno
	}
	return &launcherHandle{fd: int(r)}, nil
}

func (l *launcherHandle) poll() (bool, uint32, bool) {
	pfd := pollFd{fd: int32(l.fd), events: pollIn}
	r, _, errno := syscall.RawSyscall(sysPoll, uintptr(unsafe.Pointer(&pfd)), 1, 0)
	if errno != 0 || r == 0 {
		return false, 0, false
	}
	if pfd.revents&pollIn != 0 {
		return true, 0, false
	}
	return false, 0, false
}

func (l *launcherHandle) close() {
	syscall.Close(l.fd)
}
