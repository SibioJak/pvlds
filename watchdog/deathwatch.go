package main

import (
	"fmt"
	"os/exec"
	"sync"
)

// FIX170: the launcher death watch — the manner-of-death
// recorder for the stay-in-VR hold's silent resident death
// (sessions 496/502/503/504: the resident dies ~2 s after
// the settle, its own logs cut clean, no CrashDumps entry
// on a machine where dumps demonstrably get written).
// Three manners of death were live suspects and nobody
// had recorded which one it is: a clean quit, a native
// crash, and an external kill leave DIFFERENT exit codes,
// and the watchdog — already standing over the launcher
// pid every guard tick — is the one witness positioned to
// read the code. An exit code can only be read through a
// handle opened while the process still lives, so the
// watch opens its handle at the session's start and
// holds it for the session's life.
//
// The watch is a witness, not a gate: decideReturnSignal
// and launcherAlive (return_logic.go, main.go) are
// untouched, and the return decision at the game's death
// reads exactly as before. What changes is the record:
// the first tick that finds the launcher dead latches the
// death here and the main loop logs it in plain words;
// FIX167's refusal lines then cite the record, so "the
// launcher is not standing" gains its footnote — when it
// died, and with what code.
//
// The launcher's half of the instrument is the quit
// confession (ui/main.gd): every orderly road out writes
// "quitting: <road>" to the XR witness before it goes.
// The pair reads: confession + code 0 = an orderly quit
// by the named road; silence + a native code = a crash
// no road confesses; silence with not even the tree-exit
// backstop line = the process never began exiting — an
// external kill, whose code stands below.

// launcherExitHandle is one held handle on the launcher
// process, opened while it lives. poll reports whether
// the process has ended, and if so its exit code — or
// hasCode=false where the platform can detect the death
// but cannot read a stranger's code (Linux: the exit
// status belongs to the parent alone). The leaves are
// deathwatch_windows.go (the field's code reader),
// deathwatch_linux.go (pidfd) and deathwatch_other.go.
type launcherExitHandle interface {
	poll() (dead bool, code uint32, hasCode bool)
	close()
}

// launcherDeath is one recorded manner of death: when the
// watch found it, where that sits against the session's
// settle, and the code it left.
type launcherDeath struct {
	sessionID  int
	pid        int
	diedMs     int64 // the tick that found it (the log line's own clock is this moment, to the second)
	settleMs   int64 // the first tick the session state read "live" (the launcher stamps it live at its settle); 0 = never observed
	phase      string
	code       uint32
	hasCode    bool
}

// spanText phrases the death against the settle — the
// field deaths sit ~2 s after it, and the phrase is the
// hunt's x-axis.
func (d *launcherDeath) spanText() string {
	switch {
	case d.settleMs > 0:
		return fmt.Sprintf("%.1fs after the settle", float64(d.diedMs-d.settleMs)/1000)
	case d.phase == "live":
		return "after the settle (this watchdog did not observe the settle itself)"
	default:
		return "during the load, before the settle"
	}
}

// line is the watchdog log's death line (logf adds the
// timestamp): plain words, the span, the code's reading.
func (d *launcherDeath) line() string {
	return fmt.Sprintf("the launcher died, %s - %s", d.spanText(), describeExit(d.code, d.hasCode))
}

// citation is the refusal line's footnote form: the same
// facts, compressed to a clause.
func (d *launcherDeath) citation() string {
	if d.hasCode {
		return fmt.Sprintf("the launcher died %s with exit code 0x%08X", d.spanText(), d.code)
	}
	return fmt.Sprintf("the launcher died %s; its exit code could not be read", d.spanText())
}

// describeExit renders an exit code with its standing
// reading: 0 is a clean, orderly quit; a 0xC000xxxx code
// is a native fault, named by number (and by name for the
// ones a field log is likely to meet); anything else is
// printed as-is — no reading is invented for it.
func describeExit(code uint32, hasCode bool) string {
	if !hasCode {
		return "the exit code could not be read (the death was detected; the code was not)"
	}
	return describeExitCode(code)
}

