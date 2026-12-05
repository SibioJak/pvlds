package main

import (
	"os"
	"testing"
)

// FIX184: the lock judgement (lock_logic.go). The law:
// a lock counts as a live watchdog only when its pid
// is alive AND the pid's image is the watchdog's own
// exe. A live pid wearing another image is stale —
// the watch is taken. An unreadable image proves
// nothing — stand down rather than risk a twin.
func TestJudgeLock(t *testing.T) {
	const own = 4242
	cases := []struct {
		name  string
		pid   int
		alive bool
		img   lockImageState
		want  lockVerdict
	}{
		{"no pid", 0, false, lockImageUnknown, lockProceed},
		{"negative pid", -7, false, lockImageUnknown, lockProceed},
		{"own pid", own, true, lockImageWatchdog, lockProceed},
		{"dead pid", 100, false, lockImageUnknown, lockProceed},
		{"dead pid, image irrelevant", 100, false, lockImageOther, lockProceed},
		{"live pid, watchdog image", 100, true, lockImageWatchdog, lockOnDuty},
		{"live pid, wrong image", 100, true, lockImageOther, lockStale},
		{"live pid, image undeterminable", 100, true, lockImageUnknown, lockUnproven},
	}
	for _, c := range cases {
		if got := judgeLock(c.pid, own, c.alive, c.img); got != c.want {
			t.Errorf("%s: judgeLock(%d, %d, %v, %d) = %d, want %d", c.name, c.pid, own, c.alive, c.img, got, c.want)
		}
	}
}

// The evidence leaf against this test process
// itself: its own image, judged against its own exe
// path, must read as the watchdog; judged against a
// path that is not its image, it must read as other;
// a pid that does not exist reads undeterminable.
// (On platforms with no leaf the state is always
// lockImageUnknown and the first two legs have
// nothing to stand on — they skip.)
func TestLockHolderImageSelf(t *testing.T) {
	exe, err := os.Executable()
	if err != nil || exe == "" {
		t.Skip("no own exe path on this platform")
	}
	state, img := lockHolderImage(os.Getpid(), exe)
	if state == lockImageUnknown {
		t.Skip("this platform's leaf reads no images")
	}
	if state != lockImageWatchdog || img == "" {
		t.Errorf("own image: state = %d, img = %q; want lockImageWatchdog with a path", state, img)
	}
	if state, _ := lockHolderImage(os.Getpid(), exe+".not-the-watchdog"); state != lockImageOther {
		t.Errorf("own pid against a foreign path: state = %d, want lockImageOther", state)
	}
	if state, _ := lockHolderImage(os.Getpid(), ""); state != lockImageUnknown {
		t.Errorf("unknown own path: state = %d, want lockImageUnknown", state)
	}
	// A pid far past any live one: nothing to read.
	if state, _ := lockHolderImage(1<<30, exe); state != lockImageUnknown {
		t.Errorf("nonexistent pid: state = %d, want lockImageUnknown", state)
	}
}
