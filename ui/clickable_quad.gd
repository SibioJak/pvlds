class_name ClickableQuad
extends Area3D

## One interactive surface in the room: a textured quad with a thin
## collision box, picked by the PointerRig's manual raycasts (layer 2).
## Visual states: hover = amber frame, focus (gamepad/keyboard) = blue
## frame. The quad's textured face (+Z) must look at the player - the
## material is double-sided, but text reads correctly only from +Z, so
## placement code orients quads with face_player().

var action_id: String = ""
var payload: String = ""
var pick_enabled: bool = true

## NEVERBLANK instrument: an optional observer the room
## installs for the session. Called on EVERY set_texture
## with (quad, outgoing texture, incoming texture) -
## including calls whose incoming texture is null (which
## set_texture itself ignores) - so the room can convict
## any path that tries to replace a real face with an
## empty one. Observation only: the probe's return value
## is never read and it cannot veto an assignment.
static var texture_assign_probe: Callable = Callable()
var suppress_frame: bool = false ## GRADFIX14 (item 1): the machined strip's sections carry no hover/focus frame - the focused section's lift IS the highlight (see RoomView._update_rail_lift); the room sets this on rail quads in strip mode
var _size: Vector2 = Vector2.ZERO ## the quad's face size, as set up (the tournament smoke reads board panels')

var _mat: StandardMaterial3D
var _frame_mat: StandardMaterial3D
var _frame: MeshInstance3D
var _face_mesh: MeshInstance3D = null ## the textured face itself (rides the flip pivot, below)
var _pivot: Node3D = null ## the flip pivot (GRADFIX6 item 1): the face and everything the room hangs on the card's front/back ride it; the highlight frame and the collision box stay unrotated - the frame rings whichever side faces the player, and the pick box is symmetric
var _content_alpha: float = 1.0 ## the face's current fade (set_content_alpha): the frame's ceiling too
var _hovered: bool = false ## the last visual state the room asked for; the frame's showing is derived, never stored raw
var _focused: bool = false

const HOVER_COLOR: Color = Color(0.9, 0.66, 0.18)
const FOCUS_COLOR: Color = Color(0.35, 0.75, 1.0)

## FIX162: the card face shader (res://ui/card_face.gdshader) and
## its shared badge atlas. One ShaderMaterial per shader-faced
## card (the card's own art texture makes that unavoidable in
## Compatibility); the Shader and the atlas are shared resources,
## loaded once. The layout constants below are the shader's own
## defaults, asserted onto every material minted here so this
## file is the one source the room's mark Label3D seats from.
const CARD_FACE_SHADER_PATH: String = "res://ui/card_face.gdshader"
const BADGE_ATLAS_PATH: String = "res://assets/badge_atlas.png"
const BADGE_RECT_FAV: Vector4 = Vector4(0.8468, 0.0162, 0.1250, 0.0718) ## card UV: 62x62, top-right, 14 px in (face 496x864)
const BADGE_RECT_PUP: Vector4 = Vector4(0.0282, 0.0162, 0.1694, 0.0556) ## card UV: 84x48, top-left at (14,14)
const MARK_RECT: Vector4 = Vector4(0.0282, 0.9282, 0.3145, 0.0556) ## card UV: 156x48, bottom-left, 14 px in/up
const MARK_DISC_RECT: Vector4 = Vector4(0.0282, 0.9213, 0.1089, 0.0625) ## card UV: the MARKWORD NC's 54x54 disc seat
const ATLAS_RECT_FAV: Vector4 = Vector4(0.1289, 0.1771, 0.2422, 0.6458) ## atlas UV: badge baked at (33,17,62,62) of 256x96
const ATLAS_RECT_PUP: Vector4 = Vector4(0.5859, 0.2500, 0.3281, 0.5000) ## atlas UV: badge baked at (150,24,84,48)
static var _card_face_shader: Shader = null
static var _badge_atlas: Texture2D = null

var _face_shader_mat: ShaderMaterial = null ## FIX162: the card face's shader material (null = the standing StandardMaterial3D path)
var _shader_faced: bool = false
var _rest_tex_bound: Texture2D = null ## shader mode: the texture the undressed card shows (placeholder, then the backglass)
var _face_tex_bound: Texture2D = null ## shader mode: the dressed face's texture (null until the first face bind)
var _dressed: float = 0.0 ## shader mode: the dressed mix the material currently wears


