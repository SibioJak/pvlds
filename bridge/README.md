# pvlds_bridge — LaunchPin's VR bridge

A tiny native OpenXR program that holds the headset on one still card
while the view changes hands, then lets go. It has no other job.

- **Started and stopped purely through the contract file.** The bridge
  only *reads* the contract; it never writes it. Its own status goes to
  `pvlds_bridge_status.json` beside the contract.
- **Releases when the room's OpenXR session reaches FOCUSED**
  (`room_focused_unix_ms` newer than the hold request).
- Own exe name, own process, nothing shared with LaunchPin.exe.

## Contract fields (additive, schema stays v2)

| Field | Type | Written by | Meaning |
|---|---|---|---|
| `bridge_hold` | bool | watchdog | true = hold the headset now |
| `bridge_hold_seq` | int | watchdog | bumped once per hold request |
| `bridge_hold_unix_ms` | int64 | watchdog | when the watchdog asked (wall clock, ms) |
| `bridge_card_path` | string | watchdog | PNG/JPG to show; empty = a plain dark card |
| `bridge_max_hold_ms` | int | watchdog | safety cap; default 45000 |
| `room_focused_unix_ms` | int64 | launcher | the room's session reached FOCUSED |
| `armed` | bool | (existing) | false = the bridge exits for good |

**Both sides must carry every new field through their saves.** The
launcher's `WatchdogContract` load→modify→save drops fields it doesn't
know, and the watchdog's `writeContractMerged` must carry
`room_focused_unix_ms` (launcher-owned) the same way it carries the
PINemHi fields.

## The release rule (per hold)

The bridge lets go at the first of:
1. `room_focused_unix_ms > bridge_hold_unix_ms` (the normal end),
2. `bridge_hold` false, or `bridge_hold_seq` changed (the watchdog cancels),
3. the safety cap (a card forever is worse than the desktop),
4. `armed` false (it then exits).

It also exits when the contract file is gone for ~3 s or the watchdog
process (`--watchdog-pid`) is gone. A hold already in force when the
bridge starts is honoured; a seq it has finished is never replayed.

## Running it

```
pvlds_bridge.exe <contract.json> --watchdog-pid <pid> [--warm]
```

- `openxr_loader.dll` must sit beside the exe (the CMake build copies it;
  or take `x64/bin/openxr_loader.dll` from Khronos'
  `openxr_loader_windows-*.zip` release asset).
- Default (lazy): the OpenXR instance is created at the first hold and
  kept. `--warm` creates it at start, so a hold only costs session
  creation. Start lazy; switch to `--warm` if the logged first-frame
  latency is too slow — and only after a field run shows an idle
  instance doesn't disturb VPX's VR.
- One bridge per contract folder (a named mutex); a second copy exits.
- Log: `pvlds_bridge.log` beside the contract. The line to watch is
  `first frame submitted (N ms after the request)`.

## What it draws

One world-locked quad: 1.2 m wide, 1.8 m ahead along the head's yaw
at eye height, fixed once placed. Nothing else (the rest of the view is
black). D3D11 binding; sRGB swapchain when the runtime offers one.

Placement (placement-fix, 2026-12-04): no card is submitted until it is
placed; the hold shows black frames until then. The card is placed from
a settled head pose (5 consecutive valid locates, each within 2 cm of
the last, head 0.5-2.2 m above the floor measured in STAGE space when
the runtime offers it, else above LOCAL's origin). After 1 s from
session begin, the latest valid pose is used as-is. The log records the
road taken (settled / deadline / first valid after the deadline / never
placed), the source head pose, its location flags, its height and the
card's position. "holding" in the status file still means the first
submitted frame (the headset is covered), black or card.

## Watchdog side (Go) — sketch

```go
// Contract struct additions
BridgeHold        bool   `json:"bridge_hold"`
BridgeHoldSeq     int64  `json:"bridge_hold_seq"`
BridgeHoldUnixMs  int64  `json:"bridge_hold_unix_ms"`
BridgeCardPath    string `json:"bridge_card_path"`
BridgeMaxHoldMs   int64  `json:"bridge_max_hold_ms"`
RoomFocusedUnixMs int64  `json:"room_focused_unix_ms"` // launcher-owned: carry through

func requestBridgeHold(card string) (seq int64) {
	writeContractMerged(func(mc *Contract) {
		mc.BridgeHoldSeq++
		mc.BridgeHold = true
		mc.BridgeHoldUnixMs = time.Now().UnixMilli()
		mc.BridgeCardPath = card
		seq = mc.BridgeHoldSeq
	})
	return seq
}

func cancelBridgeHold() {
	writeContractMerged(func(mc *Contract) { mc.BridgeHold = false })
}

// bridgeHolding reads pvlds_bridge_status.json: true once the bridge
// reports state "holding" for this seq (its first frame is up).
```

**Exit order** (the closer gains one stage in front of CLOSE_APP):
1. Exit detected (editor holds the foreground) → `requestBridgeHold(card)`.
2. Wait until `bridgeHolding(seq)` or ~1.5 s, across ticks (never block a tick).
3. Send CLOSE_APP as today; the existing ladder and death path run unchanged.
4. VPX dies → relaunch the launcher as today.
5. The room reaches FOCUSED → the launcher stamps `room_focused_unix_ms`
   → the bridge lets go on its own.

Spawn the bridge once when the watchdog starts its run (it idles at
~10 contract reads a second with no OpenXR loaded in lazy mode), or
spawn it at step 1. Never from LaunchPin.

## Launcher side (GDScript) — sketch

```gdscript
# WatchdogContract: add the six fields above and carry them through
# load_from_disk()/save_to_disk(). Then, where the OpenXR interface is set up:
var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
xr.session_focussed.connect(func() -> void:
	var c := WatchdogContract.load_from_disk()
	c.room_focused_unix_ms = int(Time.get_unix_time_from_system() * 1000.0)
	c.save_to_disk())
```

## Field questions this build answers

1. With VPX's table closed, how fast does the bridge's first frame
   arrive after the request (the log line)? That's the remaining
   desktop time on exit.
2. **Does the room reach FOCUSED while the bridge's session is still
   up?** Muse's release rule needs it to. If VDXR holds the room at
   VISIBLE until the bridge leaves, the hold only ends at the safety cap.
   The fix is one line: stamp on `session_visible` instead.
3. Does the bridge survive where LaunchPin died? Add `pvlds_bridge.exe`
   to the Silent Process Exit monitor too.

## Tested so far (not in the headset)

- Cross-compiled for Windows x64 with MinGW g++ 13, `-Wall -Wextra`, no
  warnings; imports only d3d11, dxgi, kernel32, msvcrt, ole32, shell32.
- The contract reader passes a unit test on a Go-style indented contract
  (escaped Windows path, `é`, arrays, look-alike keys such as
  `bridge_hold_seq` vs `bridge_hold`) and a compact one.
- Not run on Windows, not run against VDXR, MSVC build untested.
