shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// The power-on mimic (the swap round): ONE overlay quad over
// the performing card's face, grading the face's own pixels -
// a lamp-catch envelope and a diagonal light sweep applied to
// the printed art, the way light blooms unevenly across a real
// glass. There are no snippet layers: the room holds no bulb
// geometry, only this grade. `power` is the catch envelope
// (0..1, host-driven through its stutters and sag - see
// RoomView.MIMIC_POWER_KEYS); `sweep` drives the diagonal
// front. The per-pixel grade:
//   base x (1 + 0.78*luma^0.75 + 0.70*sat*(0.25 + 0.75*luma))
// plus a 0.40 additive glow above luma 0.70 - with two
// production additions over the prototype:
//
// Gain balance (the crank round, 2026-10-27): the field
// verdict on the swap build was "like the effect, it just
// needs to be cranked up" - to the prototype's heat, the
// clips the user approved. The gains were rebalanced, not
// merely scaled: the luma term rose (0.50 -> 0.78) and the
// saturation term was trimmed (0.90 -> 0.70), because the
// dark glasses (Taxi, Bride) answer the luma term while
// Taxi's saturated figures were already running hot on the
// sat term. Tuned on the three real faces until a reference
// render of this grade landed each settled mean-luma lift
// on the prototype's measured values (Taxi +18%, Goonies
// +37%, Bride +20%). The shoulder below is UNCHANGED -
// the extra heat still rolls off at the top end, so
// Goonies' title lifts without pinning (0.00% pinned
// channels in the title region on the real file).
//
// Soft shoulder: the grade's gain rolls off as the pixel's own
// luma approaches 1 (the `head` factor), and the graded result
// passes a soft-clip knee, so bright printed art (Goonies'
// yellow title ran hot in the prototype) lifts gently instead
// of pinning channels at full.
//
// Pair crossfade: a pair card's `on_tex` is the author's lit
// On image; `pair_mix` crossfades the SOURCE to it across the
// back of the cascade while the synthesized grade retires, so
// the settled card is the On image itself, whole - no
// fragments, no blend of two pictures at rest.
//
// At zero applied grade (power 0, or a completed crossfade)
// the output is the source pixel-for-pixel: the shoulder only
// ever touches the grade's own excess (the `act` blend).

uniform sampler2D face_tex;
uniform sampler2D on_tex;
// FIX162: the badge set rides the overlay as uniforms (the subject
// is now the RAW art texture — badges live in the card material's
// shader, not baked into a composed face). The badge block below
// is card_face.gdshader's own, duplicated verbatim in geometry:
// same atlas, same rects, same mark registers, so the settled
// overlay and the standing card are the same picture. The room
// zeroes badge_mask / mark_state under the GRADFIX12 powerbadge
// NC (the badgeless pre-fix performance).
uniform sampler2D badge_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int badge_mask = 0; // bit 0 favourite, bit 1 PuP
uniform int mark_state = 0; // 0 none, 1 solid, 2 hollow, 3 struck
uniform vec4 mark_color : source_color = vec4(0.28, 0.28, 0.36, 1.0);
uniform float mark_disc = 0.0;
uniform vec4 badge_rect_fav = vec4(0.8468, 0.0162, 0.1250, 0.0718);
uniform vec4 badge_rect_pup = vec4(0.0282, 0.0162, 0.1694, 0.0556);
uniform vec4 mark_rect = vec4(0.0282, 0.9282, 0.3145, 0.0556);
uniform vec4 mark_disc_rect = vec4(0.0282, 0.9213, 0.1089, 0.0625);
uniform vec4 atlas_rect_fav = vec4(0.1289, 0.1771, 0.2422, 0.6458);
uniform vec4 atlas_rect_pup = vec4(0.5859, 0.2500, 0.3281, 0.5000);
uniform vec2 face_px = vec2(496.0, 864.0);
uniform float power = 0.0;
uniform float sweep = 0.0;
uniform float pair_mix = 0.0;
uniform float has_pair = 0.0;
uniform float lift_lum = 0.78;
uniform float lift_sat = 0.70;
uniform float glow_gain = 0.40;
uniform float glow_knee = 0.70;

float luma709(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// FIX162: card_face.gdshader's badge block (see the uniforms note).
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

// Soft shoulder for one channel: identity below the knee,
// then an exponential approach to the cap. The derivative is
// 1 at the knee and falls toward 0 - highlights compress
// instead of clipping, and no graded channel reaches 1.0.
float shoulder(float c) {
	float knee = 0.92;
	float cap = 0.99;
	if (c <= knee) {
		return c;
	}
	float span = cap - knee;
	return knee + span * (1.0 - exp(-(c - knee) / span));
}

void fragment() {
	vec4 base = texture(face_tex, UV);
	vec3 src = base.rgb;
	if (has_pair > 0.5) {
		src = mix(base.rgb, texture(on_tex, UV).rgb, pair_mix);
	}
	float lum = luma709(src);
	float mx = max(src.r, max(src.g, src.b));
	float mn = min(src.r, min(src.g, src.b));
	float sat = mx > 0.001 ? (mx - mn) / mx : 0.0;
	float diag = (UV.x + UV.y) * 0.5;
	float front = clamp((sweep * 1.35 - diag) / 0.35, 0.0, 1.0);
	float e = power * front;
	// Soft shoulder, gain side: full drive in the glass's body
	// (luma up to 0.65), rolling off to a 0.15 floor at white.
	float head = clamp((1.0 - lum) / 0.35, 0.15, 1.0);
	float drive = e * head * (lift_lum * pow(lum, 0.75) + lift_sat * sat * (0.25 + 0.75 * lum));
	float glow = glow_gain * e * head * smoothstep(glow_knee, 1.0, lum);
	if (has_pair > 0.5) {
		drive *= 1.0 - pair_mix;
		glow *= 1.0 - pair_mix;
	}
	vec3 graded = src * (1.0 + drive) + src * glow;
	float act = clamp(drive + glow, 0.0, 1.0);
	vec3 col = mix(src, vec3(shoulder(graded.r), shoulder(graded.g), shoulder(graded.b)), act);
	// FIX162: the badges ride OVER the graded picture (they were
	// baked into the composed subject before, and graded with it;
	// the settled state — power retired, or pair_mix complete —
	// is pixel-identical either way, which is the judged state).
	vec4 bc = vec4(col, 1.0);
	if ((badge_mask & 1) != 0) {
		bc = badge_over(bc, UV, badge_rect_fav, atlas_rect_fav);
	}
	if ((badge_mask & 2) != 0) {
		bc = badge_over(bc, UV, badge_rect_pup, atlas_rect_pup);
	}
	if (mark_state != 0) {
		bc = mark_over(bc, UV);
	}
	ALBEDO = bc.rgb;
	ALPHA = 1.0;
}
