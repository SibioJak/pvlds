package main

// FIX184: the watchdog lock's judgement.
//
// The lock file (pvlds_watchdog.lock) names the on-duty
// watchdog's pid, and before this round both readers
// judged it by the pid alone: a live pid meant "a
// watchdog is on duty". The lock is removed only on a
// clean return, so a crash, a kill or a Windows
// shutdown leaves it standing — and Windows reuses
// pids, so the recycled pid of ANY other process then
// suppressed the watchdog for a whole run (no return,
// no hold, no herding) and told the launcher the same
// lie.
//
// THE LAW: a lock counts as a live watchdog only when
// the pid is alive AND the pid's process image is the
// watchdog's own exe. A live pid whose image is
// anything else is a STALE lock: the run proceeds with
// a watchdog, and the log names the pid and what its
// image actually is. A live watchdog must never be
// duplicated or displaced, so when the image cannot be
// determined the verdict is UNPROVEN and the caller
// keeps the old behaviour (stand down) rather than
// risk twins.
//
// judgeLock is the pure decision; lockHolderImage is
// the per-platform evidence leaf (proc_windows.go /
// proc_linux.go / proc_other.go). The launcher side
// cannot read a process image at all (GDScript has no
// such API), so it no longer judges: ensure_watchdog
// spawns, and THIS judgement — the one judge, in the
// one process that can see images — decides whether
// the spawn stands down or takes the watch.

type lockImageState int

const (
	// lockImageUnknown: the pid's image could not be
	// read (the process vanished mid-check, the query
	// was refused, or our own exe path is unknown, so
	// no comparison is possible).
	lockImageUnknown lockImageState = iota
	// lockImageWatchdog: the pid's image IS this
	// watchdog's own exe.
	lockImageWatchdog
	// lockImageOther: the pid's image was read and is
	// NOT the watchdog's exe.
	lockImageOther
)

type lockVerdict int

const (
	// lockProceed: no live watchdog holds the lock
	// (no pid, our own pid, or a dead pid) — take the
	// watch.
	lockProceed lockVerdict = iota
	// lockStale: a live pid holds the lock but its
	// image is not the watchdog — take the watch, and
	// name the stale holder in the log.
	lockStale
	// lockOnDuty: a live watchdog holds the lock —
	// stand down.
	lockOnDuty
	// lockUnproven: a live pid holds the lock and its
	// image could not be determined — stand down
	// rather than risk a twin.
	lockUnproven
)

// judgeLock is the pure FIX184 decision. alive and img
// are only consulted for a live foreign pid; the
// caller gathers img only when alive (a dead pid's
// image is meaningless).
func judgeLock(pid, ownPid int, alive bool, img lockImageState) lockVerdict {
	if pid <= 0 || pid == ownPid {
		return lockProceed
	}
	if !alive {
		return lockProceed
	}
	switch img {
	case lockImageWatchdog:
		return lockOnDuty
	case lockImageOther:
		return lockStale
	default:
		return lockUnproven
	}
}
