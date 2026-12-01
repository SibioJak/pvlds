// card_face.gdshader — the wall card's face, composed at draw time
// (FIX162). Replaces the face's StandardMaterial3D in ClickableQuad
// for card-mode quads: the author art is the material's own texture
// (TextureFactory.prepare_face_image crops it to the card's aspect
// on the decode worker, so both uv rects are the identity), the
// favourite / PuP badges composite from the shared atlas
// (res://assets/badge_atlas.png, baked from CardFace's own badge
// construction), and the PINemHi mark is drawn as a stateful badge
// (ground / outline / strike in the fragment shader; its word rides
// a Label3D, the nameplate's discipline). No SubViewport capture and
// no GPU readback exists anywhere on this path.
//
// Behaviour contract with ClickableQuad / RoomView, unchanged from
// the material it replaces: unshaded, cull disabled, alpha blend,
// depth always written, and set_stack_order writes this material's
// render_priority. content_alpha replaces the albedo-alpha fade.

shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;

// ---- textures -------------------------------------------------------------
uniform sampler2D rest_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D face_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D badge_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

// ---- per card -------------------------------------------------------------
// uv_rect: xy = offset, zw = scale, in source-texture UV. Because the
// decode pipeline crops art to the card's aspect (prepare_face_image),
// production binds are the identity; the rects stay for the power-on
// overlay's discipline and any future fitted source.
uniform vec4 rest_uv_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 face_uv_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float dressed : hint_range(0.0, 1.0) = 0.0;
uniform int badge_mask = 0; // bit 0 favourite, bit 1 PuP
uniform float content_alpha : hint_range(0.0, 1.0) = 1.0;

// The PINemHi mark (brief §4.2): mark_state 0 none, 1 solid,
// 2 hollow, 3 struck. mark_color is the register's RESOLVED colour,
// computed on the CPU with RoomSpecs' own functions (the band colour
// for solid/hollow; pinemhi_struck_color(band) for struck), so this
// shader never re-derives a palette rule. mark_disc (the MARKWORD
// NC's "#1" medallion) swaps the badge rect for the disc rect and
// raises the corner radius to a full disc.
uniform int mark_state = 0;
uniform vec4 mark_color : source_color = vec4(0.28, 0.28, 0.36, 1.0);
uniform float mark_disc = 0.0;

// ---- shared layout (defaults; ClickableQuad asserts the same ------
// ---- values from its own constants when it mints the material) ----
// Card UV space: origin top-left, matching CardFace's pixel layout
// on the production face canvas (496x864 — the wall's only face
// size; _panel_face_px is assigned nowhere else). Badge pixel
// geometry: fav 62x62, top-right, 14 px in from the corner; PuP
// 84x48, top-left at (14,14); mark 156x48, bottom-left, 14 px in
// and 14 px up; the MARKWORD disc 54x54 at the same corner.
uniform vec4 badge_rect_fav = vec4(0.8468, 0.0162, 0.1250, 0.0718);
uniform vec4 badge_rect_pup = vec4(0.0282, 0.0162, 0.1694, 0.0556);
uniform vec4 mark_rect = vec4(0.0282, 0.9282, 0.3145, 0.0556);
uniform vec4 mark_disc_rect = vec4(0.0282, 0.9213, 0.1089, 0.0625);
// Atlas rects (256x96 atlas, one row): the favourite badge baked at
// pixel (33,17,62,62), the PuP badge at (150,24,84,48).
uniform vec4 atlas_rect_fav = vec4(0.1289, 0.1771, 0.2422, 0.6458);
uniform vec4 atlas_rect_pup = vec4(0.5859, 0.2500, 0.3281, 0.5000);
// Face pixel size, for the mark's pixel-true corners / border /
// strike (10 px radius, 3 px border, the composer's own numbers).
uniform vec2 face_px = vec2(496.0, 864.0);
// CardFace's ground colour: a sampled face is composited over it,
// so a source with alpha reads exactly as its capture did.
uniform vec4 ground_color : source_color = vec4(0.05, 0.05, 0.09, 1.0);
// Optional name-strip ground (brief §3.2: FLAT, the composer's
// (0.02, 0.02, 0.04, 0.88), height ART_STRIP_HEIGHT_PX / 864).
// Wall faces run with strip_height 0 — the nameplate Label3D
// carries the wall's names (brief §4.3); the strip stands here
// for any future dressed face that captions itself.
uniform float strip_height = 0.0;
uniform vec4 strip_color : source_color = vec4(0.02, 0.02, 0.04, 0.88);

