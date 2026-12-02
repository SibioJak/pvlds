package main

import (
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"
)

// FIX170: the death watch's legs. Three families:
//   - the recorder over a scripted handle (the settle
//     latch, the death returned exactly once, the span
//     and phase phrasings);
//   - the code readings (describeExitCode) — the field
//     line's whole vocabulary;
//   - REAL deaths: this test binary re-executes itself
//     as a dummy process and the recorder reads its
//     manner through a child handle — clean exit 0, a
//     distinctive exit code, and an external terminate.

// scriptedHandle is the recorder legs' handle: the test
// sets the reading, the recorder polls it.
type scriptedHandle struct {
	dead    bool
	code    uint32
	hasCode bool
	closed  bool
}

func (s *scriptedHandle) poll() (bool, uint32, bool) { return s.dead, s.code, s.hasCode }
func (s *scriptedHandle) close()                     { s.closed = true }

func TestDeathWatchRecorder(t *testing.T) {
	h := &scriptedHandle{}
	w := newDeathWatch(7, 4242, h)

	// Loading ticks: alive polls record nothing, and no
	// settle has latched.
	if d := w.observe("loading", 1000); d != nil {
		t.Fatalf("alive loading tick recorded a death: %+v", d)
	}
	if d := w.observe("loading", 1400); d != nil {
		t.Fatalf("alive loading tick recorded a death: %+v", d)
	}
	// The first "live" reading latches the settle.
	if d := w.observe("live", 2000); d != nil {
		t.Fatalf("alive live tick recorded a death: %+v", d)
	}
	// The death: found once, with the span read against
	// the latched settle (4100 - 2000 = 2.1s — the field
	// shape).
	h.dead, h.code, h.hasCode = true, 0xC0000005, true
	d := w.observe("live", 4100)
	if d == nil {
		t.Fatal("the death tick recorded nothing")
	}
	if d.sessionID != 7 || d.pid != 4242 || d.code != 0xC0000005 || !d.hasCode {
		t.Errorf("death record = %+v, want session 7 pid 4242 code 0xC0000005 readable", d)
	}
	if got := d.spanText(); got != "2.1s after the settle" {
		t.Errorf("spanText = %q, want %q", got, "2.1s after the settle")
	}
	if got := d.line(); !strings.Contains(got, "the launcher died, 2.1s after the settle") ||
		!strings.Contains(got, "STATUS_ACCESS_VIOLATION") {
		t.Errorf("line = %q, want the span and the named fault in plain words", got)
	}
	if got := d.citation(); got != "the launcher died 2.1s after the settle with exit code 0xC0000005" {
		t.Errorf("citation = %q", got)
	}
	// Never twice, and the citation source agrees.
	if d2 := w.observe("live", 4500); d2 != nil {
		t.Errorf("the death was returned twice: %+v", d2)
	}
	if w.deathFor(7) != d {
		t.Error("deathFor(7) does not return the latched death")
	}
	if w.deathFor(8) != nil {
		t.Error("deathFor(8) returned another session's death")
	}
	w.close()
	if !h.closed {
		t.Error("close did not reach the handle")
	}
}

func TestDeathWatchDeathBeforeSettle(t *testing.T) {
	h := &scriptedHandle{dead: true, code: 0, hasCode: true}
	w := newDeathWatch(9, 100, h)
	d := w.observe("loading", 500)
	if d == nil {
		t.Fatal("a loading death recorded nothing")
	}
	if got := d.spanText(); got != "during the load, before the settle" {
		t.Errorf("spanText = %q, want the load phrasing", got)
	}
	if got := d.line(); !strings.Contains(got, "exit code 0 - a clean, orderly quit") {
		t.Errorf("line = %q, want the clean-quit reading", got)
	}
}

func TestDeathWatchSettleUnobserved(t *testing.T) {
	// A watchdog that arrives mid-session (the twin
	// yield) opens its watch on a session already live:
	// its first tick latches the settle late only if the
	// state still reads live — here the death is found
	// on a tick whose state never got to latch because
	// the death came first in the same feed order the
	// main loop uses... the honest residue: phase "live"
	// with no settle reads as the unobserved phrasing.
	h := &scriptedHandle{}
	w := newDeathWatch(11, 100, h)
	w.observe("live", 1000) // settle latches here in the real feed
	h.dead, h.hasCode = true, false
	d := w.observe("live", 1600)
	if d == nil {
		t.Fatal("the death recorded nothing")
	}
	if got := d.citation(); !strings.Contains(got, "could not be read") {
		t.Errorf("citation = %q, want the unreadable-code phrasing", got)
	}
	// The unobserved-settle phrasing itself, built
	// directly: phase live, settle never latched.
	d2 := &launcherDeath{sessionID: 11, phase: "live", settleMs: 0, diedMs: 1600}
	if got := d2.spanText(); got != "after the settle (this watchdog did not observe the settle itself)" {
		t.Errorf("spanText = %q, want the unobserved-settle phrasing", got)
	}
}