static func card_face_shader() -> Shader:
	if _card_face_shader == null:
		_card_face_shader = load(CARD_FACE_SHADER_PATH) as Shader
	return _card_face_shader


static func badge_atlas_texture() -> Texture2D:
	if _badge_atlas == null:
		_badge_atlas = load(BADGE_ATLAS_PATH) as Texture2D
	return _badge_atlas


func setup(p_action: String, p_payload: String, tex: Texture2D, size: Vector2) -> void:
	action_id = p_action
	payload = p_payload
	_size = size
	collision_layer = 2
	collision_mask = 0
	monitoring = false
	monitorable = true

	_frame_mat = StandardMaterial3D.new()
	_frame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_frame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_frame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_frame_mat.albedo_color = HOVER_COLOR
	_frame = MeshInstance3D.new()
	var fq: QuadMesh = QuadMesh.new()
	fq.size = size * 1.055
	_frame.mesh = fq
	_frame.material_override = _frame_mat
	_frame.position = Vector3(0.0, 0.0, -0.012)
	_frame.visible = false
	add_child(_frame)

	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Alpha transparency from the start (its alpha sits at 1 until
	# set_content_alpha moves it): the wall fade animates the
	# material's albedo alpha - the per-instance
	# GeometryInstance3D.transparency fade is silently ignored by
	# the Compatibility renderer. Depth is always written so the
	# resting room resolves overlaps exactly like an opaque one.
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	_mat.albedo_texture = tex
	_pivot = Node3D.new()
	_pivot.name = "FlipPivot"
	add_child(_pivot)
	_face_mesh = MeshInstance3D.new()
	var qm: QuadMesh = QuadMesh.new()
	qm.size = size
	_face_mesh.mesh = qm
	_face_mesh.material_override = _mat
	_pivot.add_child(_face_mesh)

	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(size.x, size.y, 0.05)
	shape.shape = box
	add_child(shape)


## FIX162: turn this quad's face into a shader face (wall cards
## only — the room calls this from _make_card_nodes in card mode).
## The material contract is the standing one's: unshaded, cull
## disabled, alpha blend, depth always written, render_priority
## via set_stack_order. The quad starts undressed on its rest
## texture; set_texture binds the dressed face from here on.
func use_card_face_shader(rest: Texture2D) -> void:
	if _shader_faced:
		return
	_shader_faced = true
	_rest_tex_bound = rest
	_face_tex_bound = null
	_dressed = 0.0
	_face_shader_mat = ShaderMaterial.new()
	_face_shader_mat.shader = card_face_shader()
	_face_shader_mat.set_shader_parameter("badge_atlas", badge_atlas_texture())
	_face_shader_mat.set_shader_parameter("badge_rect_fav", BADGE_RECT_FAV)
	_face_shader_mat.set_shader_parameter("badge_rect_pup", BADGE_RECT_PUP)
	_face_shader_mat.set_shader_parameter("mark_rect", MARK_RECT)
	_face_shader_mat.set_shader_parameter("mark_disc_rect", MARK_DISC_RECT)
	_face_shader_mat.set_shader_parameter("atlas_rect_fav", ATLAS_RECT_FAV)
	_face_shader_mat.set_shader_parameter("atlas_rect_pup", ATLAS_RECT_PUP)
	_face_shader_mat.set_shader_parameter("rest_tex", rest)
	_face_shader_mat.set_shader_parameter("face_tex", rest)
	_face_shader_mat.set_shader_parameter("dressed", 0.0)
	_face_shader_mat.set_shader_parameter("content_alpha", _content_alpha)
	if _mat != null:
		_face_shader_mat.render_priority = _mat.render_priority
	if _face_mesh != null:
		_face_mesh.material_override = _face_shader_mat


func is_shader_faced() -> bool:
	return _shader_faced


## Shader mode: bind the card's rest texture (its backglass) —
## what the undressed card shows. Never fires the assignment
## probe: the probe's law is about the FACE's replacement, and
## the rest rides under it (current_texture speaks for the face
## the card presents, which the probe's readers judge).
func bind_rest(tex: Texture2D) -> void:
	if not _shader_faced or tex == null or _face_shader_mat == null:
		return
	if _rest_tex_bound == tex:
		return
	_rest_tex_bound = tex
	_face_shader_mat.set_shader_parameter("rest_tex", tex)


## Shader mode: the texture the undressed card currently shows.
func rest_texture() -> Texture2D:
	if _shader_faced:
		return _rest_tex_bound
	return current_texture()


## Whether the card's dressed face stands (shader mode: the
## dressed mix is up; the standing material path: any texture).
func face_is_dressed() -> bool:
	if _shader_faced:
		return _dressed > 0.5
	return _mat != null and _mat.albedo_texture != null


## FIX162: apply one card face state — the badge set the shader
## composites over the dressed face. `state` keys: fav (bool),
## pup (bool), mark (int, RoomSpecs' PINEMHI_MARK_*), mark_color
## (Color, the register's resolved colour), mark_disc (bool, the
## MARKWORD NC's medallion). Shader mode only; the room computes
## the state from the same live truths the face key encodes.
func apply_face_state(state: Dictionary) -> void:
	if not _shader_faced or _face_shader_mat == null:
		return
	var mask: int = (1 if bool(state.get("fav", false)) else 0) \
		| (2 if bool(state.get("pup", false)) else 0)
	_face_shader_mat.set_shader_parameter("badge_mask", mask)
	_face_shader_mat.set_shader_parameter("mark_state", int(state.get("mark", 0)))
	_face_shader_mat.set_shader_parameter("mark_color", state.get("mark_color", Color(0.28, 0.28, 0.36)) as Color)
	_face_shader_mat.set_shader_parameter("mark_disc", 1.0 if bool(state.get("mark_disc", false)) else 0.0)


## The shader face's standing uniforms, read back (the FIX162
## mark census's function check — how they LOOK is the field's
## verdict, that they are SET is the harness's).
func face_uniform_snapshot() -> Dictionary:
	if not _shader_faced or _face_shader_mat == null:
		return {}
	return {
		"badge_mask": int(_face_shader_mat.get_shader_parameter("badge_mask")),
		"mark_state": int(_face_shader_mat.get_shader_parameter("mark_state")),
		"mark_color": _face_shader_mat.get_shader_parameter("mark_color") as Color,
		"mark_disc": float(_face_shader_mat.get_shader_parameter("mark_disc")),
		"dressed": _dressed,
		"content_alpha": float(_face_shader_mat.get_shader_parameter("content_alpha")),
		"face_tex_size": Vector2i(_face_tex_bound.get_width(), _face_tex_bound.get_height()) if _face_tex_bound != null else Vector2i.ZERO,
		"rest_tex_size": Vector2i(_rest_tex_bound.get_width(), _rest_tex_bound.get_height()) if _rest_tex_bound != null else Vector2i.ZERO,
	}


func set_texture(tex: Texture2D) -> void:
	if texture_assign_probe.is_valid():
		texture_assign_probe.call(self, current_texture(), tex)
	if _shader_faced:
		# FIX162: a face bind is a uniform write — the prepared
		# art (or a composed title face) becomes face_tex and
		# the dressed mix goes up. A null never replaces what
		# the card wears (the standing law, kept).
		if tex != null and _face_shader_mat != null:
			_face_tex_bound = tex
			_dressed = 1.0
			_face_shader_mat.set_shader_parameter("face_tex", tex)
			_face_shader_mat.set_shader_parameter("face_uv_rect", Vector4(0.0, 0.0, 1.0, 1.0))
			_face_shader_mat.set_shader_parameter("dressed", 1.0)
		return
	if _mat != null and tex != null:
		_mat.albedo_texture = tex


## The flip pivot (GRADFIX6 item 1): the holder the card's
## front furniture, back assembly and face all ride. The
## room rotates it about the card's own vertical centre axis
## to flip the card in place; angle 0 = front, PI = back.
func flip_pivot() -> Node3D:
	return _pivot


func set_flip_angle(ang: float) -> void:
	if _pivot != null:
		_pivot.rotation.y = ang


func flip_angle() -> float:
	return _pivot.rotation.y if _pivot != null else 0.0


## The face's own showing (GRADFIX6 item 1): at the flip's
## midpoint the room swaps which side of the card shows -
## the face mesh hides so its mirrored back can never read
## through the card's real back.
func set_face_shown(shown: bool) -> void:
	if _face_mesh != null:
		_face_mesh.visible = shown


func face_shown() -> bool:
	return _face_mesh != null and _face_mesh.visible


## The quad's place in the transparent draw order, for stacks
## built ON the quad (the dome room's cards: frame, face,
## nameplate, label, Launch). Both this quad's materials are
## transparent, and the face writes depth always - so at equal
## render priority the transparent sort alone decides whether
## the face paints before or AFTER anything seated in front
## of it, and when it paints after, it erases them: the plate
## and label left no depth of their own, and the face's
## opaque-coloured blend simply replaced them (the GRAD FIX
## round's convicted "names come and go" mechanism - state,
## alpha and geometry all correct, the ink never drawn).
## Owners with a stack declare the order here and the sort
## can no longer flip it.
func set_stack_order(frame_priority: int, face_priority: int) -> void:
	if _frame_mat != null:
		_frame_mat.render_priority = frame_priority
	if _mat != null:
		_mat.render_priority = face_priority
	if _face_shader_mat != null:
		_face_shader_mat.render_priority = face_priority


## Resize the highlight frame (the dome room's cards carry
## their own frame geometry - see RoomView._make_card_nodes -
## and size this quad's ring to match it).
func set_frame_size(size: Vector2) -> void:
	if _frame != null and _frame.mesh is QuadMesh:
		(_frame.mesh as QuadMesh).size = size


## The texture the face currently shows (the nav smoke reads
## it to prove the rail never falls back to the placeholder).
## FIX162 shader mode: the texture the card PRESENTS — the
## dressed face's texture while dressed, the rest texture
## while not — which is the standing contract every reader
## (heal, census, neverblank probe, power-on) already judges.
func current_texture() -> Texture2D:
	if _shader_faced:
		return _face_tex_bound if _dressed > 0.5 else _rest_tex_bound
	return _mat.albedo_texture if _mat != null else null


## The face size the quad was set up with.
func quad_size() -> Vector2:
	return _size


## Fade the quad's face (and its frame) toward transparent via
## the materials' albedo alpha (see setup for why the material
## route, not the instance fade). The loading marquee's wall
## fade drives this (room.gd). 1 = fully opaque (the resting
## state), 0 = invisible. Only the alpha moves - the frame's
## hover/focus colour and the face's white tint are preserved.
func set_content_alpha(a: float) -> void:
	var alpha: float = clampf(a, 0.0, 1.0)
	_content_alpha = alpha
	if _face_shader_mat != null:
		_face_shader_mat.set_shader_parameter("content_alpha", alpha)
	if _mat != null:
		var c: Color = _mat.albedo_color
		c.a = alpha
		_mat.albedo_color = c
	if _frame_mat != null:
		var fc: Color = _frame_mat.albedo_color
		fc.a = alpha
		_frame_mat.albedo_color = fc
	_apply_frame_state()


func set_visual_state(hovered: bool, focused: bool) -> void:
	_hovered = hovered
	_focused = focused
	_apply_frame_state()


## The frame's one showing rule, derived fresh at every change
## (state, fade, visibility): a highlight may show only while
## its quad's FACE shows - hovered or focused, not faded away,
## and visible in the tree. It used to be a raw stored flag
## (visible = hovered or focused, colour slammed to full
## alpha), so a focused quad whose face was faded or wearing
## a broken texture stood in the room as a bare cyan bar - an
## invisible highlighted button (Chris, 2026-10-25). A frame
## with no visible face behind it is now impossible by
## construction, not by callers remembering to hide it.
func _apply_frame_state() -> void:
	if _frame == null or _frame_mat == null:
		return
	var show: bool = (_hovered or _focused) and _content_alpha > 0.01 and is_visible_in_tree() and not suppress_frame
	_frame.visible = show
	if _focused:
		_frame_mat.albedo_color = Color(FOCUS_COLOR, _content_alpha)
	elif _hovered:
		_frame_mat.albedo_color = Color(HOVER_COLOR, _content_alpha)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_apply_frame_state()


## Smoke seams: is the highlight frame flagged showing, and
## how faded is the face it would frame?
func highlight_visible() -> bool:
	return _frame != null and _frame.visible


func content_alpha() -> float:
	return _content_alpha


func pulse() -> void:
	var s0: Vector3 = scale
	var tw: Tween = create_tween()
	tw.tween_property(self, "scale", s0 * 1.07, 0.07)
	tw.tween_property(self, "scale", s0, 0.14)


## Orients the quad so its textured face (+Z) looks at the given point.
static func face_point(node: Node3D, point: Vector3) -> void:
	if node.global_position.distance_squared_to(point) < 0.0001:
		return
	node.look_at(point, Vector3.UP)
	node.rotate_object_local(Vector3.UP, PI)