// Sample one fitted source and composite it over the ground.
vec4 fitted(sampler2D tex, vec4 rect, vec2 card_uv) {
	vec2 suv = rect.xy + card_uv * rect.zw;
	vec4 c = texture(tex, clamp(suv, vec2(0.0), vec2(1.0)));
	return vec4(mix(ground_color.rgb, c.rgb, c.a), 1.0);
}

// Composite one atlas badge over `base`.
vec4 badge_over(vec4 base, vec2 card_uv, vec4 rect, vec4 arect) {
	vec2 local = (card_uv - rect.xy) / rect.zw;
	bool inside = all(greaterThanEqual(local, vec2(0.0))) && all(lessThanEqual(local, vec2(1.0)));
	vec4 b = texture(badge_atlas, arect.xy + clamp(local, vec2(0.0), vec2(1.0)) * arect.zw);
	float a = inside ? b.a : 0.0;
	return vec4(mix(base.rgb, b.rgb, a), base.a);
}

float seg_dist(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
	return length(pa - ba * h);
}

// The PINemHi mark badge: a rounded-rect SDF in face pixels.
// SOLID fills with mark_color; HOLLOW draws only the 3 px outline
// (the face shows through the interior — HOLLOWFIX); STRUCK fills
// with the resolved struck colour and draws the strike line (the
// composer's StrikeLine: (5, 0.60h) -> (w-5, 0.40h), width 4,
// colour (0.93, 0.93, 0.96)) over the ground, under the word.
vec4 mark_over(vec4 base, vec2 card_uv) {
	vec4 rect = mix(mark_rect, mark_disc_rect, mark_disc);
	vec2 rect_min = rect.xy * face_px;
	vec2 rect_size = rect.zw * face_px;
	vec2 px = card_uv * face_px;
	vec2 center = rect_min + rect_size * 0.5;
	vec2 half_size = rect_size * 0.5;
	float radius = mix(10.0, half_size.y, mark_disc);
	vec2 q = abs(px - center) - (half_size - vec2(radius));
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	float inside = 1.0 - smoothstep(-0.75, 0.75, d);
	vec4 c = base;
	if (mark_state == 1) {
		c = vec4(mix(c.rgb, mark_color.rgb, inside), c.a);
	} else if (mark_state == 2) {
		float border = inside * smoothstep(-3.75, -2.25, d);
		c = vec4(mix(c.rgb, mark_color.rgb, border), c.a);
	} else if (mark_state == 3) {
		c = vec4(mix(c.rgb, mark_color.rgb, inside), c.a);
		vec2 lp = px - rect_min;
		float sd = seg_dist(lp, vec2(5.0, rect_size.y * 0.60), vec2(rect_size.x - 5.0, rect_size.y * 0.40));
		float smask = (1.0 - smoothstep(1.5, 2.5, sd)) * inside;
		c = vec4(mix(c.rgb, vec3(0.93, 0.93, 0.96), smask), c.a);
	}
	return c;
}

void fragment() {
	vec2 uv = UV; // QuadMesh: (0,0) top-left on the +Z face

	vec4 rest = fitted(rest_tex, rest_uv_rect, uv);
	vec4 face = fitted(face_tex, face_uv_rect, uv);
	vec4 c = mix(rest, face, dressed);

	// Name-strip ground (dressed state only; off on the wall).
	if (strip_height > 0.0) {
		float in_strip = step(1.0 - strip_height, uv.y) * step(0.5, dressed);
		c.rgb = mix(c.rgb, strip_color.rgb, strip_color.a * in_strip);
	}

	// Badges and the mark ride the dressed face only.
	if (dressed > 0.5) {
		if ((badge_mask & 1) != 0) {
			c = badge_over(c, uv, badge_rect_fav, atlas_rect_fav);
		}
		if ((badge_mask & 2) != 0) {
			c = badge_over(c, uv, badge_rect_pup, atlas_rect_pup);
		}
		if (mark_state != 0) {
			c = mark_over(c, uv);
		}
	}

	ALBEDO = c.rgb;
	ALPHA = content_alpha;
}
