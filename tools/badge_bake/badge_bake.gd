extends Node

## FIX162 one-off bake: the card shader's badge atlas
## (res://assets/badge_atlas.png, 256x96, one row). The two
## badges are built EXACTLY as ui/card_face.gd builds them on a
## composed face — the same PanelContainer, the same _box ground
## (0.03, 0.03, 0.05, 0.82) at corner radius 10 with the same
## content margins, the same Labels (star 44 px in
## FAVORITE_STAR_COLOR, "PuP" 30 px in PUP_BADGE_COLOR) — drawn
## on transparency in a SubViewport and captured once, so the
## shader's atlas badges are the composer's badges, not a
## redraw. Cell layout: fav badge (62x62) at (33,17) inside the
## (0,0,128,96) cell; PuP badge (84x48) at (150,24) inside the
## (128,0,128,96) cell — the rects ClickableQuad asserts onto
## every card material (ATLAS_RECT_FAV / ATLAS_RECT_PUP).
##
## Run (Xvfb up):  Godot_v4.7 --path ~/workspace/pvlds
##   --rendering-driver opengl3 res://tools/badge_bake/badge_bake.tscn
## Not shipped behaviour: nothing in the app loads this scene.

func _box(color: Color, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _badge(text: String, font_size: int, color: Color, pos: Vector2, size: Vector2) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(Color(0.03, 0.03, 0.05, 0.82), 10))
	p.position = pos
	p.size = size
	var l: Label = Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	p.add_child(l)
	return p


func _ready() -> void:
	var vp: SubViewport = SubViewport.new()
	vp.size = Vector2i(256, 96)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.gui_disable_input = true
	add_child(vp)
	vp.add_child(_badge("★", 44, Color(1.0, 0.78, 0.25), Vector2(33, 17), Vector2(62, 62)))
	vp.add_child(_badge("PuP", 30, Color(0.45, 0.85, 1.0), Vector2(150, 24), Vector2(84, 48)))
	await get_tree().process_frame
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	if img == null or img.is_empty():
		printerr("BADGE BAKE: capture came back empty")
		get_tree().quit(1)
		return
	var out: String = ProjectSettings.globalize_path("res://assets/badge_atlas.png")
	var err: Error = img.save_png(out)
	print("BADGE BAKE: saved %s err=%d size=%s" % [out, err, str(img.get_size())])
	get_tree().quit(0 if err == OK else 1)