func describeExitCode(code uint32) string {
	if code == 0 {
		return "exit code 0 - a clean, orderly quit"
	}
	if name, ok := ntstatusNames[code]; ok {
		return fmt.Sprintf("exit code 0x%08X - a native fault (%s)", code, name)
	}
	if code&0xF0000000 == 0xC0000000 {
		return fmt.Sprintf("exit code 0x%08X - a native fault (NTSTATUS 0x%08X)", code, code)
	}
	return fmt.Sprintf("exit code %d (0x%08X) - printed as-is; no standing reading", code, code)
}

// ntstatusNames: the native fault codes a field log is
// likely to meet, named beside their numbers.
var ntstatusNames = map[uint32]string{
	0xC0000005: "STATUS_ACCESS_VIOLATION",
	0xC000001D: "STATUS_ILLEGAL_INSTRUCTION",
	0xC0000094: "STATUS_INTEGER_DIVIDE_BY_ZERO",
	0xC0000095: "STATUS_INTEGER_OVERFLOW",
	0xC00000FD: "STATUS_STACK_OVERFLOW",
	0xC0000374: "STATUS_HEAP_CORRUPTION",
	0xC0000409: "STATUS_STACK_BUFFER_OVERRUN",
}

// deathWatch is the recorder proper: one session, one
// pid, one held handle. The main loop feeds it the
// contract's session state every guard tick; observe
// returns the death on exactly the tick it is first
// found, and never again.
type deathWatch struct {
	sessionID int
	pid       int
	handle    launcherExitHandle
	settleMs  int64
	phase     string
	death     *launcherDeath
}

func newDeathWatch(sessionID, pid int, handle launcherExitHandle) *deathWatch {
	return &deathWatch{sessionID: sessionID, pid: pid, handle: handle}
}

// observe feeds one tick. The settle latches on the
// first tick the state reads "live" — the launcher
// stamps the state live at its settle (mark_live), so
// the observation lags the settle by at most one tick.
func (w *deathWatch) observe(state string, nowMs int64) *launcherDeath {
	if state == "live" && w.settleMs == 0 {
		w.settleMs = nowMs
	}
	w.phase = state
	if w.death != nil {
		return nil
	}
	dead, code, hasCode := w.handle.poll()
	if !dead {
		return nil
	}
	w.death = &launcherDeath{
		sessionID: w.sessionID,
		pid:       w.pid,
		diedMs:    nowMs,
		settleMs:  w.settleMs,
		phase:     state,
		code:      code,
		hasCode:   hasCode,
	}
	return w.death
}

// deathFor returns the latched death when it belongs to
// the named session (the refusal lines' citation source).
func (w *deathWatch) deathFor(sessionID int) *launcherDeath {
	if w == nil || w.sessionID != sessionID {
		return nil
	}
	return w.death
}

func (w *deathWatch) close() {
	if w.handle != nil {
		w.handle.close()
		w.handle = nil
	}
}

// childExitHandle is the exit handle for a process this
// process spawned and may Wait on: the bench legs'
// handle (deathwatch_test.go), where the dummy is the
// test's own child and its code IS readable on every
// platform. Production never holds it — the launcher is
// not the watchdog's child — but the recorder it feeds
// is the same one the production leaves feed, so the
// legs prove the recorder against real deaths, not
// scripts alone. A child killed by a signal has no exit
// code (ExitCode() reads -1): hasCode=false, the honest
// record of a termination the platform phrases that way.
type childExitHandle struct {
	mu      sync.Mutex
	done    bool
	code    uint32
	hasCode bool
}

func watchChild(cmd *exec.Cmd) *childExitHandle {
	h := &childExitHandle{}
	go func() {
		_ = cmd.Wait()
		h.mu.Lock()
		defer h.mu.Unlock()
		if ps := cmd.ProcessState; ps != nil {
			if ec := ps.ExitCode(); ec >= 0 {
				h.code = uint32(ec)
				h.hasCode = true
			}
		}
		h.done = true
	}()
	return h
}

func (h *childExitHandle) poll() (bool, uint32, bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if !h.done {
		return false, 0, false
	}
	return true, h.code, h.hasCode
}

func (h *childExitHandle) close() {}