func TestDescribeExitCode(t *testing.T) {
	cases := []struct {
		code uint32
		want string
	}{
		{0, "exit code 0 - a clean, orderly quit"},
		{0xC0000005, "exit code 0xC0000005 - a native fault (STATUS_ACCESS_VIOLATION)"},
		{0xC0000409, "exit code 0xC0000409 - a native fault (STATUS_STACK_BUFFER_OVERRUN)"},
		{0xC0009999, "exit code 0xC0009999 - a native fault (NTSTATUS 0xC0009999)"},
		{43, "exit code 43 (0x0000002B) - printed as-is; no standing reading"},
	}
	for _, tc := range cases {
		if got := describeExitCode(tc.code); got != tc.want {
			t.Errorf("describeExitCode(0x%08X) = %q, want %q", tc.code, got, tc.want)
		}
	}
	if got := describeExit(0, false); !strings.Contains(got, "could not be read") {
		t.Errorf("describeExit unreadable = %q", got)
	}
}

// TestHelperProcess is the dummy the real-death legs
// spawn: this same test binary, re-executed with a mode
// in its environment. Run as an ordinary test (no mode)
// it passes at once.
func TestHelperProcess(t *testing.T) {
	switch os.Getenv("PVLDS_DUMMY_MODE") {
	case "exit0":
		os.Exit(0)
	case "exit43":
		os.Exit(43)
	case "sleep":
		time.Sleep(30 * time.Second)
		os.Exit(0)
	}
}

// spawnDummy starts the helper in the named mode and
// returns the command and the recorder watching it
// through a child handle.
func spawnDummy(t *testing.T, mode string) (*exec.Cmd, *deathWatch) {
	t.Helper()
	cmd := exec.Command(os.Args[0], "-test.run=TestHelperProcess")
	cmd.Env = append(os.Environ(), "PVLDS_DUMMY_MODE="+mode)
	if err := cmd.Start(); err != nil {
		t.Fatalf("spawn dummy (%s): %v", mode, err)
	}
	return cmd, newDeathWatch(1, cmd.Process.Pid, watchChild(cmd))
}

// awaitDeath feeds the recorder at bench cadence until
// it latches the death or the deadline passes.
func awaitDeath(t *testing.T, w *deathWatch) *launcherDeath {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for time.Now().Before(deadline) {
		if d := w.observe("live", time.Now().UnixMilli()); d != nil {
			return d
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("the dummy's death was never recorded")
	return nil
}

func TestDeathWatchRealCleanExit(t *testing.T) {
	_, w := spawnDummy(t, "exit0")
	d := awaitDeath(t, w)
	if !d.hasCode || d.code != 0 {
		t.Errorf("clean exit recorded code=%d hasCode=%v, want 0/readable", d.code, d.hasCode)
	}
	if got := d.line(); !strings.Contains(got, "a clean, orderly quit") {
		t.Errorf("line = %q, want the clean-quit reading", got)
	}
}

func TestDeathWatchRealDistinctiveCode(t *testing.T) {
	_, w := spawnDummy(t, "exit43")
	d := awaitDeath(t, w)
	if !d.hasCode || d.code != 43 {
		t.Errorf("exit-43 recorded code=%d hasCode=%v, want 43/readable", d.code, d.hasCode)
	}
}

func TestDeathWatchRealExternalTerminate(t *testing.T) {
	cmd, w := spawnDummy(t, "sleep")
	// The dummy stands alive: a poll before the kill
	// must record nothing.
	if d := w.observe("live", time.Now().UnixMilli()); d != nil {
		t.Fatalf("a standing dummy recorded a death: %+v", d)
	}
	killDummy(t, cmd.Process.Pid)
	d := awaitDeath(t, w)
	// The manner must read as a termination, in the
	// platform's own terms (asserted inside killDummy's
	// counterpart check): on Windows the terminator's
	// distinctive code is the recorded code; on Linux a
	// signal death carries no code and the record says
	// so. Either way it is NOT a clean quit.
	if d.hasCode && d.code == 0 {
		t.Errorf("an external terminate recorded as a clean quit: %+v", d)
	}
	assertTerminateReading(t, d)
}

// TestDeathWatchProductionLeaf exercises the platform
// leaf itself where the bench can: the handle opens on
// a live dummy and its death is detected. (On Linux the
// code is unreadable by design; on Windows this same
// leaf is the field's code reader.)
func TestDeathWatchProductionLeaf(t *testing.T) {
	cmd := exec.Command(os.Args[0], "-test.run=TestHelperProcess")
	cmd.Env = append(os.Environ(), "PVLDS_DUMMY_MODE=sleep")
	if err := cmd.Start(); err != nil {
		t.Fatalf("spawn dummy: %v", err)
	}
	h, err := openLauncherHandle(cmd.Process.Pid)
	if err != nil {
		t.Skipf("the production leaf is unavailable on this platform: %v", err)
	}
	defer h.close()
	if dead, _, _ := h.poll(); dead {
		t.Fatal("a standing dummy polled dead through the production leaf")
	}
	killDummy(t, cmd.Process.Pid)
	_ = cmd.Wait()
	deadline := time.Now().Add(5 * time.Second)
	for {
		dead, code, hasCode := h.poll()
		if dead {
			assertLeafReading(t, code, hasCode)
			return
		}
		if time.Now().After(deadline) {
			t.Fatal("the production leaf never saw the dummy die")
		}
		time.Sleep(10 * time.Millisecond)
	}
}
