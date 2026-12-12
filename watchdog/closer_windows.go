//go:build windows

package main

// Session-close duty: the Windows message-sending leaves. The
// decision of WHEN to close lives in closer.go (shared, tested on
// Linux); this file only delivers the two orderly requests, in the
// design's preference order. Neither is a process kill.

import (
	"sync"
	"syscall"
	"unsafe"
)

const (
	wmCloseMsg       = 0x0010 // WM_CLOSE
	smtoAbortIfHung  = 0x0002 // SMTO_ABORTIFHUNG
	fecCloseAppParam = 2      // PinSim::FrontEndControls sub-command CLOSE_APP
	fecTimeoutMs     = 100    // per-window reply timeout (PinballY uses 50)
)

var (
	fecMsgID  uintptr
	fecMsgOne sync.Once
)

// closeSendMu serializes the close sends: two duties can order a
// close in the same session (the window-state closer from the main
// loop, hold-to-exit from its watch goroutine), and the send path
// below works through shared enumeration scratch. The sends are
// idempotent requests to a process that is closing anyway, so
// serializing - not suppressing - duplicates is the right shape.
var closeSendMu sync.Mutex

// frontEndControlsMsgID resolves the session-wide registered
// message id for "PinSim::FrontEndControls" (the published
// protocol's name; RegisterWindowMessage is how senders and
// receivers agree on the id).
func frontEndControlsMsgID() uintptr {
	fecMsgOne.Do(func() {
		name, err := syscall.UTF16PtrFromString("PinSim::FrontEndControls")
		if err != nil {
			return
		}
		id, _, _ := procRegisterWindowMsgW.Call(uintptr(unsafe.Pointer(name)))
		fecMsgID = id
	})
	return fecMsgID
}

var (
	enumAllCollect   []uintptr
	enumAllTargetPID uint32
)

func enumAllCallback(hwnd uintptr, _ uintptr) uintptr {
	var pid uint32
	procGetWindowThreadProcID.Call(hwnd, uintptr(unsafe.Pointer(&pid)))
	if pid == enumAllTargetPID {
		enumAllCollect = append(enumAllCollect, hwnd)
	}
	return 1
}

var enumAllProc = syscall.NewCallback(enumAllCallback)

// allTopWindows lists every top-level window of the process,
// visible or not. Two consumers: the FrontEndControls handler
// may sit on a window the visible-only enumeration (herding's)
// skips, and the sighting/closer window facts enumerate through
// it because the headset-bound player window has no desktop
// visibility (see herd_windows.go's enumerateGameWindows).
func allTopWindows(gamePID int) []uintptr {
	enumAllCollect = enumAllCollect[:0]
	enumAllTargetPID = uint32(gamePID)
	procEnumWindows.Call(enumAllProc, 0)
	out := make([]uintptr, len(enumAllCollect))
	copy(out, enumAllCollect)
	return out
}

// sendFECToWindow delivers the CLOSE_APP request to one
// window and reports its acknowledgement (a reply of 1:
// the application accepts and will close).
func sendFECToWindow(hwnd uintptr, msg uintptr) bool {
	var result uintptr
	r, _, _ := procSendMessageTimeoutW.Call(hwnd, msg,
		fecCloseAppParam, 0, smtoAbortIfHung, fecTimeoutMs,
		uintptr(unsafe.Pointer(&result)))
	return r != 0 && result == 1
}

// sendFrontEndControlsClose asks the game process to close itself
// via the PinSim::FrontEndControls protocol: the registered message
// with wParam CLOSE_APP (2), sent to each of the process's windows
// until one acknowledges. Per the protocol (PinballY's
// Application.cpp is the reference sender), a reply of 1 means the
// application accepts and will close. Returns true if any window
// acknowledged.
func sendFrontEndControlsClose(gamePID int) bool {
	closeSendMu.Lock()
	defer closeSendMu.Unlock()
	msg := frontEndControlsMsgID()
	if msg == 0 || gamePID <= 0 {
		return false
	}
	for _, hwnd := range allTopWindows(gamePID) {
		if sendFECToWindow(hwnd, msg) {
			return true
		}
	}
	return false
}

// sendFrontEndControlsCloseTo is FIX191's cached-handle
// send: the same request to the ONE window the session's
// snapshots resolved as the editor frame (closer.go's
// fecTargetCache) — no enumeration on the fire tick.
// Returns the window's acknowledgement; any non-ack is
// the caller's cue to fall back to the enumeration send.
func sendFrontEndControlsCloseTo(hwnd uintptr) bool {
	closeSendMu.Lock()
	defer closeSendMu.Unlock()
	msg := frontEndControlsMsgID()
	if msg == 0 || hwnd == 0 {
		return false
	}
	return sendFECToWindow(hwnd, msg)
}

// sendEditorClose posts WM_CLOSE to the editor main window - the
// "click the X" request. VP's editor runs its ordinary shutdown
// for it (and refuses it while a player is open: WinEditor::
// OnClose in the vpinball source). PostMessage, not SendMessage:
// the watchdog never blocks on another process's window.
func sendEditorClose(editorHWND uintptr) bool {
	closeSendMu.Lock()
	defer closeSendMu.Unlock()
	if editorHWND == 0 {
		return false
	}
	r, _, _ := procPostMessageW.Call(editorHWND, wmCloseMsg, 0, 0)
	return r != 0
}
