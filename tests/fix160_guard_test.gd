extends SceneTree

## FIX160: the deliberate-input guard and the VR-stick
## scroll switch, proven on the real input path - real
## XRControllerTrackers registered with the real XRServer,
## real poses, the room's own _edge_pointer_samples (no
## override: the pointer rig samples the trackers), the
## real _follow_centre poll. A handler call is not proof;
## the wall's centre column is the witness.
##
## The contract:
## - a VR hand (re)appears DISARMED: appearing already
##   deflected at an edge scrolls nothing, however long it
##   dwells (the bumped-controller takeover);
## - it arms only once its ray is observed centred; a
##   centre-then-deflect scrolls (deliberate input lives);
## - sleeping re-disarms: a hand waking deflected is inert
##   again until it centres;
## - each hand arms independently;
## - the switch (Room.set_vr_stick_scroll, the config's
##   vr_stick_scroll standing value) gates the whole road:
##   OFF = no VR scroll even from an armed, deliberate hand;
##   ON restores it.

class GuardRoom extends RoomView:
	# Exercise the actual centre and spring, without unrelated art work.
	func _refresh_window() -> void:
		pass
	func _request_window_fill() -> void:
		pass
	func _heal_panel_faces() -> void:
		pass
	func _heal_tournament_boards() -> void:
		pass

var _failures: int = 0
var _right: XRControllerTracker
var _left: XRControllerTracker


func _initialize() -> void:
	_run.call_deferred()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: ", message)


func _pose(tracker: XRControllerTracker, yaw_deg: float) -> void:
	var dir: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(yaw_deg))
	tracker.set_pose(&"aim", Transform3D(Basis.looking_at(dir, Vector3.UP), Vector3.ZERO),
		Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)


func _room(count: int = 30) -> GuardRoom:
	var room: GuardRoom = GuardRoom.new()
	root.add_child(room)
	room.set_process(false)
	room._xr_enabled = true
	room._build_rigs()
	room._rig.set_process(false)
	room._wall = Node3D.new()
	room.add_child(room._wall)
	room._columns = int(ceil(float(count) / 3.0))
	for i: int in range(count):
		var panel: ClickableQuad = ClickableQuad.new()
		room.add_child(panel)
		room._panels.append(panel)
		room._visible_games.append(GameEntry.new())
	room._focusables.assign(room._panels)
	room._set_centre(4 if count > 4 else 0, true)
	return room


func _tick(room: GuardRoom, frames: int) -> void:
	for frame: int in range(frames):
		room._step_rest_timer = maxf(0.0, room._step_rest_timer - 1.0 / 90.0)
		room._follow_centre(1.0 / 90.0)
		room._update_swing(1.0 / 90.0)
		room._update_scroll_arrows()


func _col(room: GuardRoom) -> int:
	return room._grid_coord(room._centre_index).x


func _run() -> void:
	_right = XRControllerTracker.new()
	_right.name = &"right_hand"
	_right.hand = XRPositionalTracker.TRACKER_HAND_RIGHT
	XRServer.add_tracker(_right)
	_left = XRControllerTracker.new()
	_left.name = &"left_hand"
	_left.hand = XRPositionalTracker.TRACKER_HAND_LEFT
	XRServer.add_tracker(_left)

	var room: GuardRoom = _room()
	_expect(room.vr_stick_scroll() and room._rig.vr_scroll_enabled,
		"the switch defaults ON in the room and at the rig's gate")
	var col0: int = _col(room)
	_tick(room, 90)
	_expect(_col(room) == col0, "no tracked hands: the wall stands")

	# WAKE: the right hand appears already deflected at the
	# right edge (a bumped controller waking wherever it
	# lies). Three seconds of dwell - many times the edge
	# dwell - and the wall must not move.
	_pose(_right, -40.0)
	_tick(room, 270)
	_expect(_col(room) == col0, "wake-deflected: an appearing hand already at the edge scrolls nothing")

	# ARM + DELIBERATE: the ray comes to centre (still
	# nothing), then deflects - now the wall steps.
	_pose(_right, 0.0)
	_tick(room, 30)
	_expect(_col(room) == col0, "centring the ray scrolls nothing")
	_pose(_right, -40.0)
	_tick(room, 270)
	_expect(_col(room) > col0, "centre-then-deflect: deliberate input scrolls")
	_pose(_right, 0.0)
	_tick(room, 30)

	# RE-WAKE: the hand sleeps and wakes deflected the other
	# way - disarmed again on the wake.
	var col1: int = _col(room)
	_right.invalidate_pose(&"aim")
	_tick(room, 30)
	_pose(_right, 40.0)
	_tick(room, 270)
	_expect(_col(room) == col1, "re-wake-deflected: a hand waking at the edge scrolls nothing (it re-disarmed)")

	# INDEPENDENCE: the left hand appearing deflected is
	# inert even with the right hand armed; it scrolls only
	# after its own centre-then-deflect.
	_pose(_right, 0.0)
	_tick(room, 10)
	_pose(_left, 40.0)
	_tick(room, 270)
	_expect(_col(room) == col1, "the other hand appearing deflected scrolls nothing (arming is per-hand)")
	_pose(_left, 0.0)
	_tick(room, 10)
	_pose(_left, 40.0)
	_tick(room, 270)
	_expect(_col(room) < col1, "the second hand scrolls after its own centre-then-deflect")
	_pose(_left, 0.0)
	_pose(_right, 0.0)
	_tick(room, 30)

	# SWITCH: OFF gates the whole road - an armed hand's
	# deliberate deflection scrolls nothing; ON restores it.
	var col2: int = _col(room)
	room.set_vr_stick_scroll(false)
	_expect(not room._rig.vr_scroll_enabled, "switch OFF reaches the rig's gate")
	_pose(_right, -40.0)
	_tick(room, 270)
	_expect(_col(room) == col2, "switch OFF: deliberate VR deflection scrolls nothing")
	room.set_vr_stick_scroll(true)
	_tick(room, 270)
	_expect(_col(room) > col2, "switch ON: the armed hand's held deflection scrolls again")
	_pose(_right, 0.0)
	room.queue_free()

	# The standing value reaches the gate at build: a room
	# whose value was pushed OFF before its rigs were built
	# starts gated.
	var gated: GuardRoom = GuardRoom.new()
	root.add_child(gated)
	gated.set_process(false)
	gated._xr_enabled = true
	gated._vr_stick_scroll = false
	gated._build_rigs()
	_expect(not gated._rig.vr_scroll_enabled, "a room built with the switch OFF starts with the rig gated")
	gated.queue_free()

	print("FIX160 guard tests: ", "PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)
