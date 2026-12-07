class_name RoomView
extends Node3D

## The room: the planetarium drum (the graduation round,
## 2026-10-29 - the DOME prototype, field-approved across
## DOME1-DOME5, becomes PVLDS's room). The library stands on
## a spherical drum around the player: three bands on a
## sphere of WALL_RADIUS, column-major in the standing sort
## order, the drum swinging so the focused column faces the
## player. Around it, the furniture the wall always had: the
## control rail, the alphabet strip, the detail view, the
## SETUP panel and placard, the loading marquee, the
## Tournament Room's boards (which ride the drum at their
## own size), and the power-on mimic. One input model for
## every hand: the PointerRig (VR laser / mouse ray) plus
## gamepad-and-keyboard focus navigation over the same set
## of ClickableQuads.

signal setup_requested
signal setup_placard_dismissed ## the setup placard's BACK: Main closes the desk it opened alongside
signal setup_panel_scan_requested ## the SETUP panel's SCAN LIBRARY: Main owns the scan machinery
signal setup_panel_ipdb_requested ## CARDBACK/IPDBFIX: the SETUP panel's RE-APPLY IPDB DATA: Main re-applies the bundled snapshot to the cache (no fetch exists)
signal launch_requested(game: GameEntry, build: TableBuild) ## card Launch / detail Play - Main owns the launch + exit
signal exit_requested ## rail EXIT: Main disarms the watchdog and quits
signal art_prefetch_requested(games: Array) ## a page settled: Main's warmer should bring the neighbouring pages' art forward
signal tournament_refresh_requested ## the Tournament Room wants its boards (re)fetched: entering the view, or REFRESH pressed - Main owns the WoVP client
signal wovp_key_pasted(api_key: String) ## the SETUP panel's PASTE KEY read a key off the clipboard: Main saves it to the config
signal wovp_key_test_requested ## the SETUP panel's TEST KEY: Main validates the saved key and reports whose it is
signal wovp_submit_requested(challenge_id: String, photo_path: String) ## ROOMSUBMIT: the submit panel's SEND: Main runs the same two-step WoVP submission the desk runs (its refusals, its log, its boards refresh) and answers through set_wovp_submit_result
signal display_settings_changed ## a SETUP display dial turned (the starfield): Main persists the room's standing values to the config
signal pinemhi_watcher_toggled(on: bool) ## PINEMHI2 (Part B): the SETUP panel's PINEMHI WATCHER dial flipped: Main flips + saves the config's watcher-management toggle (the room never holds config)
signal edge_arrows_toggled(on: bool) ## FIX122: the SETUP panel's EDGE ARROWS dial flipped: Main flips + saves the config's edge-arrows toggle (the room never holds config)
signal vr_stick_scroll_toggled(on: bool) ## FIX160: the SETUP panel's VR STICKS SCROLL WALL dial flipped: Main flips + saves the config's vr_stick_scroll toggle (the room never holds config)
signal hold_resident_toggled(on: bool) ## FIX166: the SETUP panel's STAY IN VR dial flipped: Main flips + saves the config's hold_resident toggle (the room never holds config)
signal wall_motion_toggled(mode: String) ## FIX163: the SETUP panel's WALL MOTION dial flipped: Main flips + saves the config's wall_motion_mode (the room never holds config)

const PAGE_COLS: int = 4
const PAGE_ROWS: int = 3
const PAGE_SIZE: int = PAGE_COLS * PAGE_ROWS
static var WALL_RADIUS: float = 3.60 ## OPTIMIZE round: 3.40 -> 3.60, locked by Chris, fixed, no dial. GRADFIX5 (item 4) history: the wall pushed back a step from the dome's 3.05 (the user's ask: "push back a bit, fit a few more cards into your central vision"). +0.35 m (+11%): the census's wall measure reads the centre card at 10.72 degrees across against 11.98 on the old radius (same arithmetic both sides), the air between columns grows from ~1.5 to ~2.8 degrees, and every drawn column's frame overflow shrinks - while the column CENTRES stay pitch-fixed at 13.5 degrees, so the step buys size and air, not new columns. The step is also item 1's headroom: the flush book floats 0.30 proud of a 3.40 wall - 3.10 from the eye, the old wall's own distance - so the full-height page spans inside its band pitch. Cards keep their physical size; everything seated on the wall (book, fins, tournament block, pop) derives from this one value and re-seats with it. A static, not a const, so the harness's oldwall NC can restore the shipped geometry wholesale.
static var WALL_LIFT: float = 0.06 ## GRADFIX5 (item 4): the wall's rise with its push-back - the seats ride a sphere around the eye, so the farther wall's bottom band hangs lower; the lift keeps its labels and nameplates on the heights the field-passed build held them at (the census's floor datum is the retired floor slab's old surface).
const EYE: Vector3 = Vector3(0.0, 1.25, 0.0)
const FILTERS: Array[String] = ["all", "vr", "favorites", "recents", "new"]
const FILTER_LABELS: Dictionary = {"all": "ALL", "vr": "VR", "favorites": "FAVORITES", "recents": "RECENTS", "new": "NEW"}
const SORTS: Array[String] = ["name", "year", "manufacturer", "designer"]
const SORT_LABELS: Dictionary = {"name": "NAME", "year": "YEAR", "manufacturer": "MAKER", "designer": "DESIGNER"}

# ------------------------------------------------------- the load wait (FIX138)
## The load wait's face is the room itself, at rest. Two
## abolitions stand here, both Chris's rulings: the fact-
## sheet marquee (year, designer, IPDB fact lines in flying
## letters) was abolished 2026-11-17 - the text had no honest
## utility left - and the hyperspace warp that replaced it
## (FIX131's streaks and spin, FIX133's near volume and its
## hold-until-focus-lock) was abolished 2026-11-18 after its
## field trial: the disconcerting won. What remains is what
## stood before both: the player sits in the room, controls
## locked, the wall at full presence, the plain starfield
## drifting at its standing rate, until the table comes up.
## No loading text returns with the warp's removal - the
## wait's only words are the banner's standing note.

## Card pop-out (Chris, 2026-10-22): the card under the pointer -
## or holding gamepad/keyboard focus - lifts off the wall toward
## the viewer with depth from its neighbours. Only the one card
## is ever popped; focus loss settles it back flush.
const POP_OUT_DISTANCE: float = 0.15 ## metres off the shelf at full pop
const POP_OUT_SCALE: float = 1.04 ## card scale at full pop (DOME5's trim: 1.08 -> 1.04 so the popped frame's top clears the label above - see the dome constants below)
const POP_OUT_SEC: float = 0.15 ## the pop's core travel time, seconds: the spring below reaches ~90% home in this span (its soft landing tail runs a little longer - GRADFIX10 item 2)
const POP_SPRING_TAU: float = 0.055 ## the pop spring's time constant (GRADFIX10 item 2 - see _update_pop): the critically damped spring that replaced the fixed linear ramp whose visible frame count collapsed with frame pacing
const POP_MAX_STEP_SEC: float = 1.0 / 30.0 ## the pop's per-frame step clamp (GRADFIX10 item 2): a hitch frame may slow the pop, never skip its poses - the spring integrates at most this much time per frame

## Card proportions (the graduation round): the drum's cards
## stand at the prototype's proven size - CARD_SIZE below,
## portrait, the author screenshot's own shape (aspect
## ~0.562). The old wall's median-aspect grid tune and the
## pop's true-aspect width grow are RETIRED with the wall:
## the dome's pop is one uniform scale (DOME5's clearance
## proof was measured against exactly that), and a uniform
## grid is what lets 300+ cards share one shelf geometry.

## Power-on (the swap round, 2026-10-27): the snippet-layer
## cascade is RETIRED - four field ghosts in a row were one
## more value of the file's own taxonomy the compositor did
## not honor (solenoid flashers held as lamps, animation
## frames stacked, GI circuit washes, transparent quads
## sorting in camera order), and the stack is deleted, not
## dormant. What performs now is the MIMIC: one shader quad
## over the focused card's face, grading the face's own
## pixels through a lamp-catch envelope and a diagonal
## sweep (ui/mimic_power.gdshader) - the power-on the mimic
## prototype proved on the real Taxi, Goonies and Bride
## faces, with a soft shoulder added so bright printed art
## cannot clip. A pair card crossfades the whole picture to
## the author's On image instead; its settled state carries
## no synthesized grade. Every face class gets the same
## performance - B2S, embedded, sidecar, title card -
## because the shader samples the face the card already
## wears, and no extraction or file work happens on focus.
## One card ever performs; focus leaving restores the
## plain face. No audio. Every feel knob is a constant
## here or a uniform default in the shader.
const POWER_SETTLE_SEC: float = 0.2 ## focus must rest this long before the power-on starts
const POWER_CASCADE_SEC: float = 1.05 ## the power-on's full run, seconds
const MIMIC_SHADER: Shader = preload("res://ui/mimic_power.gdshader")
## The catch envelope's keyframes [seconds, power]: three
## stuttering catches across 0.06-0.27 s, a sag dip to 0.62
## at 0.34 s, full by 0.48 s, held to the cascade's end.
## Read by mimic_power_at - the prototype's proven curve.
const MIMIC_POWER_KEYS: Array = [
	[0.0, 0.0], [0.06, 0.50], [0.10, 0.15], [0.16, 0.68],
	[0.21, 0.30], [0.27, 0.88], [0.34, 0.62], [0.48, 1.0],
	[1.05, 1.0],
]
const MIMIC_SWEEP_SEC: float = 0.79 ## the diagonal sweep front completes at this cascade second
const PAIR_MIX_T0: float = 0.40 ## cascade second where a pair card's crossfade to its On image begins (it completes at the cascade's end)

## Page slide (the bumper feel round, 2026-10-24 - Chris, on the
## bumper flip: "it snaps to next wall, which is great, its fast,
## but i need some kind of visual doodad, a quick blur or
## something"). A page change rides a short out-and-back yaw of
## the whole wall around the player's vertical axis: the wall
## glides toward the travel direction (NEXT sweeps the content
## leftward, PREV the mirror), the page content swaps at the far
## point, and the wall glides back to exact rest - about a
## quarter second end to end, the state change itself landing in
## one frame at the far point. The rail never rides the slide:
## it is furniture and stands still (see _apply_rail_textures).
## The alphabet strip (the letter-jump round, 2026-10-27 -
## Chris: "a way to quickly get to a specific letter in the
## list of titles", with his addition: "an extra slot for
## games that start with THE (or are missing THE)"). A row of
## letter slots riding under the control rail - furniture,
## like the rail: built once, persistent across rebuilds,
## dressed from its own texture cache. A letter files by its
## sort title (LetterIndex: a leading "The " drops, the
## matcher's own convention), so The Addams Family lives
## under A. Letters with no games in the current filter's set
## render dim and are not stops at all. Picking a letter
## quietly switches to title sort and lands the wall on that
## letter's first page, focus on its first card. The THE slot
## (and "#" for the number/symbol starters, laid out only
## when the library holds one) is a NET, not a move: it shows
## exactly its games, sorted by the word after "The", and the
## games keep their own letters - picking any letter exits
## the net at that letter. The strip is its own focus country
## beside the rail's: sideways travel walks the strip's own
## order, and the two rows trade places only vertically.
const STRIP_Y: float = 0.045 ## the strip row's height (the rail rides at 0.225 above it). GRADFIX6 (Console pass 2): lowered from 0.0825 for vertical air - see the Console block below for the gap arithmetic and the status-plate sight-line check.
const STRIP_Z: float = -1.62 ## the rail's depth: the strip is rail furniture
## The Console bar (GRADFIX5 item 3, the user's pick - variant
## A of the bar mocks: "the current bar, disciplined - pulled
## in"): the whole desk rail tightened to ~70% of its former
## span. The rail's tiles carry widths x0.72 with the gaps
## closed 0.035 -> 0.018 and the tile height 0.15 -> 0.135
## (see _build_rail); the strip's pads condense to sit WITHIN
## the bar's new span (0.095 -> 0.080 wide, THE 0.21 -> 0.175,
## height 0.13 -> 0.10, gap 0.014 -> 0.010); the status plate
## slims to one line tucked under the bar (see
## _build_status_line). Nothing is dropped and no behaviour
## changes - focus laws, bumper anchors, THE-as-net, the
## pager all ride the same quads; only the furniture's
## measurements moved. Faces render on fixed canvases, so a
## smaller quad carries proportionally smaller type - the
## mock's discipline, not a font change. The pre-fix wide
## bar stands behind the harness's negative-control seam
## (PVLDS_GRADFIX5_NC=widebar) so the census's console leg
## can fail against it by name.
##
## Console pass 2 (GRADFIX6 item 4, the GRADFIX5 field
## verdict: "in the headset the bar is almost, not quite,
## all in view" + more air between the rows + slimmer
## tiles): the rail tightens once more, widths x0.90 on the
## GRADFIX5 defs - span 2.964 -> 2.687 m. At the rail's
## depth (z -1.62 from the eye) that span's total angular
## width is 2*atan(1.3435/1.62) = 79.3 degrees, against
## 84.9 degrees for GRADFIX5's 2.964 and 105.0 for the
## pre-Console 4.225 - the ends pull ~2.8 degrees a side
## toward the centre of the view. Tiles slim too:
## RAIL_TILE_H 0.135 -> 0.115, strip pads 0.100 -> 0.085
## tall and a hair narrower (letters 0.080 -> 0.078, THE
## 0.175 -> 0.170), so the strip's span (2.546 m with "#"
## laid out) still sits inside the rail's. The strip row
## moves DOWN for air (STRIP_Y 0.0825 -> 0.045; the rail
## cannot move up - its top edge is census-bound against
## the bottom-band labels): rail bottom 0.1675 (centre
## 0.225, tile 0.115) minus strip top 0.0875 (centre
## 0.045, pad 0.085) leaves a 0.080 m gap, 3.2x the
## GRADFIX5 rows' 0.025. The status plate does NOT move:
## at its seat (y 0.09, z -1.30) its top edge rides at
## 40.6 degrees of depression from the eye, while the
## lowered strip's bottom edge rides at 37.6 - a 3.0
## degree sight-line clearance, and the two never share
## ground. The widebar NC still restores the PRE-Console
## bar wholesale (4.225 m), so it still convicts pass 2
## by name. Nothing dropped at pass 2: 12 rail stops, 28
## strip slots (A-Z, THE, #) - bar_state counts them.
## GRADFIX8 (item 6, Chris's order) drops the two pager
## stops from the rail: TEN entries stand from here
## (bar_state's rail_stops reads 10), span 2.417 m; the
## page readout stays (see _build_rail).
## GRADFIX11 (Chris's order): ELEVEN entries stand from
## here (bar_state's rail_stops reads 11), span 2.591 m -
## the NEW filter tile joins the rail beside RECENTS.
const STRIP_LETTER_SIZE: Vector2 = Vector2(0.076, 0.085) ## GRADFIX8 (item 6): letters 0.078 -> 0.076 and STRIP_GAP 0.010 -> 0.006 - the pager removal shortens the rail to 2.417 m, and the strip condenses the last hair (span 2.546 -> 2.384 m) so the Console law - the strip sits WITHIN the rail's span - survives the tightening instead of being amended away
const STRIP_THE_SIZE: Vector2 = Vector2(0.170, 0.085)
const STRIP_GAP: float = 0.006
const STRIP_LETTER_SIZE_WIDE: Vector2 = Vector2(0.095, 0.13) ## the pre-Console strip (the widebar NC's restore)
const STRIP_THE_SIZE_WIDE: Vector2 = Vector2(0.21, 0.13)
const STRIP_GAP_WIDE: float = 0.014
const RAIL_TILE_H: float = 0.115 ## the Console rail's tile height, pass 2 (GRADFIX5 0.135, pre-Console 0.15)
const RAIL_GAP: float = 0.018 ## the Console rail's inter-tile gap (pre-Console 0.035)
## GRADFIX14 (item 1, Chris's order): the rail's per-tile
## boxes are REPLACED by one machined graphite strip - "no
## individual boxes, it looks like a mess. One long strip
## with the category sections, made to look like buttons.
## when you highlight one, it pops up 3d and sinks back down
## when you move on by." Chris's mock pick: Machined Strip,
## GRAPHITE (see RoomSpecs' STRIP_* palette, hex for hex
## from the chosen mock). The strip keeps the shipped rail's
## exact sections, order, relative widths, labels, seat,
## span (2.591 m) and height: the sections sit CONTIGUOUS
## (no gaps - the old 0.018 m gaps are absorbed into the
## sections at their shipped proportions), seams are ETCHED
## into the bar's face between sections, and ONE continuous
## backing bar (the same graphite, a hair behind the faces)
## guarantees the bar reads whole even while a section is
## lifted off it. Focus lifts exactly one section toward
## the viewer on the pop spring's discipline (see
## _update_rail_lift). The tileboxes NC
## (PVLDS_GF14_NC=tileboxes - the same env var as item 3's
## grammar seams, a distinct value) restores the shipped
## per-tile boxes wholesale - gaps, button faces, frames, no
## bar, no lift - so the machined-strip census legs fail
## by name.
const RAIL_STRIP_LIFT: float = 0.032 ## the focused section's rise toward the viewer, metres (the mock's ~5 px lift at its bar's scale, translated: ~28% of the bar's height, in the pop spring's character - proud enough to read as the bar's own material rising, far short of the cards' 0.15 pop)
const RAIL_STRIP_PX_PER_M: float = 1800.0 ## the strip faces' render density: each section renders at its own aspect (no stretch - the shipped tiles stretched one 512x150 canvas over every width), 207 px tall for the 0.115 bar

## ------------------------------------------------------------ the drum
## The dome's geometry, ported from the field-approved
## prototype (pvlds-dome-prototype, DOME1-DOME5) number for
## number: cards on a sphere of WALL_RADIUS around EYE, in
## three bands; consecutive games run along the TOP band,
## then the middle, then the bottom (column-major: a game's
## column is its index along its band). Only the columns
## within VISIBLE_HALF_COLUMNS of the focused column are
## drawn - the shelf is long (his ~356 games make ~119
## columns, ~1600 degrees of arc) and its ends stand bare
## (the DOME3 bookend fins were removed at GRADFIX8 item 5).
const ROW_ELEVATIONS: Array[float] = [25.0, 5.0, -15.0] ## band elevations in degrees: top, middle, bottom
const ANGLE_STEP_DEG: float = 13.5 ## column pitch, degrees
const VISIBLE_HALF_COLUMNS: int = 10 ## drawn columns either side of the focused column
const CARD_SIZE: Vector2 = Vector2(0.62, 1.08) ## the card face, metres - the author screenshot's portrait shape
const CARD_FRAME_SIZE: Vector2 = Vector2(0.68, 1.10) ## the frame quad behind the face (DOME5's trimmed height)
const CARD_FACE_PX: Vector2i = Vector2i(496, 864) ## the production card-face size (GRADFIX19 restores it: GF18-HALFRES halved it to 248x432 as a diagnostic only - that variable never ships); card faces render at the card's own aspect (0.574)
## GRADFIX8 (item 4): the tournie border - a live-challenge
## card's animated ring, standing OUTSIDE the card's own
## frame (0.68 x 1.10) with a small air gap, inside the
## shelf's pitches (13.5 deg columns = 0.80 m of arc and
## 20 deg bands = 1.19 m at WALL_RADIUS, against the
## border's 0.75 x 1.16). One ring quad per card, parented
## to the card's flip pivot (see _make_card_nodes), drawn
## by the shared shader below: the ring is the type colour
## (RoomSpecs.challenge_type_color of the SOONEST-CLOSING
## live challenge on that game - see tourney_border_map),
## and two sheen heads travel its perimeter off the
## engine's TIME, so the motion costs zero per-frame CPU
## per card and never gates input. Everything else about
## the card is untouched (the scenery-quiet / headline-loud
## law: the border IS the headline).
const TOURNEY_BORDER_OUTER: Vector2 = Vector2(0.75, 1.16) ## the ring quad's size, metres
const TOURNEY_BORDER_INNER: Vector2 = Vector2(0.69, 1.11) ## the ring's inner cut, metres (stroke 0.030 sides / 0.025 top-bottom)
const TOURNEY_BORDER_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;
uniform vec3 border_color : source_color = vec3(0.15, 0.30, 0.55);
uniform float global_alpha = 1.0;
uniform vec2 outer_size = vec2(0.75, 1.16);
uniform vec2 inner_size = vec2(0.69, 1.11);
void fragment() {
	vec2 v = (UV - 0.5) * outer_size;
	vec2 hv = outer_size * 0.5;
	vec2 hi = inner_size * 0.5;
	if (abs(v.x) < hi.x && abs(v.y) < hi.y) {
		discard;
	}
	float W = outer_size.x;
	float H = outer_size.y;
	float P = 2.0 * (W + H);
	float nx = abs(v.x) / hv.x;
	float ny = abs(v.y) / hv.y;
	float d;
	if (nx > ny) {
		if (v.x > 0.0) {
			d = W + (v.y + hv.y);
		} else {
			d = 2.0 * W + H + (hv.y - v.y);
		}
	} else {
		if (v.y < 0.0) {
			d = v.x + hv.x;
		} else {
			d = W + H + (hv.x - v.x);
		}
	}
	float head = mod(TIME * 0.45, P);
	float cd = abs(d - head);
	cd = min(cd, P - cd);
	float head2 = mod(head + P * 0.5, P);
	float cd2 = abs(d - head2);
	cd2 = min(cd2, P - cd2);
	float sheen = smoothstep(0.17, 0.0, cd) + 0.75 * smoothstep(0.17, 0.0, cd2);
	float breathe = 0.94 + 0.06 * sin(TIME * 1.7);
	vec3 col = border_color * breathe;
	col = mix(col, vec3(1.0), clamp(sheen, 0.0, 1.0) * 0.8);
	col += vec3(sheen * 0.12);
	ALBEDO = col;
	ALPHA = global_alpha;
}
"""
const LABEL_STRIP_Y: float = -0.30 ## the nameplate strip's centre, card-local metres (DOME5: raised from -0.47)
const LABEL_STRIP_SIZE: Vector2 = Vector2(0.62, 0.135) ## the nameplate's dark plate behind the title
const LABEL_PIXEL_SIZE: float = 0.0024 ## the title Label3D's world scale (the prototype's)
const LABEL_FONT_SIZE: int = 30
const LOADING_STRIP_H: float = 0.105 ## FIX139: the LOADING marker's plate height, metres - a little sign at the launching surface's bottom
const LOADING_FONT_SIZE: int = 34 ## FIX139: the marker's type size - the nameplate's conventions, a step larger for a one-word read
const LABEL_WIDTH_PX: float = 246.0 ## wrapped-title width: a long name takes up to four lines inside the plate's column (246px = 0.590 m of ink on the 0.62 m card - the block stands inside its own card with margin; was 255 = 0.612 m, its right edge flush with the silhouette - GRADFIX2 item 1)
## The swing: the drum eases to the focused column on a cubic
## ease-out; the duration grows with the travel (a letter
## jump's full-alphabet swing caps at 0.72 s) and input is
## NEVER gated by the motion - every step retargets from the
## drum's current angle (the prototype's speed-gate law).
const SWING_MIN_SEC: float = 0.16
const SWING_MAX_SEC: float = 0.72
## OPTIMIZE finish (hold cadence): after a swing lands, the
## drum rests this long before a QUEUED hold-repeat step may
## fire - the pause that makes a hold read as a train of
## discrete steps (settle plateaus between steps) instead of
## one blended glide. Only hold-repeats queue; taps and
## jumps retarget immediately, as they always have.
const STEP_REST_SEC: float = 0.10
## How soon the poll re-checks a queued hold-repeat step
## while it waits for the drum to land and rest.
const STEP_QUEUE_RECHECK_SEC: float = 0.03
## OPTIMIZE round: the SMOOTH driver is deleted - STEPPED (the
## spring above) is the only gait, and its constants die with it.

## Stage B - the background stack (all WORLD-LOCKED; see
## _build_background) and the focused card's flip.
const BG_STAR_RADIUS: float = 30.0 ## the starfield shell's radius around the eye
## (The orbit ring's radius const went with the ring -
## GRADFIX4 item 5e removed it, and the wireframe shell's
## radius const went with the shell - GRADFIX9 removed it;
## see _build_background.)
const HAZE_FLOOR: float = 0.45 ## the far window columns' dim floor (see _haze_for)
## The card flip (GRADFIX6 item 1 - Chris's design, back to
## the original concept after the wing/book line died in the
## GRADFIX5 field verdict: "the book look ain't working...
## still off-center, still butting into table art's
## business"): Y flips the focused card IN PLACE - the art
## face in front, the info the wing/book used to carry on
## the card's own back (RoomSpecs.wing_spec in the library,
## the TR3 board spec in the Tournament Room). The wing,
## the book, the hinge, the borrowed slots and the board's
## free-slot seating are DELETED: a card's back has no side
## to get wrong, covers no neighbour at any point of the
## motion (at mid-flip the card is edge-on inside its own
## slot), and never leaves its seat. The flip is a rotation
## about the card's own vertical centre axis on the quad's
## flip pivot (see ClickableQuad), at FLIP_SEC for the full
## half-turn - quick, neat, one clean ease (Chris: "earn a
## bagel on the quick, neat flip"). Input is never gated by
## the flip: the animation is cosmetic, presses land on the
## standing state. The NC seam PVLDS_GRADFIX6_NC=noflip
## makes Y inert, so the flip legs fail by name.
const FLIP_SEC: float = 0.30 ## the flip's full half-turn, seconds
## The starfield shaders (GRADFIX4 item 5, the sky pass): the
## field is computed from the fragment's DIRECTION in the
## shell's local space, hashed over 3D cells - never from the
## sphere's UV. The old UV grid pinched every cell into the
## poles (his field capture: looking straight up, the stars
## swirled into a point) and drew soft smoothstep blobs (his
## direction: pinpoint stars, small and hard). A direction
## field has no poles: density stays even looking straight
## up or down, the shell fully surrounds the viewer by
## construction, and a star is a hard pinpoint - a tight
## smoothstep whose edge is a fraction of its radius. The
## vertex stage carries the local position out; the shells
## are centred on the eye, so the normalized position IS the
## look direction.
const BG_STAR_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;
uniform vec4 deep_color : source_color = vec4(0.006, 0.008, 0.018, 1.0);
uniform float cells = 120.0;
uniform float density = 0.30;
uniform float star_radius = 0.10;
uniform float brightness = 0.9;
varying vec3 local_pos;
void vertex() {
	local_pos = VERTEX;
}
vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}
void fragment() {
	vec3 dir = normalize(local_pos);
	vec3 p = dir * cells;
	vec3 cell = floor(p);
	vec3 f = fract(p) - 0.5;
	vec3 h = hash33(cell);
	vec3 spos = (hash33(cell + 19.19) - 0.5) * 0.72;
	float d = length(f - spos);
	float star = smoothstep(star_radius, star_radius * 0.35, d) * step(density, h.x);
	float shade = 0.5 + 0.5 * h.y;
	vec3 col = deep_color.rgb + vec3(0.90, 0.93, 1.0) * star * shade * brightness;
	// The milky band rides the direction's height now, not
	// the UV - it circles the room's equator at every yaw.
	float band = exp(-pow(dir.y * 3.2, 2.0));
	col += vec3(0.016, 0.021, 0.038) * band;
	ALBEDO = col;
}
"""
## The near star shell's shader: the same direction field,
## drawn stars-only (no sky of its own) so the far shell shows
## through between its nearer, brighter, sparser pinpoints -
## the two shells at 30 m and 12 m are the starfield's depth:
## under any head motion the layers parallax against each
## other (the wireframe shell that used to sit between
## them at 14 m was removed in GRADFIX9), and under
## the LAYERED dial both shells
## DRIFT on their own world-space rotations (see
## _update_background) - near faster than far, so a head turn
## sweeps both across the view opposite the turn, the near
## layer sweeping faster: direction-correct parallax, the
## user's own test for the drift.
const BG_STAR_NEAR_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;
uniform float cells = 52.0;
uniform float density = 0.42;
uniform float star_radius = 0.13;
uniform float brightness = 1.0;
varying vec3 local_pos;
void vertex() {
	local_pos = VERTEX;
}
vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}
void fragment() {
	vec3 dir = normalize(local_pos);
	vec3 p = dir * cells + vec3(37.7, 91.3, 53.1);
	vec3 cell = floor(p);
	vec3 f = fract(p) - 0.5;
	vec3 h = hash33(cell);
	vec3 spos = (hash33(cell + 19.19) - 0.5) * 0.72;
	float d = length(f - spos);
	float star = smoothstep(star_radius, star_radius * 0.35, d) * step(density, h.x);
	// No blend, no alpha: the shell is opaque and DISCARDS
	// every fragment that is not a star, so the far field
	// shows through the holes with plain depth. (The first
	// cut blended with a depth render mode the Compatibility
	// renderer refuses, so the shell never compiled there.)
	if (star < 0.35) {
		discard;
	}
	float shade = 0.55 + 0.45 * h.y;
	ALBEDO = vec3(0.90, 0.93, 1.0) * (star * shade * brightness);
}
"""
## The drift (GRADFIX4 item 5d): each star shell rotates
## about the viewer in WORLD space at its own slow angular
## speed - the near shell faster - so the field reads as
## floating through space and a head turn sweeps both layers
## across the view opposite the turn at their true relative
## rates. Positive rotation about +Y carries the forward
## stars leftward across the view: the room drifts rightward
## through the field. One steady direction, always; the
## drift never gates input, never moves the drum, pauses
## nothing. Only the LAYERED dial drifts - FLAT is a single
## static layer, OFF is none (see _update_background).
const BG_DRIFT_FAR_DEG: float = 0.20 ## the far shell's world-space drift, degrees per second
const BG_DRIFT_NEAR_DEG: float = 0.45 ## the near shell's world-space drift, degrees per second (faster: it is nearer)
## The pre-GRADFIX4 UV-grid star shaders, kept ONLY behind
## the sky NC (PVLDS_BG_NC=uv): the UV field pinches into the
## poles and draws soft blobs, so the sky legs (zenith,
## pinpoint) fail against it by name. Never shipped live.
const BG_STAR_SHADER_UV: String = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;
uniform vec4 deep_color : source_color = vec4(0.006, 0.008, 0.018, 1.0);
uniform vec2 grid_size = vec2(220.0, 110.0);
uniform float density = 0.82;
uniform float star_radius = 0.16;
uniform float brightness = 0.85;
float cell_hash(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}
void fragment() {
	vec2 cell = floor(UV * grid_size);
	vec2 f = fract(UV * grid_size) - 0.5;
	float h = cell_hash(cell);
	vec2 star_pos = vec2(cell_hash(cell + 19.19), cell_hash(cell + 47.47)) - 0.5;
	float d = length(f - star_pos * 0.72);
	float star = smoothstep(star_radius, 0.0, d) * step(density, h);
	float shade = 0.55 + 0.45 * cell_hash(cell + 91.31);
	vec3 col = deep_color.rgb + vec3(0.90, 0.93, 1.0) * star * shade * brightness;
	ALBEDO = col;
}
"""
const BG_STAR_NEAR_SHADER_UV: String = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;
uniform vec2 grid_size = vec2(120.0, 60.0);
uniform float density = 0.86;
uniform float star_radius = 0.26;
uniform float brightness = 1.0;
float cell_hash(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}
void fragment() {
	vec2 cell = floor(UV * grid_size) + vec2(37.7, 91.3);
	vec2 f = fract(UV * grid_size) - 0.5;
	float h = cell_hash(cell);
	vec2 star_pos = vec2(cell_hash(cell + 19.19), cell_hash(cell + 47.47)) - 0.5;
	float d = length(f - star_pos * 0.72);
	float star = smoothstep(star_radius, 0.0, d) * step(density, h);
	if (star < 0.35) {
		discard;
	}
	float shade = 0.55 + 0.45 * cell_hash(cell + 91.31);
	ALBEDO = vec3(0.90, 0.93, 1.0) * (star * shade * brightness);
}
"""
const BG_STAR_NEAR_RADIUS: float = 12.0 ## the near star shell's distance (the far shell rides BG_STAR_RADIUS, 30)

## The STARFIELD round: LAYERED is no longer the two shells.
## Chris's words: "more depth, as far out to infinity as you
## can get... more like a snow globe than a starfield" - the
## two shells were two findable surfaces. LAYERED now stands
## a continuous VOLUME of real star positions: bands of
## stars on log-spaced radii from just outside the wall
## (3.60 m) out to hundreds of metres, each band a MultiMesh
## of small quads facing the eye, placed once at build and
## never touched per frame. Apparent size and brightness
## attenuate along the same log scale, so the far field
## dissolves into black below perception - infinity is the
## ABSENCE of a far wall, not a farther one. Each band
## drifts about +Y at its own rate, log-interpolated
## between the standing drift endpoints (near BG_DRIFT_
## NEAR_DEG, far BG_DRIFT_FAR_DEG): drift depth-scaled by
## construction, one rotation increment per band per frame,
## zero per-frame allocation (the interface-speed gate).
## FLAT keeps the two shells' code exactly as it stood -
## the far shell alone, static; OFF stands nothing. Behind
## the volume a backdrop sphere carries ONLY the far
## shell's deep colour and milky band (no stars of its
## own), so the room's dark enclosure survives with no
## star-bearing surface in it. The legacy seams: PVLDS_BG_
## NC=shells stands the two old shells in layered instead
## of the volume (the starfield smoke's NC); =uv keeps its
## GRADFIX4 meaning on that same legacy set.
const BG_VOLUME_RADII: Array[float] = [4.6, 7.5, 12.1, 19.6, 31.8, 51.5, 83.5, 135.0, 219.0, 350.0] ## the volume's band radii in metres, near to far (log-spaced, ratio ~1.62)
const BG_VOLUME_COUNT_BASE: float = 520.0 ## stars on the innermost band; a band's count grows as radius^BG_VOLUME_COUNT_GROWTH
const BG_VOLUME_COUNT_GROWTH: float = 0.38
const BG_VOLUME_STAR_DEG: float = 0.21 ## a near star's angular diameter in degrees; shrinks mildly with depth (BG_VOLUME_FAR_SHRINK at the far edge)
const BG_VOLUME_FAR_SHRINK: float = 0.55 ## the far edge's angular-size factor (brightness falls to BG_VOLUME_FAR_DIM on the same scale)
const BG_VOLUME_FAR_DIM: float = 0.38 ## the far edge's brightness factor
const BG_VOLUME_TINT: Color = Color(0.90, 0.93, 1.0) ## the shells' star tint, carried into the volume's instance colours
## FIELDPASS (item 1): a star is a POINT, not a tile. Chris's
## verdict on the shipped volume: "extra depth is nice, but
## stars are to square" - each star was a flat filled quad.
## The star shader now draws a radial falloff inside the
## quad (bright core, edge dissolving to transparent), and
## the quad spreads wider than the old tile (BG_VOLUME_
## POINT_SPREAD) so the falloff's lit core keeps the old
## pinpoint's apparent size. Per-star tints join the shade:
## overwhelmingly near-neutral white, a faint warm and a
## faint blue minority - his reference photo's own mix
## (ngc503_LRGB_large.jpg: round points, wide size spread,
## soft glow on the bright ones, subtle colour differences).
const BG_VOLUME_POINT_SPREAD: float = 1.45 ## the star quad's size factor under the falloff (the NC seam "squares" restores 1.0 with the flat shader)
const BG_VOLUME_TINT_NEUTRAL: Color = Color(1.0, 1.0, 1.0) ## most stars: neutral white (exactly neutral - the tint census classifies by channel difference)
const BG_VOLUME_TINT_WARM: Color = Color(1.0, 0.87, 0.72) ## a faint warm minority
const BG_VOLUME_TINT_BLUE: Color = Color(0.80, 0.88, 1.0) ## a faint blue minority
const BG_BACKDROP_RADIUS: float = 500.0 ## the starless backdrop's distance - beyond the far band, inside the cameras' far plane
## The backdrop's shader: the far shell's sky WITHOUT its
## stars - the same deep colour, the same milky band
## circling the equator, nothing a head turn can find an
## edge on.
const BG_BACKDROP_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;
uniform vec4 deep_color : source_color = vec4(0.006, 0.008, 0.018, 1.0);
varying vec3 local_pos;
void vertex() {
	local_pos = VERTEX;
}
void fragment() {
	vec3 dir = normalize(local_pos);
	float band = exp(-pow(dir.y * 3.2, 2.0));
	vec3 col = deep_color.rgb + vec3(0.016, 0.021, 0.038) * band;
	ALBEDO = col;
}
"""
## A volume star's shader (FIELDPASS item 1): the instance
## colour IS the star's light (the MultiMesh writes tint x
## brightness per star); the radial falloff inside the quad
## makes it a round point - a saturated core, then a soft
## shoulder dissolving to transparent at the quad's edge,
## so no square boundary can read at any band's size. The
## quad faces the eye by its instance basis (see
## _build_star_volume), so no billboarding runs per frame.
## Alpha blends and writes NO depth: a star's soft edge
## never occludes the star behind it, and the opaque room
## (cards, backdrop) still depth-tests it correctly.
const BG_VOLUME_STAR_SHADER: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
void fragment() {
	vec2 centred = (UV - vec2(0.5)) * 2.0;
	float d = length(centred);
	float shoulder = 1.0 - smoothstep(0.0, 1.0, d);
	float a = pow(shoulder, 1.6);
	float core = 1.0 - smoothstep(0.0, 0.38, d);
	a = clamp(a + core * 0.35, 0.0, 1.0);
	ALBEDO = COLOR.rgb;
	ALPHA = a;
}
"""
## The pre-FIELDPASS star shader, kept only behind the
## PVLDS_FIELDPASS_NC=squares seam: the flat filled square.
const BG_VOLUME_STAR_SHADER_FLAT: String = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;
void fragment() {
	ALBEDO = COLOR.rgb;
}
"""

## The Launch button's seat on a card: the dome face carries
## NO name strip inside it (the nameplate rides on the card),
## so the button sits in the card's lower third, below the
## nameplate (the standard plate's bottom edge is at
## card-local y = -0.3675; the button's top edge at -0.4025).
## A card whose title wraps long grows its plate down over
## that seat (a four-line block bottoms at -0.502); its
## button moves to the card's top instead (PANEL_LAUNCH_Y_TOP)
## - the plate never shares ground with the button, on any
## card, by construction (see _make_card_nodes).
## GRADFIX13 (item 2): the Launch plinth is STRIPPED - these
## constants now serve only the plinth NC seam, which mints
## the buttons on their old seats so the strip's census can
## convict them. No shipped code seats a button by them.
const PANEL_SIZE: Vector2 = CARD_SIZE
const PANEL_LAUNCH_SIZE: Vector2 = Vector2(0.36, 0.115)
const PANEL_LAUNCH_Y: float = -0.47
const PANEL_LAUNCH_Y_TOP: float = 0.44
const SEATED_EYE_Y: float = 1.2 ## a seated player's eye height - the clearance QA camera

var _factory: TextureFactory
var _scanner: LibraryScanner
var _store: StateStore
var _xr_enabled: bool = false

var _filter: String = "vr" ## VR-suitable by default (design section 4).
var _filter_note: String = "" ## set when the empty-filter guard falls back to ALL
var _sort: String = "name"
var _page: int = 0
var wall_ready: bool = false ## true once the current wall's textures have all landed
var boot_centre_index: int = -1 ## the centre the boot itself chose (mid-shelf, or the restored selection) - set once in setup(), before any pointer or pad can move it
var boot_visible_count: int = 0 ## the view's size at that same moment (the shipped default filter is 'vr': the boot centre is the mid of THAT shelf)
var _boot_guard: bool = false ## the boot seating guard stands: the restore's seating (or the mid-shelf law's) may not be taken by a pointer that has not moved yet (see setup and _follow_centre)
var _boot_hover_sampled: bool = false ## the resting hover has been recorded (once the wall lands) as the guard's change reference
var _boot_hover_ref: ClickableQuad = null ## the hover the room opened with - the pointer's resting place, not its point
var _boot_focus_ref: ClickableQuad = null ## the focus the restore seated (setup's end)
var _boot_centre_ref: int = -1 ## the centre the restore seated (setup's end)
var _visible_games: Array[GameEntry] = []
var _gen: int = 0
var _mode: String = "wall" ## "wall" | "detail"

var _wall: Node3D  ## the drum: every card rides it; only it rotates
var _rail: Node3D
var _status_plate: MeshInstance3D  ## the banner's new home (a plate, not a quad)
var _status_label: Label3D
var _status_text: String = ""
var _numbers_label: Label3D  ## READOUT: the counts' new home - small type, centered above the strip bar
var _numbers_text: String = ""
var _update_label: Label3D  ## AUTOFIND: the UPDATE AVAILABLE segment - its own label in the room's amber, seated off the numbers line's right edge by _seat_update_segment
var _update_available: bool = false ## AUTOFIND: Main's standing update state, applied at room entry only (set_update_available) - never injected mid-session
var _controls_label: Label3D  ## READOUT: the tournie plate's second line (A - PLAY) under the Y headline - stands only in the tournie routine state
var _plate_grown: bool = false  ## READOUT: the plate's standing layout - false = the shipped low seat; true = the tournie controls seat (grown, headline + second line)
var _detail: DetailView
var _rig: PointerRig
var _xr_camera: Camera3D
var _desk_rig: Node3D
var _desk_camera: Camera3D
var _panels: Array[ClickableQuad] = []
var _panel_launches: Array[ClickableQuad] = [] ## per-panel Launch button, parallel to _panels - GRADFIX13 (item 2): the plinths are stripped, so every entry is null in the shipped build; the plinth NC (PVLDS_GF13_NC=plinth) mints the buttons again and the entries go live
var _panel_back_launches: Array[ClickableQuad] = [] ## per-panel BACK Launch button (GRADFIX6 item 1: the flipped card's own Launch, on its back), parallel to _panels; null where a panel has no back - and, since GRADFIX13 item 2, null everywhere in the shipped build (the plinth NC mints it again)
var _panel_base_pos: Array[Vector3] = [] ## wall-flush position per panel, parallel to _panels
var _panel_pop_dir: Array[Vector3] = [] ## unit vector from the panel toward the viewer (its wall normal)
var _panel_pop: Array[float] = [] ## current pop amount per panel, 0 flush .. 1 popped
var _panel_pop_applied: Array[float] = [] ## last pop amount written to a panel's transform (write guard)
var _panel_pop_vel: Array[float] = [] ## pop spring velocity per panel (GRADFIX10 item 2), carried across retargets
var _panel_size: Vector2 = PANEL_SIZE ## the standing view's card size: CARD_SIZE, or the Tournament board size
var _panel_face_px: Vector2i = CARD_FACE_PX ## the panel faces' render size (CARD_FACE_PX, or the board's)
var _panel_art_aspect: Array[float] = [] ## per panel: its art's aspect (w/h) once its face lands, 0 = no art (title card)
var _panel_frames: Array[MeshInstance3D] = [] ## per panel: amber on the hovered card, otherwise the centre
var _panel_plates: Array[MeshInstance3D] = [] ## per panel: the nameplate's dark plate behind the title label
var _panel_labels: Array[Label3D] = [] ## per panel: the title label on its nameplate
var _mat_frame_dark: StandardMaterial3D = null ## the cards' shared dark frame material
var _mat_frame_amber: StandardMaterial3D = null ## the centred card's amber frame material
var _mat_plate: StandardMaterial3D = null ## the shared nameplate/status plate material (the marquee fade drives its alpha)
var _mat_loading_plate: StandardMaterial3D = null ## FIX139: the LOADING marker plates' shared material (darker and a higher rung than the nameplate's - the marker covers what it stands on)
var _window_fill_busy: bool = false ## a window face-fill pass is running (centre changes coalesce through _window_fill_dirty)
var _window_fill_dirty: bool = false
## GRADFIX16 (item 2) art pipeline state: the staged face
## fill that replaced the serial window fill on the travel
## path (see the pipeline block at _request_window_fill).
var _art_pipe_busy: bool = false ## a staged pipeline pass is running
var _art_pipe_queue: Array[int] = [] ## panel indices awaiting a staged face, centre-out order, revalidated at pop time
var _compose_frozen_pending: bool = false ## FIX161 (PVLDS_COMPOSE_NC=frozenmove): a fill was asked for while the drum travelled - the ask is owed, and _update_pop's travel falling edge re-issues it at rest
var _travel_dir: int = 0 ## COMPOSE-AHEAD: the last nonzero centre-column travel direction (-1/+1), witnessed by the window enqueue
var _ca_last_centre_col: int = -1 ## COMPOSE-AHEAD: the centre column the last enqueue saw (the direction witness's memory)
var _art_ahead_busy: bool = false ## COMPOSE-AHEAD: an ahead pass is running
var _ca_composed: int = 0 ## COMPOSE-AHEAD account: faces composed ahead this session
var _ca_gate_dropped: int = 0 ## COMPOSE-AHEAD account: ahead renders the reality gate refused (nothing put - arrival composes as it always did)
var _ca_decode_failed: int = 0 ## COMPOSE-AHEAD account: ahead asks whose art decode had failed (nothing put)
var _ca_raced: int = 0 ## COMPOSE-AHEAD account: ahead renders discarded because a window fill composed the same face while the render was in flight
var _art_pipe_in_stage: bool = false ## the pipeline is inside _fill_one_face_sync: its decode branch reads staged results instead of paying a synchronous decode
var _art_decode_pending: Dictionary = {} ## art path -> true while a background decode is queued for or in flight on the decode pump
var _art_decoded_ready: Dictionary = {} ## art path -> Image: a finished background decode awaiting texture creation on the pipeline's own frames
var _art_face_ready: Dictionary = {} ## FIX162: art path -> Image: the pump's FACE-prepared image (prepare_face_image: cover-crop + resize to _panel_face_px + mipmaps), awaiting upload on the main thread — the shader face's raw material, beside _art_decoded_ready's full decode
var _art_face_tex_by_path: Dictionary = {} ## FIX162: art path -> Texture2D: the uploaded prepared face texture for a path, shared by every consumer of that path (the fill's badge-variant keys, the rest bind, compose-ahead, the power-on) so one art path costs one GPU texture
var _art_face_tex_order: Array[String] = [] ## FIX162: FIFO order for _art_face_tex_by_path's cap (a working cache, not the residency budget — the face cache's own LRU remains the budget; textures the face cache also holds stay alive by its reference)
const ART_FACE_TEX_CACHE_MAX: int = 160 ## FIX162: _art_face_tex_by_path's cap (power subjects + badge variants + rest binds are the working set; a miss re-prepares from the decode cache)
var _fill_deferred_styled: bool = false ## FIX162: the running _fill_one_face_sync deferred a title-kind render because the drum is travelling (the idle gate, §4.6) — read by nobody's accounting; the settle guarantee owns the retry
var _art_decoded_failed: Dictionary = {} ## art path -> true: a background decode finished and produced no image (the staged face falls through to its styled card, exactly as a synchronous load failure did)
var _art_decode_mutex: Mutex = Mutex.new() ## guards the decode dictionaries and the pump's queue against the worker thread
var _art_decode_queue: Array[String] = [] ## art paths awaiting the decode pump (mutex-guarded)
var _art_decode_pump_active: bool = false ## a pump task is draining _art_decode_queue (mutex-guarded)
var _art_decode_workers: int = 0 ## pump tasks currently draining (mutex-guarded) - OPTIMIZE: back to GF16's one-at-a-time law (the GF18 pool existed to feed stream-ahead, which is deleted)
const ART_DECODE_WORKERS: int = 1 ## the decode pump's bound: SERIAL, one drain at a time (GF16's law, restored by the OPTIMIZE round)
const APPLY_CAP_PER_FRAME: int = 1 ## staged applies allowed per frame, ever - the pipeline pass yields a frame between faces; only the debug_opt_nc="streamahead" seam ignores it
var _art_stopping: bool = false ## the room is leaving the tree: the pipeline starts no new face and the pump returns after its current decode - art work must wind down at exit, not continue into engine teardown (the harness's swing probe segfaulted at quit with fills in flight; the serial worker it replaced was almost always idle by quit, the pipeline by design is not)
## GRADFIX17 (hitch hunt) art-pipeline telemetry staging:
## the pipeline's seams (enqueue, decode pump, apply, heal,
## prefetch) stage event dictionaries here through
## _art_event (mutex-guarded: the decode pump stages from
## its worker thread), and the main thread drains them into
## the scroll telemetry log (see _telemetry_drain_art_events).
## Observation only: staging is one mutex + one array
## append per event; no pipeline decision reads it.
## PVLDS_GF17_TEL=off disables the staging entirely (the
## overhead A/B seam: same build, witness muted).
var _art_tel_mutex: Mutex = Mutex.new()
var _art_tel_pending: Array[Dictionary] = []
var _art_tel_mode: int = -1 ## -1 unknown, 0 off, 1 on (the env read is cached on first use)
var _art_apply_branch: String = "" ## the branch the running _fill_one_face_sync took (written by the fill, read by its caller's telemetry wrap)
var _art_apply_load_ms: float = 0.0 ## the running fill's art-load cost (same wrap)
var _art_apply_render_ms: float = 0.0 ## the running fill's face-render cost (same wrap)
var _face_path_memo: Dictionary = {} ## game_id -> art path, for the pipeline's per-centre-change filter ONLY: _face_path_for probes the filesystem per game, and asking it for all 63 window faces on every column crossing put a measurable burst on the crossing frame (healthy-box runs: 1-2 spikes of 50-90 ms per column with all art work parked). The memo is rewritten by every fill from its own fresh probe, erased on shot refresh, and cleared on rebuild. GRADFIX17 (item 1): a fill is NOT the only corrector any more - the heal and the settle audit probe fresh and rewrite the memo from that probe whenever their fresh key disagrees with the stamp, because a memo written while a face's art was still cold otherwise vetoed every later pass for that face (the filter judged it standing; the fill that would have corrected the memo was the very thing being filtered out).
var _power_subject_inflight: Dictionary = {} ## game_id -> true while its power-on subject prepares (FIX162: a decode-pump warming, not a render)
var _warmup_quad: ClickableQuad = null ## FIX162 (§4.7): the boot warm-up card — one shader-faced card drawn behind the loading screen from setup() so the card shader compiles before the wall, freed by _process once the wall is ready
var _warmup_frames: int = 0 ## FIX162: frames the warm-up card has stood (its drawn-witness before the free)
var _power_prefetch_asked: Dictionary = {} ## game_id -> true once the warmer has been asked for its cold backglass (GRADFIX6)
var _face_heal_retries: Dictionary = {} ## GRADFIX6 item 2: "game_id|art_file" -> art-render retries already spent by the panel heal
var _face_heal_msec: int = 0 ## GRADFIX6 item 2: the panel heal's throttle stamp (one sweep per BOARD_TEX_RETRY_MS)
var _gf17_was_travelling: bool = false ## GRADFIX17 item 1: the drum was travelling last frame (cruise / swing / page slide) - its falling edge arms the landing guarantee's settle audit
var _gf17_audit_armed: bool = false ## GRADFIX17 item 1: a settle audit is owed: the standing window is re-audited against fresh probes until every visible face honestly stands or its heal budget is spent
var _gf17_audit_msec: int = 0 ## GRADFIX17 item 1: the settle audit's throttle stamp (one sweep per BOARD_TEX_RETRY_MS, the heal's cadence)
var _gf17_audit_runs: int = 0 ## GRADFIX17 item 1: sweeps spent on the current settle (bounded - see _guarantee_audit)
## OPTIMIZE round: the GF18 stream-ahead machinery and the
## GF19 travel costume are deleted wholesale. What stands here
## instead: the apply-cap account, the settle audit's dress
## stamp, and the eviction law's state.
const EVICT_MARGIN_COLS: int = 6 ## RETIRED by the FACECACHE round: the settle-time margin eviction this named is deleted (distance is no eviction offence - see _evict_after_settle); the constant stays only so old comments and NC runners that name it still parse
const RESIDENT_FACES_CAP: int = 384 ## resident face cap: the face cache's LRU enforces it in _face_cache_put. COMPOSE-AHEAD round raised it from 108 (drawn window 63 + margin): a resident face measures exactly 1,714,176 B (496x864x4, the residency gauge's own count, field-verified), so 384 faces bound composed residency at 658,243,584 B (~628 MiB) while covering a whole 350-game library - the field session at cap 108 paid 218 eviction-forced re-renders on one full tour (telemetry-9). Libraries past 384 fall back to the LRU behaviour the 108 cap always had.
const COMPOSE_AHEAD_COLS: int = 6 ## COMPOSE-AHEAD: columns composed ahead beyond the drawn window's edge in the travel direction
const COMPOSE_BEHIND_COLS: int = 2 ## COMPOSE-AHEAD: columns composed beyond the window's other edge (the at-rest neighbourhood's far side)
var _evicted_total: int = 0 ## faces evicted since boot (margin pass + LRU cap drops)
var _applies_total: int = 0 ## staged applies since boot (art_frame_stats)
var _applies_during_travel: int = 0 ## staged applies that landed while the drum travelled
var _applies_max_one_frame: int = 0 ## most applies landed in any single engine frame
var _applies_frame_id: int = -1 ## the engine frame the running apply count belongs to
var _applies_this_frame: int = 0 ## applies landed in _applies_frame_id so far
## FACECACHE round: the composed-face cache's own account -
## the field conviction (OPTIMIZE log, 177 s) was 1,056
## composed renders over 320 games (35.9 s of main thread)
## with ZERO cache hits, because the OPTIMIZE distance
## eviction dropped entries (and cleared panel stamps) for
## leaving the window's margin. The law now: a composed
## face renders ONCE per game-state (the face key: game,
## art path, favourite, PuP - every input the render reads),
## is served from the cache as a pointer swap while it
## lives, and leaves the cache only under LRU cap pressure
## (RESIDENT_FACES_CAP in _face_cache_put) or when the heal
## force-evicts the one key it is retrying. These counters
## are the proof's raw numbers (face_cache_stats + the
## telemetry footer's extra fields).
var _fc_renders: int = 0 ## composed renders served (a fill reached _face_cache_put)
var _fc_swaps: int = 0 ## fills served from the cache (the "facecache" branch)
var _fc_rerenders_eviction: int = 0 ## renders whose game+key had already rendered this session: the previous entry was dropped (cap pressure or a heal force-evict) - the number the field log must hold at ~0 for cap headroom
var _fc_renders_per_game: Dictionary = {} ## game_id -> composed renders served this session
var _fc_last_render_key: Dictionary = {} ## game_id -> the face key its last served render wore
var _fc_evict_reported: int = 0 ## _evicted_total as of the last settle evict record (the record reports the delta)
var _swaps_total: int = 0 ## staged swap-applies since boot (art_frame_stats: swaps ride their own account, never the render cap's)
var _swaps_during_travel: int = 0 ## swap-applies that landed while the drum travelled
var _swaps_max_one_frame: int = 0 ## most swap-applies landed in any single engine frame
var _swaps_frame_id: int = -1 ## the engine frame the running swap count belongs to
var _swaps_this_frame: int = 0 ## swap-applies landed in _swaps_frame_id so far
var _settle_travel_end_msec: int = 0 ## when the last travel ended (the settle audit's dress_ms zero)
var _nc_costume_saved: Dictionary = {} ## debug_opt_nc="costume" seam only: panel idx -> texture it wore before the blank swap
var _nc_costume_on: bool = false ## debug_opt_nc="costume" seam only: the blank swap stands

var _power_panel: ClickableQuad = null ## the card currently performing (or holding) the power-on
var _power_candidate: ClickableQuad = null ## the pop target the settle debounce is timing
var _power_candidate_t: float = 0.0 ## seconds the candidate has rested
var _power_phase: int = 0 ## 0 idle, 1 cascading, 2 settled lit
var _power_mode: int = 0 ## 0 = none, 2 = mimic grade, 3 = pair crossfade (the swap round's modes; 1 was the retired layer cascade)
var _power_pair: bool = false ## the performance crossfades to the author's On image (mode 3)
var _power_t: float = 0.0 ## seconds into the live cascade
var _power_game: GameEntry = null ## the performing card's game
var _power_overlay: MeshInstance3D = null ## the mimic's one quad over the performing face (a child of the panel)
var _power_mat: ShaderMaterial = null ## the overlay's material - its uniforms are the performance
var _power_missed: ClickableQuad = null ## a candidate whose face texture was not ready when its settle fired: skipped until focus changes, never retried per frame
var _placeholder_tex: Texture2D = null ## the standing wall's placeholder face (minted per _rebuild_wall): a panel still wearing it has no face yet
## GRADFIX15 (item 1): the board faces' placeholder - a fully
## TRANSPARENT 4x4. A board (or flip back, or state face) that
## has not rendered yet stands INVISIBLE, never as the dark
## placeholder slab: a frameless face has no fill to fake.
## Reality bookkeeping is untouched by the swap: real is
## still size + the book's tex_real flag (_tex_is_real reads
## a 4x4 as unreal whatever its colour), so the heal rounds
## keep re-issuing a missing board exactly as before, and a
## landed board face - mostly alpha 0 - is a REAL face by
## its size, never mistaken for this placeholder.
static var _clear_tex: Texture2D = null


static func clear_tex() -> Texture2D:
	if _clear_tex == null:
		_clear_tex = TextureFactory.make_solid(Color(0.0, 0.0, 0.0, 0.0))
	return _clear_tex
## Negative-control seam (the focus-fix round's harness env
## PVLDS_FOCUS_NC, set by Main before any room exists):
## "visual" starves the strip quads of visual-state refreshes
## (fault 1's shape), "pager" drops the page-travel focus
## landing (fault 2's shape), "letterland" restores the
## 2026-10-27 stay-on-the-slot letter-pick landing (the
## INTENT round's NC: INTENT narrowed that law to browsing
## and strip presses, so restoring it whole is INTENT's
## fault shape),
## "striporder" permutes the strip's walk order away from
## its drawn order (the strip-order fix's shape),
## "greyanchors" computes the strip's bumper anchors over
## every laid-out slot, greyed ones included (the bumper-
## anchors round's shape). Empty in every real run.
static var debug_focus_nc: String = ""
## Negative-control seam for the strip colour encoding (the
## NEXTROUND round's harness env PVLDS_STRIP_NC, set by Main
## before any room exists): "stale" freezes the strip's
## presence at the first refresh after the library lands and
## reuses it for every later refresh, so the tiles keep the
## boot filter's colours no matter what filter stands - the
## field symptom (Chris, 2026-11-02: tiles reading as stale
## state that does not track filter changes) restored, so
## the letters smoke's strip-colour legs fail by name.
## Empty in every real run.
static var debug_strip_nc: String = ""
## Bench seam (the focus-law round's harness env PVLDS_BENCH,
## set by Main before any room exists): when true, every wall
## fill prints its phase timings (banner / furniture / panels)
## and its factory render + cache-hit counts as BENCH lines -
## the pick-latency evidence. Silent in every real run.
static var debug_bench: bool = false
## FIX166 BULGE seam (the harness env PVLDS_BULGE_DUMP, set
## by Main before any room exists): while true, every wall
## rebuild opens a ~2 s transform dump to
## user://bulge_dump.jsonl - per frame, every panel's and
## every descendant mesh's world height and span (the
## evidence the bulge hunt reads; see _bulge_dump_tick).
## Inert in every real run.
static var debug_bulge_dump: bool = false
## FIX177 BULGE negative-control seam (the harness env
## PVLDS_FIX177_NC, set by Main before any room exists):
## "oldlife" restores the warm-up card's pre-FIX177
## lifetime (it stands until the wall's fill drains),
## so the bulge smoke's rendered-extent leg fails by
## name. Empty in every real run.
static var debug_fix177_nc: String = ""
## FIX184 negative-control seam (the harness env
## PVLDS_FIX184_NC, set by Main before any room
## exists): "pressedland" restores the pre-FIX184
## rail landing — focus takes the stop that was
## PRESSED even when the empty-filter guard has
## since put a different filter in force — so the
## backstep smoke's fix184 legs fail by name.
## Empty in every real run.
static var debug_fix184_nc: String = ""
static var _bulge_dump_booted: bool = false ## FIX166 BULGE: the file is truncated once per process (the first window's open) - the entry sequence rebuilds several times and every window's story must survive (the streaming window is never the last one)
var _bulge_dump_until_msec: int = 0 ## FIX166 BULGE: the standing dump window's end (0 = no window open)
var _bulge_dump_frames: int = 0 ## FIX166 BULGE: frames written in the standing window
var _bulge_dump_serial: int = 0 ## FIX166 BULGE: the rebuild serial - every record carries it, so one boot's windows read apart
## Negative-control seam for the background stack (the
## harness env PVLDS_BG_NC, set by Main before any room
## exists): "drum" parents the stack to the drum, breaking
## the world-lock so the graduation smoke's lock leg fails
## by name. Empty in every real run.
static var debug_bg_nc: String = ""
## Negative-control seam for the FIELDPASS round (the
## harness env PVLDS_FIELDPASS_NC, set by Main before any
## room exists): "squares" restores the volume stars' flat
## filled-square shader and unspread size (the pre-FIELDPASS
## shape Chris convicted: "stars are to square"), "slab"
## restores the board-mode panels' filled focus frame (the
## cyan slab through a frameless board face) - each so the
## matching smoke legs fail by name. Empty in every real run.
static var debug_fieldpass_nc: String = ""
## Negative-control seam for the boot seating guard (the
## harness env PVLDS_BOOT_NC, set by Main before any room
## exists): "oldbind" never arms the guard, restoring the
## pre-BOOTFIX binding - the resting pointer's hover owns
## the centre from the first frame, so the boot power-on
## binds the hovered card instead of the restored focus -
## and the bootfocus smoke's legs fail by name. Empty in
## every real run.
static var debug_boot_nc: String = ""
## Negative-control seam for the shelf's fill order (the
## harness env PVLDS_GRID_NC, set by Main before any room
## exists): "rowmajor" restores the shipped across-the-band
## fill, so the grad census's column-order leg fails by
## name. Empty in every real run (the shelf fills
## column-major - see _grid_coord).
static var debug_grid_nc: String = ""
## Negative-control seam for the Tournament view's B exit
## (the harness env PVLDS_B_NC, set by Main before any room
## exists): "nobexit" leaves B unassigned in the Tournament
## view again (its pre-GRADFIX4 state), so the nav smoke's
## B-exit leg fails by name. Empty in every real run.
static var debug_b_nc: String = ""
## Negative-control seam for BACKSTEP (the harness env
## PVLDS_BACKSTEP_NC, set by Main before any room exists):
## "oldback" removes the filter-view step (BACK from a
## filter view skips the main screen and exits, the
## pre-BACKSTEP behaviour), "nobind" leaves B unbound in
## the library wall (its pre-BACKSTEP state) - each so the
## backstep smoke's matching legs fail by name. Empty in
## every real run.
static var debug_backstep_nc: String = ""
## Negative-control seam for the ORIGINVIEW round (the
## harness env PVLDS_ORIGINVIEW_NC, set by Main before any
## room exists): "nofilter" makes launch_origin_for write
## the pre-ORIGINVIEW record - no filter in it - so the
## originview smoke's per-filter return legs fail by name.
## Empty in every real run.
static var debug_originview_nc: String = ""
## Negative-control seam for the FIX157 round (the harness
## env PVLDS_FIX157_NC, set by Main before any room exists):
## "noseat" makes launch_origin_for write the pre-FIX157
## record - WoVP challenge rows only, no seat in it - so the
## return smoke's weekly legs fail by name. Empty in every
## real run.
static var debug_fix157_nc: String = ""
## Negative-control seam for the blank-board heal (the
## harness env PVLDS_GRADFIX4_NC, set by Main before any room
## exists): "solidboard" makes every board render land
## the factory's fallback solid AND count it as the board
## (the pre-GRADFIX4 bookkeeping) - the field's empty-
## faced board, stuck - so the heal leg fails by name.
## GRADFIX6: the seam now bites in _render_card_back, the
## board's render on the flipped card. Empty in every
## real run.
static var debug_gf4_nc: String = ""
## Negative-control seam for the tournie border (the
## harness env PVLDS_GRADFIX8_NC, set by Main before any
## room exists): "noborder" never applies a border, so
## the grad census's tourney-border legs fail by name.
## Empty in every real run.
static var debug_gf8_nc: String = ""
## Negative-control seam for GRADFIX10 items 4+5 (the
## harness env PVLDS_INPUT_NC, set by Main before any room
## exists): "dpadmove" restores the pre-nuke D-pad
## Left/Up/Down focus movement, "notrig" leaves the
## triggers unread (their pre-GRADFIX10 state) - each so
## the input smoke's matching legs fail by name. Empty in
## every real run.
static var debug_input_nc: String = ""
## Negative-control seams for GRADFIX10 items 2+3 (the
## harness env PVLDS_GRADFIX10_NC, set by Main before any
## room exists): "steppop" restores the convicted pop
## stepping (the pop amount quantised to coarse steps -
## see _update_pop), so the motion smoke's pop-smoothness
## leg fails by name; "stepswing" restores slot-stepping
## under the SMOOTH wall-motion dial (the drum re-seats on
## each column boundary instead of rolling continuously),
## so the smooth-travel leg fails by name. Empty in every
## real run.
static var debug_gf10_nc: String = ""
## Negative-control seam for GRADFIX12 item 1 (the harness
## env PVLDS_GRADFIX12_NC, set by Main before any room
## exists): "nolive" severs the wall-motion dial's live
## apply - set_wall_motion_mode still records the mode the
## SETUP panel reads, but the DRIVER keeps the boot mode
## (see _wall_driver_mode), so the motion smoke's live
## toggle leg fails by name. Empty in every real run.
static var debug_gf12_nc: String = ""
## Negative-control seams for GRADFIX13 items 3+4 (the
## harness env PVLDS_GF13_NC, set by Main before any room
## exists): "steprepeat" restores the convicted held-stick
## shape - every auto-repeat tick of the pad poll feeds a
## fresh discrete step into the SMOOTH driver and no
## hold-cruise ever arms (item 3) - so the motion smoke's
## held-cruise leg fails by name; "oldascent" restores the
## shipped rail->rows ascent - UP from the rail falls
## through to the screen-projection walk instead of taking
## the deterministic ascent edge (item 4) - so the nav
## smoke's vertical-wall-law legs fail by name. Empty in
## every real run.
static var debug_gf13_nc: String = ""
## Negative-control seam for the SUBMITNAV round (the
## harness env PVLDS_SUBMITNAV_NC, set by Main before any
## room exists): "oldwalk" restores the projection walk on
## the submit panel - the panel's focus graph edges never
## engage - so the submitnav smoke's "one step to SEND"
## legs fail by name. Empty in every real run.
static var debug_submitnav_nc: String = ""
## Negative-control seam for the FIX164 round (the harness
## env PVLDS_SETUPNAV_NC, set by Main before any room
## exists): "oldwalk" restores the projection walk on the
## SETUP panel - the panel's focus graph edges never
## engage - so the panelnav smoke's crossing and ladder
## legs fail by name. Empty in every real run.
static var debug_setupnav_nc: String = ""
## Negative-control seam for the FIX164 round (the harness
## env PVLDS_DETAILNAV_NC, set by Main before any room
## exists): "oldwalk" restores the projection walk on the
## detail view - its layout graph never engages - so the
## detailnav smoke's geography legs fail by name. Empty in
## every real run.
static var debug_detailnav_nc: String = ""
## Negative-control seam for the SUBMITPANEL round (the
## harness env PVLDS_SUBMITPANEL_NC, set by Main before any
## room exists): "nofetch" - the post-submit read-back
## never arms (the panel keeps the submit's own success
## words and never re-reads the board), so the submitpanel
## smoke's read-back legs fail by name. Empty in every
## real run.
static var debug_submitpanel_nc: String = ""
## Negative-control seam for the READOUT round (the harness
## env PVLDS_READOUT_NC, set by Main before any room
## exists): "filtertext" - the pre-READOUT plate line is
## restored whole (counts + filter/sort words back on the
## low plate, the numbers label above the bar never
## stands), so the readout smoke's plate legs fail by
## name; "nohint" - the tournie routine plate stands
## empty (the controls line suppressed), so the tournie
## controls legs fail by name. Empty in every real run.
static var debug_readout_nc: String = ""
## Negative-control seam for GRADFIX14 item 2 (the harness
## env PVLDS_GF14_NC, set by Main before any room exists):
## "oldadopt" restores the pre-fix adoption behaviour -
## refresh_library discards the player's place (centre back
## to the shelf's head, focus dropped) and Main drops a scan
## that lands while a launch wait stands - so the scanwall
## smoke's focus and launch-wait legs fail by name. Empty in
## every real run.
## Negative-control seam for GRADFIX14 item 1 (the harness
## env PVLDS_GF14_NC, set by Main before any room exists):
## "tileboxes" restores the shipped per-tile rail boxes
## wholesale (see the RAIL_STRIP_LIFT block), so the grad
## census's machined-strip legs fail by name. The same env
## var carries item 3's grammar values (a distinct set);
## empty in every real run.
## Negative-control seams for GRADFIX14 item 3 (the unified
## travel grammar - the harness env PVLDS_GF14_NC, set by
## Main before any room exists): "stripanchor" restores the
## strip's bumper anchor-hops (supersession (a)'s pre-fix
## shape), "railwall" restores rail-focus bumpers driving
## the wall's page travel (supersession (b)'s pre-fix
## shape), "bartriginert" leaves the triggers inert under
## rail/strip focus again (supersession (c)'s pre-fix
## shape) - each so the input smoke's gf14 grammar legs
## fail by name. Empty in every real run.
static var debug_gf14_nc: String = ""
## Negative-control seams for GRADFIX16 (the harness env
## PVLDS_GF16_NC, set by Main before any room exists; one
## var, two values, the GF14 pattern): item 1's
## "refreshgate" restores the shipped gating - REFRESH is
## pickable only while the Tournament Room stands, so it
## drops out of the library rail's focus walk, bumper and
## trigger lists, pointer pick and lift, and the input
## smoke's gf16 refresh legs fail by name. Item 2's
## "syncfill" restores the pre-fix fill law - a window fill
## awaited from _set_centre's travel path pays decode +
## render inline, serially, exactly as the base build did -
## so the artstream smoke's travel-frame legs fail by name.
## Empty in every real run.
static var debug_gf16_nc: String = ""
## Negative-control seam for GRADFIX17 (item 1, the art-landing
## guarantee; the harness env PVLDS_GF17_NC, set by Main before
## any room exists): "noguarantee" disables the settle audit
## and its memo correction - a face whose ready art path changed
## after the pipeline's memo first read it is never re-issued,
## exactly the GRADFIX16 field defect - so the landing smoke's
## "landing guarantee:" census legs fail by name. Empty in
## every real run.
## GRADFIX17 (item 2) negative-control seam (harness env
## PVLDS_GF17_NC): "hazeall" restores the pre-fix wall-alpha
## law - _apply_wall_alpha rewrites every panel's, launch's
## and label's alpha on every centre change, changed or not
## (the per-column write storm the hitchhunt convicted) -
## so the hitchhunt smoke's alpha-write leg fails by name.
## Empty in every real run.
static var debug_gf17_nc: String = ""
## Negative-control seam for the OPTIMIZE round (the harness
## env PVLDS_OPT_NC, set by Main before any room exists):
## "costume" blanks the drawn window's faces while a swing
## travels, "streamahead" lifts the pipeline's per-frame
## apply cap on travel frames, "evictvis" drops the eviction
## pass's visible-window guard, "oldradius" is Main's (it
## assigns WALL_RADIUS before the room exists). (The
## "smoothcruise" value retired with FIX163: the roll it
## restored is the production SMOOTH gait now, and the value
## is inert if passed.) Empty in every real run.
static var debug_opt_nc: String = ""
## Negative-control seam for the NEVERBLANK round (the
## harness env PVLDS_NEVERBLANK_NC, set by Main before any
## room exists): "clearfirst" restores the clear-then-fill
## shape on the face-swap seam - the swap binds the dark
## placeholder first and the real face a few frames later -
## so the facecache chain census's black-pane legs fail by
## name. Empty in every real run.
static var debug_nb_nc: String = ""
## Negative-control seam for the PHANTOMFIX round (the
## harness env PVLDS_PHANTOM_NC, set by Main before any
## room exists): "phantom" restores both pre-fix behaviours
## - provenance-blind face-cache serving (Layer 1) and the
## direct-ask sync shortcut inside the art pipe's stage
## (Layer 3) - so the phantom fixture fails by name. Empty
## in every real run.
static var debug_phantom_nc: String = ""

## COMPOSE-AHEAD round's negative-control seam:
## "noahead" - ahead composition never runs, so first-visit
## arrivals compose at arrival exactly as they did before
## the round and the compose smoke's arrival legs fail by
## name. FIX161 adds "frozenmove" - a measurement control,
## not a negative control: while the drum travels, no card
## face composing runs at all (window fill, compose-ahead
## and heal all park; queued faces are deferred, never
## dropped, and the fill re-issues when travel ends).
## Empty in every real run. (Declared ahead of the
## mechanism; inert until the round's product commit.)
static var debug_compose_nc: String = ""

## FIX124 negative-control seam (the harness env
## PVLDS_FIX124_NC, set by Main before any room exists):
## "nofallback" - the tournament join never falls back to
## the challenge's name+maker+year identity (the pre-FIX124
## single exact-id join), so the artdark smoke's fallback
## legs fail by name; "nostaple" - a synthetic unowned
## entry ignores the shot URL the WoVP push carries, so it
## is reborn virgin on every rebuild (the pre-FIX124
## staple race) and the artdark smoke's shot-survival legs
## fail by name. Empty in every real run.
static var debug_fix124_nc: String = ""

var _tournament_miss_logged: Dictionary = {} ## FIX125: challenge ids whose TOURNAMENT MISS line has already printed in this room - the match runs on every tournament rebuild and again for the border map, and a miss must be readable in the log, not spammed by it

var _border_shader: Shader = null ## the tournie border's one shader (GRADFIX8 item 4)
var _border_mats: Dictionary = {} ## type_code -> ShaderMaterial: ONE shared material per challenge type, its colour baked in; every bordered card of that type draws with it (TIME-driven, no per-card material, no per-frame CPU)
var _bg_root: Node3D = null ## the background stack's holder (a Room child - world-locked; the drum is its only moving neighbour)
var _bg_starfield: MeshInstance3D = null
var _bg_starfield_near: MeshInstance3D = null ## the near star shell (the GRAD FIX round's depth layer)
var _bg_backdrop: MeshInstance3D = null ## STARFIELD: the starless deep-colour backdrop behind the volume (LAYERED only)
var _bg_volume_bands: Array[MultiMeshInstance3D] = [] ## STARFIELD: the volume's band nodes, near to far, each centred on EYE and drifting at its own depth-scaled rate
var _starfield_mode: String = "layered" ## the SETUP dial: "layered" | "flat" | "off" (see set_starfield_mode)
var _wall_motion_mode: String = "smooth" ## FIX163: the standing gait - "smooth" (the production roll driver) or "stepped" (the discrete step train); set_wall_motion_mode validates against the same pair the config holds
var _bg_ring: MeshInstance3D = null ## always null since GRADFIX4 removed the orbit ring (item 5e); background_layers() skips it
## The card flip's standing state (GRADFIX6 item 1): one
## card at a time wears the turn - the one the player
## flipped. _flip_idx is its index in _panels (-1 = no card
## flipped or turning); _flip_t is the turn's progress
## (0 = front, 1 = back) and _flip_open its target. The
## back's content bookkeeping mirrors the deleted
## companions' heal discipline (the GRADFIX4 blank-face
## heal, carried over whole): the standing key, the APPLIED
## texture's key and whether it is a real capture are
## separate facts, and a watchdog re-issues the render
## (bounded) whenever the standing back's face is missing
## or the factory's fallback solid.
## FIX187 negative-control seam (the harness env
## PVLDS_FIX187_NC, set by Main before any room exists):
## "noflip" restores the pre-FIX187 Tournament Room - the
## board door goes inert and no tournament card ever turns,
## so the FIX187 cycle legs fail by name. Empty in every
## real run.
static var debug_fix187_nc: String = ""
## FIX188 negative-control seam (the harness env
## PVLDS_FIX188_NC, set by Main in the same breath):
## "threestop" restores the FIX187 three-stop cycle
## (front -> condensed board -> full board -> front), so
## the FIX188 cycle legs fail by name. Empty in every
## real run.
static var debug_fix188_nc: String = ""
var _flip_idx: int = -1
var _flip_t: float = 0.0
var _flip_open: bool = false
## FIX187 (Part B): the standing flip's stage. In the
## library a flip has one back and the stage reads 1 while
## it stands. In the Tournament Room the challenge card's
## flip opens on its board: 1 = the condensed board (the
## standing board_rows set), 2 = the full board
## (full_board_rows). 0 = no flip standing. FIX188: the
## cycle is TWO stops - the flip opens at stage 2 (the
## condensed board already stands beside the card, so a
## first stop there showed him nothing new); stage 1
## survives only behind the threestop NC.
var _flip_stage: int = 0
## FIX187: a stage-1 -> stage-2 advance is pending: the
## turn is walking home and reopens on the full board when
## it lands (see _update_flip's landing branch). Only the
## threestop NC (FIX188) ever sets it now.
var _flip_advance: bool = false
var _flip_key: String = "" ## the standing back content's key (game/challenge + fetch stamp + player + owned)
var _flip_tex_key: String = "" ## the key the flipped card's APPLIED back texture was rendered for
var _flip_tex_real: bool = false ## the applied back texture is a real capture, not the fallback solid
var _flip_render_key: String = "" ## the key a back render is in flight for ("" = none)
var _flip_retry_key: String = ""
var _flip_retries: int = 0
var _flip_retry_msec: int = 0
## GRADFIX7 item 2 (Tournament Room): the standing boards.
## Every challenge card stands with its scoreboard BESIDE it
## (no flip in the Tournament Room - Chris's correction:
## "no flip on tournie screen, its not needs, plenty of room
## to just display the works. Table art, tournie info.").
## Boards are pooled nodes keyed by CHALLENGE_ID (never
## game_id - the panel pool's mode-mismatch path would
## free/re-mint them), never seated in _panels/_focusables,
## never pickable, and take no pop of their own - since
## GRADFIX10 item 2 a board RIDES its pair card's pop (see
## _update_pop), so the highlighted pair travels as one.
## Their per-board
## bookkeeping mirrors the flip's heal discipline: standing
## key, applied texture's key, real-or-fallback are separate
## facts per board (a single shared slot would starve all
## but the last board).
var _board_pool: Dictionary = {} ## challenge_id -> {root: MeshInstance3D, mat: StandardMaterial3D}
var _board_book: Dictionary = {} ## challenge_id -> {key, tex_key, tex_real, render_key, retry_key, retries, retry_msec}
var _board_nodes: Array = [] ## standing board node per _visible_games index (null for the state row / library)
var _board_base_pos: Array = [] ## GRADFIX10 item 2: standing board's wall-flush position per index (its pair card's pop rides it from here)
var _board_pop_dir: Array = [] ## GRADFIX10 item 2: standing board's pop direction per index (its pair card's wall normal)
var _board_tex_cache: Dictionary = {} ## standing key -> Texture2D: real board captures, kept across rebuilds so a REFRESH does not re-render unchanged boards
var _board_heal_msec: int = 0 ## the board heal's throttle stamp (one sweep per BOARD_TEX_RETRY_MS)
var _board_fill_busy: bool = false ## a tournament board fill pass is running (request coalescing, like the window fill)
var _board_fill_dirty: bool = false
var _state_fill_busy: bool = false ## FIX136: a tournament state-face fill pass is running (same coalescing as the board fill)
var _state_fill_dirty: bool = false
const BOARD_TEX_MAX_RETRIES: int = 5 ## the blank-face heal's bound per standing key
const BOARD_TEX_RETRY_MS: int = 600 ## the heal's minimum interval between re-renders
var _launching_game_id: String = "" ## a launch is in its load wait (Main owns it); the wall is frozen meanwhile
var _launch_marker_surface: String = "wall" ## FIX139: which surface the standing wait launched from - "wall" (the launching panel's LOADING marker stands) or "detail" (the detail's Play quad carries the state instead)
var _launch_panel_mode: String = "" ## FIX140: the mode of the panel the standing wall launch was pressed on ("board"/"card"), recorded at the press (see _launch_focused_card) - the marker writer keys on it, since one game can now hold a panel per mode; "" = no wall press recorded (the writer falls back to the card)
var _launch_panel_seat: String = "" ## FIX141: the seat of the panel the standing wall launch was pressed on (see pool_seat_for_idx), recorded beside _launch_panel_mode - one game can now hold a panel per row, so the marker writer keys on the seat too
var _launch_seat: String = "" ## FIX157: the pool seat of the panel the standing launch came from, recorded at every launch door (the wall press and the plinth copy it from _launch_panel_seat; the detail's Play adopts the seat of the panel that opened the detail, _detail_seat) - launch_origin_for prefers the tournament row standing at this seat, so two rows of one game can no longer misname the origin
var _detail_seat: String = "" ## FIX157: the pool seat of the panel whose activation opened the standing detail view ("" when the detail was opened any other way); _on_detail_play adopts it as the launch's seat, _on_detail_closed clears it
var _failed_game_id: String = "" ## last launch died during its load; its button says FAILED until the user moves on
var _status_note: String = "" ## transient banner suffix: "Launching X..." / "Launch failed: X - reason"
var _db_warning_active: bool = false ## FIX114: the standing database warning's state (Main drives it from the last landed scan's database kind - see set_db_warning_active)

## FIX114: the standing database warning's words, in both
## rooms, whenever the library was identified from file
## names alone (no database, or the bundled sample): the
## fact, the cost, and where the cure lives - the setup
## panel's DATA section carries the same download the desk
## offers.
const DB_WARNING_TEXT: String = "No VPS database - names/art limited - SETUP (DATA)"


## FIX114: the standing database warning's switch. A
## warning outranks every other plate tenant in both rooms
## (see _plate_line and _tournament_warning_line), so the
## state repaints the banner the moment it changes.
func set_db_warning_active(active: bool) -> void:
	if active == _db_warning_active:
		return
	_db_warning_active = active
	_refresh_banner()
var _selected_game_id: String = "" ## last game opened/launched; restored + persisted as view state
var _bg_volume_mat: ShaderMaterial = null ## the volume's ONE shared star material (built in _build_star_volume)
var _wall_alpha_applied: float = 1.0 ## the wall fade's last applied alpha (change guard)
## GRADFIX17 (item 2): the wall-alpha pass's write-on-change
## bookkeeping. The pass used to rewrite every panel's,
## launch's and label's alpha on EVERY centre change (the
## haze "follows the centre", so _refresh_window defeated
## the change guard by resetting it) - some 3 renderer
## writes per panel per column crossing, ~99% of them
## writing the value already standing (a panel's haze
## factor moves materially only while it crosses the
## 6-to-10-column band around the centre). The pass now
## writes only what changed by at least its own standing
## epsilon (0.002, the guard's own threshold - a smaller
## change is invisible by the code's own standard), and
## _alpha_write_count counts the writes so the hitchhunt
## smoke can judge the law structurally. PVLDS_GF17_NC=
## hazeall restores the write-everything law (debug_gf17_nc).
var _alpha_write_count: int = 0 ## wall-alpha values written since boot (the hitchhunt smoke reads the cruise deltas)
## OPTIMIZE round (item 5) standing-cost audit counters:
## observation only - no product decision reads them. They
## count work the room does for cards that are NOT changing:
## mimic evaluations (_apply_power calls), label/nameplate
## texture reassignments (rail/strip dress set_texture calls
## + status-label text sets), panel face-texture assignments
## whose texture equals the standing one (no-op swaps),
## wall-alpha writes (the standing _alpha_write_count above),
## and pop-loop panel visits made while the room is at rest.
## standing_cost_stats() reports totals plus per-second rates
## over the accumulated at-rest time.
var _sc_mimic_evals: int = 0 ## _apply_power calls since boot
var _sc_label_reassign: int = 0 ## label/nameplate texture-or-text reassignments since boot
var _sc_noop_face_swaps: int = 0 ## panel face assignments where new tex == standing tex (attempted no-ops)
var _sc_face_assigns: int = 0 ## panel face assignments total (the no-op rate's denominator)
var _sc_pop_visits_rest: int = 0 ## pop-loop panel visits while at rest since boot
var _sc_rest_msec: int = 0 ## accumulated wall time with the room at rest (no swing, no pop motion, no cascade, no pipeline work)
var _sc_rest_since: int = 0 ## msec stamp the current rest stretch began (0 = not at rest)
var _alpha_haze_centre: int = -999 ## the centre column the standing per-panel alphas were computed for
var _panel_alpha_applied: Array[float] = [] ## per panel: the content alpha last written (-1 = never)
var _launch_alpha_applied: Array[float] = [] ## per launch quad: same
var _label_alpha_applied: Array[float] = [] ## per panel label: same
var _board_alpha_applied: Array[float] = [] ## per board node: same
var _alpha_flat_applied: Dictionary = {} ## rail/strip/status/plate/border key -> the alpha last written (these ride the global fade only, never the haze)
var _placard: Node3D = null ## the setup placard's holder; in the tree only while the placard stands
var _placard_face: ClickableQuad = null
var _placard_back: ClickableQuad = null
var _placard_up: bool = false
var _placard_gen: int = 0
var _placard_message: String = "" ## the message the standing placard carries (a launch failure rides it too)
var _decl: Node3D = null ## FIX158: the declaration panel's holder; in the tree only while the declaration stands
var _decl_face: ClickableQuad = null
var _decl_back: ClickableQuad = null
var _decl_up: bool = false
var _decl_gen: int = 0
var _decl_set: Dictionary = {} ## FIX158: the completeness read the standing declaration carries (PvldsConfig.declaration_missing)
var _setup_panel: Node3D = null ## the in-room SETUP panel's holder; in the tree only while the panel stands
var _setup_panel_face: ClickableQuad = null
var _setup_panel_scan_btn: ClickableQuad = null
var _setup_panel_dl_btn: ClickableQuad = null
var _setup_panel_wovp_paste_btn: ClickableQuad = null ## PASTE KEY: reads the WoVP key off the PC clipboard (VR has no keyboard - the paste IS the field)
var _setup_panel_wovp_test_btn: ClickableQuad = null ## TEST KEY: Main validates the saved key and names whose it is
var _setup_panel_stars_btn: ClickableQuad = null ## STARS: LAYERED/FLAT/OFF - the display dial (the GRAD FIX round); PANELFIT made it full-width when the WALL MOTION button beside it was removed; FIX163: WALL MOTION returns beside it (see _setup_panel_motion_btn)
var _setup_panel_motion_btn: ClickableQuad = null ## FIX163: WALL MOTION: SMOOTH/STEPPED - the gait dial, back on the STARS row it shared in GRADFIX10 (the panel's stack has no eighth row inside its clearance law - see the build note)
var _setup_panel_back_btn: ClickableQuad = null
var _setup_panel_ipdb_btn: ClickableQuad = null ## CARDBACK/IPDBFIX: RE-APPLY IPDB DATA - Main re-applies the bundled snapshot, the panel's mirror of the desk's button
var _setup_panel_watcher_btn: ClickableQuad = null ## PINEMHI2 (Part B): PINEMHI WATCHER: ON/OFF - the watcher-management dial, a full-width row under BACK's row (the panel's PINemHi presence is its face line; the dial stands beside it in the button stack)
var _setup_panel_arrows_btn: ClickableQuad = null ## FIX122: EDGE ARROWS: ON/OFF - the edge-scroll chevron dial, a full-width row under the watcher row (OFF by default - the player hates the chevrons)
var _edge_arrows: bool = false ## FIX122: the dial's standing value, pushed by Main from the config (set_edge_arrows); a press flips it here and reports via edge_arrows_toggled - Main owns the save
var _setup_panel_vrsticks_btn: ClickableQuad = null ## FIX160: VR STICKS SCROLL WALL: ON/OFF - the VR-controller scroll dial (ON by default - Chris's ruling: the guard carries the bump fix, the dial is the player's own off). FIX166: it stands at the LEFT of the panel's last row, paired with the STAY IN VR dial (the FIX163 seat law - the panel has no eighth row under the PANELFIT clearance law, so a new dial pairs with an existing full-width row)
var _setup_panel_hold_btn: ClickableQuad = null ## FIX166: STAY IN VR: ON/OFF - the stay-in-VR dial, at the RIGHT of the last row beside VR STICKS (ON by default: at the hand-off the launcher stays resident and the room itself returns when the table exits; OFF is the pre-FIX166 behaviour - the launcher exits and a fresh copy returns)
var _setup_last_side: int = 0 ## FIX164: the SETUP ladder's remembered side (0 = left, 1 = right): the side of the last pair button focus stood on, kept current in _set_focused (the one door every landing passes through, pointer clicks included) and seeded LEFT at panel open. UP out of the full-width rows returns to the row-4 button on this side - climbing out of the ladder returns you to the column you descended from
var _vr_stick_scroll: bool = true ## FIX160: the dial's standing value, pushed by Main from the config (set_vr_stick_scroll); a press flips it here and reports via vr_stick_scroll_toggled - Main owns the save. The room also pushes it into the pointer rig, where the gate lives
var _hold_resident: bool = true ## FIX166: the STAY IN VR dial's standing value, pushed by Main from the config (set_hold_resident); a press flips it here and reports via hold_resident_toggled - Main owns the save and the behaviour (the room only holds the dial's face)
var _setup_btn_tex: Dictionary = {} ## ENDGAME (Part B): panel button quad -> [rest_tex, lifted_tex] - both dresses rendered at fill time, swapped on focus (the strip's discipline: the material change must never wait on a render)
var _setup_btn_home: Dictionary = {} ## ENDGAME (Part B): panel button quad -> its built position; the focused button lifts toward the eye off this home
const SETUP_BTN_LIFT: float = 0.02 ## ENDGAME (Part B): the focused panel button's bevel-lift toward the eye (the strip sections lift 0.032 off a wider bar; a button is a smaller piece of furniture)
var _pinemhi_manage_watcher: bool = false ## the dial's standing value, pushed by Main from the config (set_pinemhi_manage_watcher); a press flips it here and reports via pinemhi_watcher_toggled - Main owns the save
var _setup_panel_up: bool = false
var _setup_panel_gen: int = 0
## ROOMSUBMIT: the submit panel - the SETUP panel's sibling
## (same seat, same modal grammar), opened by Y on a focused
## challenge card in the Tournament Room. It carries one
## challenge's case, the newest screenshots from the
## player's screenshots folder (thumbs), one focused shot
## standing large for the flicker check, SEND and BACK.
var _submit_panel: Node3D = null ## the panel's holder; in the tree only while the panel stands
var _submit_panel_face: ClickableQuad = null
var _submit_big_quad: ClickableQuad = null ## the focused shot, standing large (a display surface - never a focus stop)
var _submit_thumb_quads: Array[ClickableQuad] = [] ## the shot strip, newest first; payload = the shot's path
var _submit_send_btn: ClickableQuad = null
var _submit_back_btn: ClickableQuad = null
var _submit_panel_up: bool = false
var _submit_panel_gen: int = 0
var _submit_render_in_flight: bool = false
var _submit_render_pending: bool = false
var _submit_render_msec: int = 0
var _submit_challenge: WovpChallenge = null ## the challenge the standing panel serves (held by reference; SEND uses its id, never a row)
var _submit_challenge_id: String = ""
var _submit_owned: bool = false
var _submit_build_owned: bool = false
var _submit_shots: Array = [] ## the folder read at open: [{path, name, mtime}], newest first, capped at the strip's six (SUBMITNAV: a burst is half a dozen frames; the strip fits six)
var _submit_shots_line: String = "" ## ShotsFolder.panel_line for the folder read at open
var _submit_selected_path: String = "" ## the shot SEND would post: the focused thumb's (focus IS the verify step)
var _submit_status: String = "" ## the face's message line: states and verdicts in words
var _submit_sending: bool = false
## SUBMITPANEL (Part B): the post-submit read-back. After a
## successful submit the panel re-reads the challenge's
## board (through Main's standing fetch door - the room
## only watches the boards land and asks for another fetch
## through the standing refresh signal) and reports what
## WoVP recorded. Bounded: at most SUBMITPANEL_RB_MAX_TRIES
## fresh fetches are evaluated, spaced by room-asked
## fetches SUBMITPANEL_RB_POLL_GAP_MSEC apart; then the
## panel closes in honest words (FIX120) and stops.
## Closing the panel stops it at any moment. It never
## re-submits and never writes anything.
## FIX120: the report is snapshot-and-change. A fresh
## submission carries NO score on the board - WoVP scores
## the photo on their side, in validation, later - so the
## first row found after a send is usually his PRE-EXISTING
## standing row, and announcing it as the verdict on the
## submission just sent is false (field case 2026-11-14:
## the panel announced his old 11,804,650 four times for
## games played at 15,021,930). _rb_start therefore
## snapshots his board state for the challenge, and a
## polled row counts as THIS submission's verdict only
## when it is new information against that snapshot.
const SUBMITPANEL_RB_MAX_TRIES: int = 5
const SUBMITPANEL_RB_POLL_GAP_MSEC: int = 3000
var _rb_active: bool = false ## the read-back is armed (a successful submit landed, no verdict yet)
var _rb_challenge_id: String = "" ## the challenge the read-back watches
var _rb_tries: int = 0 ## fresh fetches evaluated since the submit
var _rb_start_seq: int = -1 ## the fetch sequence standing when the submit landed - only NEWER fetches count
var _rb_last_seq: int = -1 ## the newest fetch sequence already evaluated
var _rb_next_fetch_msec: int = 0 ## when the next room-asked fetch is due (0 = none scheduled)
var _rb_snap_has_row: bool = false ## FIX120: the arm-time snapshot - whether his row stood on the board
var _rb_snap_score: float = 0.0 ## FIX120: the snapshot row's score (meaningful only when _rb_snap_has_row)
var _rb_snap_status: int = -1 ## FIX120: the snapshot row's approval_status - recorded, never a qualifier: a status-only change on the same score is his OLD submission being processed, not this one
var _wovp_fetch_seq: int = 0 ## Main's fetch sequence, pushed with the boards (see set_wovp_data): bumped on every challenges fetch completion, so a NEW fetch is told from a re-push of the same boards (fetched_at is second-granular and cannot)
var _setup_health: Dictionary = {} ## the last completed scan's numbers, fed by Main (see set_setup_health)
var _setup_message: String = "" ## the panel's message line: the last action's outcome, in plain words
var _setup_face_metrics: Dictionary = {} ## PANEL112: the section layout record of the face render last adopted (CardFace.section_metrics via the factory's capture) - the proof legs read it
var _setup_scanning: bool = false ## a scan Main started for the panel is running (its progress feeds the message line)
var _setup_downloader: VpsDownloader = null ## the panel's handle on the shared download service (created with the panel, kept for the room's life)
var _setup_render_in_flight: bool = false ## a panel render is awaiting the factory (the factory takes one render at a time)
var _setup_render_pending: bool = false ## state changed mid-render or inside the progress throttle: render again after
var _setup_render_msec: int = 0 ## when the last panel render started (the progress throttle's clock)
## CHECKLIST: the submissions panel - the receipt book
## reborn in the Tournament Room (the desk's recent-
## submissions list, moved here): Main feeds the composed
## lines (set_submission_lines); X in the Tournament Room
## raises the panel. The SETUP panel's grammar throughout:
## its seat, its face measure, one BACK button, the modal
## discipline (snapshot / inert / restore, focus confined,
## generation-guarded renders, freed on close).
var _submissions_panel: Node3D = null ## the panel's holder; in the tree only while the panel stands
var _submissions_face: ClickableQuad = null
var _submissions_back_btn: ClickableQuad = null
var _submissions_panel_up: bool = false
var _submissions_gen: int = 0
var _submissions_render_in_flight: bool = false
var _submissions_render_pending: bool = false
var _submissions_render_msec: int = 0
var _submissions_btn_tex: Dictionary = {} ## back button quad -> [rest_tex, lifted_tex] (the SETUP panel's dress discipline)
var _submissions_btn_home: Dictionary = {} ## back button quad -> its built position (the focus lift's home)
var _submission_lines: Array = [] ## Main's composed receipt lines, newest first (at most eight); the panel's whole content
var _pending_library: LibraryScanner = null ## a scan that landed while the SETUP panel stands: held, and adopted ONCE when the panel closes (see adopt_library)
var _pick_snapshot: Dictionary = {} ## ClickableQuad -> pick_enabled, taken as the placard rises
var _rail_quads: Dictionary = {} ## key -> ClickableQuad
var _rail_tex_cache: Dictionary = {} ## "label|accent" -> Texture2D: every rail button face ever rendered, so a rebuild re-dresses the rail in its own frame
var _rail_bar: MeshInstance3D = null ## GRADFIX14 (item 1): the machined strip's ONE continuous backing bar (null in tileboxes NC mode)
var _rail_defs: Array = [] ## LOADING (item 2): the rail's built defs ([key, raw width] pairs, in seat order) as _build_rail chose them, snapshotted before its strip scaling - _layout_rail re-seats the room's working set from these
var _rail_gap_v: float = 0.0 ## LOADING (item 2): the built rail's inter-section gap (tile modes; strip mode closes it to zero)
var _rail_tile_h_v: float = 0.0 ## LOADING (item 2): the built rail's tile height
var _rail_seat_y: float = 0.225 ## LOADING (item 2): the built rail's seat height
var _rail_seat_z: float = -1.62 ## LOADING (item 2): the built rail's seat depth
var _rail_total_full: float = 0.0 ## LOADING (item 2): the built rail's full span (widths + gaps) - the strip scale derives from it
var _rail_sum_full: float = 0.0 ## LOADING (item 2): the built defs' raw width sum
var _rail_def_w: Dictionary = {} ## GRADFIX14 (item 1): key -> the section's laid-out width, metres (the strip faces render at each section's own aspect from it)
var _rail_last_key: String = "" ## GRADFIX14 (item 1): the rightmost section's key (it carries no etched seam)
var _rail_base_pos: Dictionary = {} ## GRADFIX14 (item 1): key -> the section's flush position (its lift rides from here)
var _rail_pop_dir: Dictionary = {} ## GRADFIX14 (item 1): key -> unit vector from the section toward the viewer (its lift direction)
var _rail_pop: Dictionary = {} ## GRADFIX14 (item 1): key -> current lift amount, 0 flush .. 1 lifted (the pop spring's discipline, see _update_rail_lift)
var _rail_pop_vel: Dictionary = {} ## GRADFIX14 (item 1): key -> lift spring velocity, carried across retargets
var _rail_pop_applied: Dictionary = {} ## GRADFIX14 (item 1): key -> last lift amount written to the section's transform (write guard)
var _rail_tex_lifted: Dictionary = {} ## GRADFIX14 (item 1): key -> whether the section's face currently wears the lifted gradient (swaps at the lift's half-rise, so the material change rides the motion, never jumps ahead of it)
var _rail_applied_key: Dictionary = {} ## GRADFIX14 (item 1): key -> the strip cache key last applied to the section (change guard)
var _strip_quads: Dictionary = {} ## letter key ("A".."Z", "THE", "#") -> ClickableQuad: the alphabet strip, built once with the rail
var _strip_tex_cache: Dictionary = {} ## "key|state" -> Texture2D: every strip slot face ever rendered (the rail cache's pattern)
var _strip_worn_state: Dictionary = {} ## NEXTROUND (item 1): letter key -> the colour state ("plain"/"dim"/"accent") the slot's worn face was rendered for, recorded at BOTH dress sites (the synchronous cache dress and the fill's render) - the strip-colour smoke reads the encoding from here, and the record is what makes a slot's standing colour assertable at all
var _strip_frozen_presence: Dictionary = {} ## PVLDS_STRIP_NC=stale only: the presence frozen at the first refresh (see debug_strip_nc)
var _strip_frozen_valid: bool = false ## PVLDS_STRIP_NC=stale only: _strip_frozen_presence holds the frozen read
var _strip_presence_now: Dictionary = {} ## NEXTROUND (item 1): the presence the latest _refresh_strip read - the fill's strip loop dresses from THIS read, so the synchronous dress and the async render can never disagree about which filter's colours the strip wears
var _btn_tex_cache: Dictionary = {} ## "label|accent" -> Texture2D: the panels' Launch/Failed button faces - two textures in existence, once rendered per panel per rebuild before the pick-latency fix. GRADFIX13 (item 2): dormant in the shipped build (no plinth is dressed); the plinth NC's minted buttons use it as before
var _face_tex_cache: Dictionary = {} ## "game_id|art_path|fav" -> [Texture2D, art_aspect]: rendered panel faces (the pick-latency fix - a revisit re-rendered every face from scratch)
var _face_cache_order: Array[String] = [] ## the face cache's LRU order (oldest first)
const FACE_CACHE_MAX: int = RESIDENT_FACES_CAP ## OPTIMIZE: the resident cap IS the cache cap (384 since COMPOSE-AHEAD - see RESIDENT_FACES_CAP's arithmetic)
var _strip_has_number: bool = false ## the library holds a non-letter title, so the "#" slot is laid out (see _refresh_strip)
var _letter_net: String = "" ## "" | "THE" | "#": the standing net view - the wall shows exactly that net's games, in title order (see _jump_to_letter)
var _tournament: bool = false ## the Tournament Room view stands: the wall shows WoVP challenge boards, not the library (see _build_tournament_rows)
var _tournament_rows: Array = [] ## the standing view's rows, aligned 1:1 with _visible_games: {"kind": "challenge"|"state", "challenge", "game", "owned", "build_owned", "lines"}
var _wovp_has_key: bool = false ## Main's word on the config: a WoVP key is saved
var _wovp_user_id: String = "" ## whose key it is (validate-apikey's answer, or the cache's) - how the wall knows which row is HIS
var _wovp_challenges: Array = [] ## the last-good boards (Array of WovpChallenge), live or from the disk cache
var _pinemhi_bests: Dictionary = {} ## NEXTROUND (item 4): PINemHi personal bests by PinemhiScores title key, pushed by Main (set_pinemhi_bests); a challenge whose title keys into this map gets the subordinate best line on its standing board
var _ipdb_facts: Dictionary = {} ## CARDBACK: the IPDB cache's facts by game id, pushed by Main (set_ipdb_facts); PINEMHI1: the loading marquee reads ONLY this map - the flip path never fetches
var _ipdb_stamp: int = 0 ## CARDBACK: Main's cache stamp (the facts' name; the marquee reads live at raise, so no render key rides it since PINEMHI1)
var _pinemhi_boards: Dictionary = {} ## FIX137: the resolved library boards Main pushes through the ONE door (set_pinemhi_library_boards): {game_id: {personal, best, struck}} - PinemhiScores.resolve_library_boards read each game's shelves by its db ROMs, title key as the stated fallback
var _pinemhi_rows: Dictionary = {} ## PINEMHI1: PINemHi Personal full row lists by game_id (the personal view of _pinemhi_boards, split out by the setter); the card back renders these
var _pinemhi_best_rows: Dictionary = {} ## BACKFINE: PINemHi TOP10_Best full row lists by game_id (the online view of _pinemhi_boards); the card back's online-best section renders these
var _pinemhi_unsupported: Dictionary = {} ## STRUCKLIGHT: the unsupported game_id set (the struck view of _pinemhi_boards - PINemHi's own NOT SUPPORTED markers, resolved per game by ROM stem, romfind title join as fallback); the front corner's STRUCK state reads it
var _pinemhi_stamp: int = 0 ## PINEMHI1: the rows' name - bumped by set_pinemhi_library_boards when the pushed boards' rows differ; it rides _card_back_key so a standing back heals under its new key
var _wovp_shots_folder: String = "" ## ROOMSUBMIT: the config's screenshots folder, pushed by Main with the boards - the submit panel reads its photos from there
var _wovp_shot_urls: Dictionary = {} ## FIX124: challenge_id -> the db shot URL Main resolved for that challenge, pushed with the boards - a synthetic unowned entry is BORN wearing its shot URL, so no tournament rebuild (the PINemHi weekly push included) can strip it back to the bare title face
var _wovp_fetched_at: int = 0 ## unix time the standing boards landed (0 = never)
var _wovp_live: bool = false ## the standing boards came from a fetch this session (false = the disk cache's)
var _wovp_fetch_error: String = "" ## the last fetch's failure, in words, when it failed - the wall says so rather than dressing stale boards as live
var _wovp_skipped_count: int = 0 ## FIX185: how many challenges/rows the last successful fetch's skip law left out - the warning line states the count; the reasons ride Main's log lines
var _pinemhi2_contests: Array = [] ## PINEMHI2 (Part A): the PINemHi weekly contests (Array of contest Dictionaries from PinemhiWeeklyClient), live or from the disk cache - pushed by Main (set_pinemhi_weekly)
var _pinemhi2_fetched_at: int = 0 ## unix time the standing weekly boards landed (0 = never)
var _pinemhi2_live: bool = false ## the standing weekly boards came from a fetch this session (false = the disk cache's)
var _pinemhi2_fetch_error: String = "" ## the last weekly fetch's failure, in words, when it failed
var _pinemhi2_player_name: String = "" ## his PINemHi registration name (from his own TOP10_Personal files, via Main) - the weekly boards accent his row by exact match
var _pinemhi2_bests: Dictionary = {} ## FIX132: his PINemHi personal best per weekly contest ({contest_id: record}), resolved by Main from his shelf files (PinemhiScores.resolve_weekly_bests) - the weekly boards' best line reads it
var _pinemhi2_shots: Dictionary = {} ## FIX132: the VPS author-shot URL per weekly contest ({contest_id: url}), resolved by Main from the db (the WoVP cards' own art source) - stapled onto each weekly row's entry at build, FIX124's row-data discipline
var _pinemhi2_games: Dictionary = {} ## FIX134: the db game id per weekly contest ({contest_id: game_id}), resolved by Main by ROM (PinemhiScores.resolve_weekly_games) - a contest whose id the scanner maps to a library entry seats its board on that entry, owned, and launches like a WoVP card
var _pinemhi2_art_cache: Dictionary = {} ## FIX132: shot URL -> the decoded art texture the weekly board headers wear (the fill loads each URL once)
var _centre_index: int = 0 ## the shelf index the drum is centred on: the popped card's index in _visible_games (the pop target and the power-on follow it; it is NOT the pad focus - focus may sit on the rail or the strip while the drum stays centred where browsing left it; a letter pick both swings the drum AND lands focus on the centred card: the INTENT law at _jump_to_letter)
var _columns: int = 1 ## the standing view's column count: ceil(visible / 3 bands)
var _swing_to: float = 0.0 ## drum yaw the live swing is heading to (the centred column's angle)
var _swing_duration: float = 0.2 ## the live swing's calibrated length (grows with the column travel; the spring's stiffness derives from it)
var _swing_vel: float = 0.0 ## drum yaw velocity (rad/s), carried across retargets - the glide's continuity lives here
var _swing_cols: float = 1.0 ## the live swing's remaining travel in columns (the spring stiffens with distance: its settle tail grows logarithmically, the duration law only as a square root)
var _swing_journey: bool = false ## a retarget arrived mid-travel in the travel's own direction: the spring softens to the stepping cadence so a held scroll builds to a cruise instead of settling between steps
var _swing_active: bool = false
var _pointer_edge_scroll: PointerEdgeScroll = PointerEdgeScroll.new()
var _scroll_arrows: ScrollEdgeArrows
var _pointer_follow_focus: ClickableQuad = null
var _roll_dir: int = 0 ## FIX163: the production SMOOTH gait's roll direction while a roll stands (0 = no roll; STEPPED never rolls)
var _roll_source: int = 0 ## FIX163: who armed the standing roll - 1 = the stick poll, 2 = pointer edge-scroll (only the source's own release ends it)
var _edge_hold_dir: int = 0 ## FIX163: the direction of the edge-scroll hold in progress, by emitted steps (0 = no edge hold standing)
var _edge_hold_count: int = 0 ## FIX163: emitted steps inside the current edge hold (the second same-direction emission arms the roll, the stick poll's shape)
var _step_from_col: int = -1 ## OPTIMIZE telemetry: the standing step record's origin column (-1 = no step in flight)
var _step_to_col: int = -1 ## OPTIMIZE telemetry: the standing step record's target column
var _step_start_msec: int = 0 ## OPTIMIZE telemetry: when the standing step's travel began
var _pop_awake: bool = true ## OPTIMIZE standing-cost cut: the pop spring loop runs only while awake (a target change, a face landing under a popped card, or motion in flight wakes it; all-settled puts it to sleep)
var _pop_last_target: ClickableQuad = null ## OPTIMIZE standing-cost cut: the pop target the sleeping loop last settled under

var _drum_yaw: float = 0.0 ## the drum's current yaw, radians (== _swing_to at rest)
var _panel_pool: Dictionary = {} ## (game_id, mode, seat) -> {root, launch, frame, plate, label, mode, plate_done, game_id, face_key}: card nodes built once per library adoption and re-seated per view (a rebuild that freed and rebuilt 300+ cards would tax every letter pick - the pick-latency law). FIX140: the key carries the MODE (see _pool_key) - a game standing as both a weekly board and a challenge card holds one node set PER MODE; the pre-fix game_id-only key freed the first mode's root when the second seated. FIX141: the key carries the SEAT too - two rows of one game in one mode (two challenges, two weekly contests) hold one node set PER ROW.
var _plates_pending: bool = false ## a rebuild stood new cards: their nameplates re-derive from the labels' live AABBs until every one settles (see _refresh_card_plate)
var _panel_face_key: Dictionary = {} ## game_id -> the face key its standing texture was filled for ("" = never filled). FIX141: this stamps the game's face CONTENT; each pool entry's own "face_key" stamps that PANEL's wearing of it (see _panel_face_bound_key) - the standing tests require both.
var _panel_window_lo: int = -1 ## the drawn window's first COLUMN (visibility + face fill range), -1 = none yet
var _panel_window_hi: int = -1 ## the drawn window's last COLUMN
## FIX162: the rendered-subject caches that used to stand here
## (_power_subject_cache / _power_on_cache, with their
## per-favourite-state keys and _power_fav_key) are DELETED.
## The power-on's subjects are now the prepared art textures
## themselves (the backglass / the pair On half, via
## _prepared_face_texture's by-path cache), and the badges the
## GRADFIX12 law protects ride the overlay as shader uniforms
## read live at build time — a favourite toggle can never make
## a cached subject stale, because no subject carries a badge
## any more. Every former reader is censused in
## ~/workspace/pvlds-fix162/STATUS.md.
var _power_on_inflight: Dictionary = {} ## game_id -> true while its rendered pair On face renders
var _focusables: Array[ClickableQuad] = []
var _focused: ClickableQuad = null
var _joy_cooldown: float = 0.0
var _joy_hold_dir: Vector2 = Vector2.ZERO ## GRADFIX13 item 3: the direction of the stick hold in progress (ZERO = no hold) - the poll's hold bookkeeping (see the poll in _process)
var _joy_hold_msec: int = 0 ## FIX163: the standing hold's age - the SMOOTH arm requires a deliberate hold (>= 300 ms), not merely a second step decision: a tap's release can reach the poll one frame late, and at slow frame rates that stale poll would otherwise arm the roll on a tap (the smoothroll smoke's tap conviction)
var _joy_hold_steps: int = 0 ## discrete steps fired inside the current continuous hold (in the SMOOTH gait the count arms the roll on the hold's second step - see the poll)
var _joy_axis_state_x: Array = [0, false] ## FIX114: the stick-step hysteresis state for the X axis, [latched direction, reversal-locked] - see _stick_axis_dir
var _joy_axis_state_y: Array = [0, false] ## FIX114: the same for the Y axis
var _joy_step_queued: Vector2 = Vector2.ZERO ## OPTIMIZE finish (hold cadence): one pending hold-REPEAT step (the hold's first step never queues) waiting for the drum to land + rest; cleared on release or direction change, fires only while the stick still holds its direction
var _step_rest_timer: float = 0.0 ## seconds of enforced drum rest left after the last swing landing (STEP_REST_SEC), spent in _process
var _joy_prev_a: bool = false
var _joy_prev_b: bool = false
var _joy_prev_y: bool = false ## Y edge tracking: open the focused card's info (see _process)
var _joy_prev_x: bool = false ## X edge tracking: favorite the focused card (see _process)
var _joy_prev_start: bool = false ## FIX187: START (MENU) edge tracking: cycle the focused tournament card's board faces (see _process)
var _joy_prev_lb: bool = false ## bumper edge tracking: the section slide's page travel (see _process)
var _joy_prev_rb: bool = false
var _joy_prev_lt: bool = false ## trigger edge tracking (GRADFIX10 item 4): the axis reads "down" past TRIGGER_PRESS_THRESHOLD; a wall-anchor step fires only on the crossing, and the trigger must fall back below the threshold before another can fire (see _process)
var _joy_prev_rt: bool = false
var _joy_prev_right: bool = false ## D-pad Right edge tracking: the room's BACK-out press (see _process)
var _joy_right_armed: bool = false ## baseline-release arming: set once THIS room instance has observed D-pad Right released; until then no right-press edge can exit (see _process)
var _joy_b_armed: bool = false ## BACKSTEP: the same baseline-release arming for B's wall BACK - set once THIS room instance has observed B released; until then no B-press edge in the wall can step or exit (see _process)
## Scroll telemetry (the diagnostic build's witness -
## core/scroll_telemetry.gd): observation only. The logger
## is started lazily on the room's first visible frame (by
## then Main's config apply has named the boot wall-motion
## mode), and every hook below only READS the standing
## state - no hook assigns scroll/input state, returns a
## value a decision can consume, or runs when the room is
## hidden. Deleting the hooks restores the shipped build.
var _scroll_telemetry: ScrollTelemetry = ScrollTelemetry.new()
var _scroll_telemetry_started: bool = false

## NEVERBLANK (the law: a card panel's displayed texture
## is only ever REPLACED, never cleared first). The
## instrument: ClickableQuad's assignment probe convicts
## any empty-over-real assignment on a card panel, and the
## eviction paths report dropping a texture a visible
## panel still wears. The fix: cache evictions defer
## while their texture is bound to a visible panel, and
## cache-hit faces bind synchronously at enqueue - in the
## same call stack as the centre change that brought
## their card into the window - so a served face never
## waits behind an in-flight render to be seen.
var _nb_face_clear_count: int = 0 ## assignments of an empty-like texture over a real standing card face (the law: stays 0)
var _nb_evict_bound_count: int = 0 ## cache evictions that dropped a texture bound to a visible card panel (instrument; the fix turns these into deferrals)
var _nb_evict_deferred_count: int = 0 ## evictions deferred because the texture is bound to a visible panel (the fix's account)
var _nb_enqueue_swaps: int = 0 ## cache-hit faces bound synchronously at enqueue (the fix's account)
var _nb_nc_pending: Array = [] ## NC "clearfirst" only: [quad, tex, frames_left] real binds waiting out their clear dwell


func setup(factory: TextureFactory, scanner: LibraryScanner, store: StateStore, xr_enabled: bool) -> void:
	_factory = factory
	_scanner = scanner
	_store = store
	_xr_enabled = xr_enabled
	ClickableQuad.texture_assign_probe = _nb_on_texture_assign ## NEVERBLANK instrument (see _nb_on_texture_assign)
	_build_environment()
	# FIX162 (§4.7): the boot warm-up card — one shader-faced
	# card standing in the room behind the loading screen, so
	# the Compatibility shader compiles at boot, not on the
	# first card the player sees. _process frees it once the
	# wall is ready.
	_warmup_quad = ClickableQuad.new()
	var warmup_tex: Texture2D = TextureFactory.make_solid(Color(0.07, 0.07, 0.11))
	_warmup_quad.setup("warmup", "", warmup_tex, CARD_SIZE)
	_warmup_quad.use_card_face_shader(warmup_tex)
	_warmup_quad.position = Vector3(0.0, 1.3, -2.2)
	add_child(_warmup_quad)
	ClickableQuad.face_point(_warmup_quad, EYE)
	_build_rigs()
	_detail = DetailView.new()
	_detail.setup(factory, store)
	_detail.position = Vector3(0.0, 1.3, -1.72)
	add_child(_detail)
	ClickableQuad.face_point(_detail, EYE)
	_detail.closed.connect(_on_detail_closed)
	_detail.play_requested.connect(_on_detail_play)
	# Return-trip restore (M2): the watchdog's relaunch should land
	# the player exactly where they left - same filter/sort, and the
	# just-played (or last-opened) table's page, selected.
	if _store.view_filter != "" and FILTERS.has(_store.view_filter):
		_filter = _store.view_filter
	if _store.view_sort != "" and SORTS.has(_store.view_sort):
		_sort = _store.view_sort
	_selected_game_id = _store.selected_game_id
	if _selected_game_id == "":
		_selected_game_id = _store.last_played_game_id
	refresh_library()
	if _selected_game_id == "":
		# The dome's boot law (the prototype's DOME1 catch,
		# field-passed): a linear shelf that opens on its
		# first card shows a void on one side - with nothing
		# to restore, the middle card is the honest home.
		# (The flat wall opened on its first page; the drum
		# has no pages to open on.) A saved selection still
		# wins, through _restore_selection below.
		_set_centre((_visible_games.size() - 1) / 2, true)
	_restore_selection()
	boot_centre_index = _centre_index
	boot_visible_count = _visible_games.size()
	print("ROOM SETUP: %d visible, boot centre %d (selected '%s', filter '%s', sort '%s')"
		% [_visible_games.size(), _centre_index, _selected_game_id, _filter, _sort])
	# The boot seating guard (BOOTFIX, convicted on the
	# bootfocus harness against the shipped build): the
	# power-on's subject is the CENTRE (see _update_power),
	# and the centre is seated correctly HERE - on the
	# restored selection, or on the mid-shelf card when
	# there is nothing to restore. But _follow_centre hands
	# the centre to the pointer's hover from the very first
	# frame, and a pointer nobody has moved yet still
	# hovers SOMEWHERE: on the flat path the resting mouse
	# ray lands on some card of the restored column (under
	# the column-major fill, GRADFIX3, often the restored
	# card's own column-mates - the geography changed, the
	# hazard did not), and in the headset a resting laser
	# can lie on any card. That
	# unmeant hover unseated the restore before the
	# power-on's settle ever ran, so the standing
	# performance bound the hovered card while the focus
	# sat on the restored one. The guard holds the
	# seating: until the pointer's hover CHANGES from the
	# resting place recorded when the wall lands, or the
	# focus or the centre is moved by any other path,
	# hover does not drive the centre (see _follow_centre)
	# - the restore does, through the focus. The first
	# genuine point or step releases the guard for the
	# session; the shipped follow law then rules exactly
	# as before.
	if debug_boot_nc != "oldbind":
		_boot_guard = true
		_boot_focus_ref = _focused
		_boot_centre_ref = _centre_index


func refresh_library() -> void:
	_letter_net = "" ## a fresh library lifts any standing net: its set was the old scan's truth
	_strip_frozen_valid = false ## NEXTROUND (item 1): a fresh library re-arms the strip NC's freeze at the new library's first refresh - and in production (NC unset) this is the only trace the seam leaves
	# GRADFIX14 (item 2): the player's place survives an
	# adoption. Before this, every landed scan reset the
	# centre to the shelf's head and dropped the focus, so
	# the wall the player returned to was a wall restarted
	# at zero - a game deep in the shelf (a new "W..." among
	# 374) was not on the wall in front of him until a later
	# view rebuild re-seated his browsing (Chris's post-scan
	# wall, 2026-11-01: World Poker Tour found only after a
	# tournament detour). The place is read from the standing
	# wall BEFORE the recompute: the focused card first,
	# then the centred game, then the restored selection.
	# If the placed game survived the scan it keeps its
	# centre (and its focus, when the focus was its card);
	# if it vanished, the standing fallback stands: centre
	# at the refreshed wall's first card, focus wherever the
	# caller's own landing law puts it (the panel close's
	# rail SETUP stop, or none). The NC seam (oldadopt)
	# restores the reset wholesale.
	var place_id: String = ""
	var place_focus: bool = false
	if debug_gf14_nc != "oldadopt":
		if _focused != null and _panels.has(_focused):
			place_id = _focused.payload
			place_focus = true
		elif _centre_index >= 0 and _centre_index < _visible_games.size():
			place_id = _visible_games[_centre_index].game_id
		elif _selected_game_id != "":
			place_id = _selected_game_id
	# Cached faces belong to the old library's truth (titles,
	# build counts, art can all change under a game_id across
	# a rescan): they die with the library that minted them.
	_face_tex_cache.clear()
	_face_cache_order.clear()
	_art_face_tex_by_path.clear() ## FIX162: the prepared-texture working cache dies with the library too (its textures may be bound on the pooled panels the next line frees)
	_art_face_tex_order.clear()
	_free_panel_pool()
	_recompute_visible()
	_page = 0
	_centre_index = 0
	var place_idx: int = -1
	if place_id != "":
		for i: int in range(_visible_games.size()):
			if _visible_games[i].game_id == place_id:
				place_idx = i
				break
	if place_idx >= 0:
		_centre_index = place_idx
	_rebuild_wall()
	if place_focus and place_idx >= 0 and place_idx < _panels.size():
		_set_focused(_panels[place_idx])


## The card pool dies with its library: every pooled card node
## is freed (they are out of the tree or drum children - either
## way queue_free takes them), and the next rebuild mints fresh
## cards from the new scan's truth. FIX140: the sweep walks the
## pool by entry, so every mode's set for a game is freed
## exactly once under the (game, mode) keying, as it was under
## the old game-only keying.
func _free_panel_pool() -> void:
	for gid: Variant in _panel_pool.keys():
		var nodes: Dictionary = _panel_pool[gid] as Dictionary
		var root: ClickableQuad = nodes.get("root") as ClickableQuad
		if root != null and is_instance_valid(root):
			if root.get_parent() != null:
				root.get_parent().remove_child(root)
			root.queue_free()
	_panel_pool.clear()
	_panel_face_key.clear()
	for cid: Variant in _board_pool.keys():
		var bnodes: Dictionary = _board_pool[cid] as Dictionary
		var broot: MeshInstance3D = bnodes.get("root") as MeshInstance3D
		if broot != null and is_instance_valid(broot):
			if broot.get_parent() != null:
				broot.get_parent().remove_child(broot)
			broot.queue_free()
	_board_pool.clear()
	_board_book.clear()
	_board_nodes.clear()
	_board_base_pos.clear()
	_board_pop_dir.clear()
	_board_tex_cache.clear()


## Take a fresh scanner as the room's library and rebuild
## (Main, when a scan lands). Until this existed the room
## kept the scanner it was built with, so a rescan's results
## only reached the wall through a process relaunch; the
## SETUP panel's scan lands HERE, in the room it was started
## from.
##
## While the SETUP panel stands, the adoption DEFERS: the
## landing used to rebuild the wall behind the open panel in
## the same moment the panel re-rendered its own face, and
## the two texture streams crossed (see TextureFactory) -
## the room woke wearing the panel's textures and bare
## highlight bars (Chris's after-scan strays, 2026-10-25).
## Behind a modal panel a scan changes NOTHING in the room:
## the scanner is held here, the panel alone shows the
## landing (its health and message are Main-fed), and the
## wall adopts the held library ONCE, when the panel closes
## (clear_setup_panel) - the player returns to a Table
## Select wall built cleanly from the new scan.
func adopt_library(scanner: LibraryScanner) -> void:
	if _setup_panel_up:
		_pending_library = scanner
		return
	if _launching_game_id != "":
		# GRADFIX14 (item 2): a scan that lands while the load
		# wait stands is HELD, exactly like the panel's hold -
		# never dropped. Main used to skip this call outright
		# during a wait, so when the launch then FAILED back
		# to the room, the room kept the pre-scan library for
		# the rest of the session while Main ran on the new
		# one. The wait is undisturbed (no rebuild behind it);
		# the held scan adopts when the wait settles back to
		# the wall (end_launch_failed). A successful hand-off
		# exits the process, and the next boot scans fresh.
		_pending_library = scanner
		return
	_scanner = scanner
	refresh_library()


## Adopt a held scan (the panel's close, the load wait's
## settle): the held library becomes the room's, once, and
## the wall rebuilds from it in place.
func _adopt_pending_library() -> void:
	if _pending_library == null:
		return
	var pending: LibraryScanner = _pending_library
	_pending_library = null
	_scanner = pending
	refresh_library()


## After a restore, centre the drum on the selected game and
## put the focus on its card. Runs once at setup; harmless
## no-ops when the game is not in the current filter.
func _restore_selection() -> void:
	if _selected_game_id == "":
		return
	for i: int in range(_visible_games.size()):
		if _visible_games[i].game_id == _selected_game_id:
			_set_centre(i, true)
			if i < _panels.size():
				_set_focused(_panels[i])
			return


## View state outlives the process (the launcher exits on every
## launch), so every view change lands in the store immediately.
func _persist_view() -> void:
	_store.set_view_state(_filter, _sort, _page, _selected_game_id)
	_store.save_to_disk()


# ---------------------------------------------------------------- rigs

func _build_rigs() -> void:
	var origin: XROrigin3D = XROrigin3D.new()
	origin.name = "XROrigin3D"
	add_child(origin)
	_xr_camera = XRCamera3D.new()
	origin.add_child(_xr_camera)
	PointerRig.add_hand_controllers(origin)
	_desk_rig = Node3D.new()
	_desk_rig.position = EYE
	add_child(_desk_rig)
	_desk_camera = Camera3D.new()
	_desk_camera.fov = 70.0
	_desk_camera.current = not _xr_enabled
	_desk_rig.add_child(_desk_camera)
	_rig = PointerRig.new()
	add_child(_rig)
	_rig.xr_active = _xr_enabled
	_rig.vr_scroll_enabled = _vr_stick_scroll ## FIX160: the switch's standing value reaches the gate at build; set_vr_stick_scroll keeps it current
	_rig.mouse_camera = _desk_camera
	_rig.setup_controllers(origin)
	_rig.hover_changed.connect(_on_hover_changed)
	_rig.select_pressed.connect(_on_select)
	_scroll_arrows = ScrollEdgeArrows.new()
	_active_camera().add_child(_scroll_arrows)
	_scroll_arrows.setup(_xr_enabled)


func _active_camera() -> Camera3D:
	return _xr_camera if _xr_enabled else _desk_camera


## QA seam (the seated wall shots, the nav smoke): drop the flat
## camera to a seated player's eye height. The room's geometry is
## tuned around EYE (the face_point target); this moves only the
## desk rig, exactly what a shorter player changes in the headset.
func set_desk_camera_height(y: float) -> void:
	if _desk_rig != null:
		_desk_rig.position.y = y


# ---------------------------------------------------------- environment

func _build_environment() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.012, 0.022)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.34, 0.44)
	env.ambient_light_energy = 0.55
	we.environment = env
	add_child(we)

	# GRADFIX5 (item 2): the floor is RETIRED - convicted as
	# the occluder that ate the sky's lower half (his
	# GRADFIX4 field verdict: "stars look a lot better but
	# disappear on lower half of dome", in BOTH rooms). The
	# GRADFIX4 shells themselves are whole: full spheres
	# centred on the eye, a direction field with no horizon
	# term - read in the shader, there is nothing to fade.
	# What stood in their way was this: a 14 x 14 m opaque
	# plane at y = -0.02 in near-black (0.045, 0.045, 0.065).
	# From the eye at 1.25, EVERY look direction below the
	# horizon meets that slab before it can reach either
	# shell (12 / 30 m) - steeply down it fills the frame,
	# at desk height it is the surface under the rail, and
	# only a grazing band a few degrees deep ever slipped
	# past its edges. The field read exactly that geometry:
	# stars to a clean horizon line, bare black below. The
	# slab was the flat room's ground and the DOME5 census's
	# occluder besides (the prototype's fault #3); in a room
	# whose sky is the point ("floating along in space"),
	# the enclosure is the starfield in every direction,
	# nadir included - the desk and rail now stand over open
	# sky. The census's floor LINE survives as a datum (no
	# label may sink below y = -0.0215); it was always a
	# placement rule, never this mesh.
	# The harness's negative control (PVLDS_GRADFIX5_NC=
	# floor) restores the slab so the sky-nadir legs can
	# fail against the convicted occluder by name.
	if OS.get_environment("PVLDS_GRADFIX5_NC") == "floor":
		var floor_inst: MeshInstance3D = MeshInstance3D.new()
		var plane: PlaneMesh = PlaneMesh.new()
		plane.size = Vector2(14.0, 14.0)
		floor_inst.mesh = plane
		floor_inst.position = Vector3(0.0, -0.02, 0.0)
		var fm: StandardMaterial3D = StandardMaterial3D.new()
		fm.albedo_color = Color(0.045, 0.045, 0.065)
		fm.roughness = 0.95
		floor_inst.material_override = fm
		add_child(floor_inst)

	# The flat room's backdrop cylinder stood here (r 4.4,
	# a dark enclosure around the wall). The graduation
	# retires it: the background stack's starfield shell is
	# the room's enclosure now (see _build_background) - a
	# cylinder at 4.4 would hide every far layer behind it.

	var omni: OmniLight3D = OmniLight3D.new()
	omni.position = Vector3(0.0, 2.6, -0.6)
	omni.light_color = Color(1.0, 0.93, 0.8)
	omni.light_energy = 0.7
	omni.omni_range = 7.0
	add_child(omni)
	for sx: float in [-1.8, 1.8]:
		var spot: SpotLight3D = SpotLight3D.new()
		spot.position = Vector3(sx, 2.9, -0.4)
		spot.light_color = Color(1.0, 0.95, 0.85)
		spot.light_energy = 1.1
		spot.spot_range = 8.0
		spot.spot_angle = 42.0
		add_child(spot)
		spot.look_at(Vector3(sx * 0.4, 1.1, -WALL_RADIUS), Vector3.UP)

	_wall = Node3D.new()
	_wall.name = "Wall"
	add_child(_wall)
	_rail = Node3D.new()
	_rail.name = "Rail"
	add_child(_rail)
	_build_background()


## The room's background stack (the graduation's Stage B,
## banked by the user 2026-10-29): a far starfield shell and
## a near starfield shell - plus the haze the far window
## columns wear. (The stack once also carried a faint
## latitude/longitude wireframe shell and ONE tilted orbit
## ring; the ring was removed in GRADFIX4 and the wireframe
## shell in GRADFIX9, both on the user's order.)
## (see _haze_for). COMFORT LAW: every layer is WORLD-LOCKED
## - the stack hangs on the Room, never on the drum, and no
## layer animates, drifts, or breathes, ever; only the drum
## moves. The one deliberate exception is the harness's NC
## (PVLDS_BG_NC=drum parents the stack to the drum so the
## graduation smoke's world-lock leg can fail by name).
## The starfield dial (the SETUP panel's STARS button rides
## it), with the GRADFIX4 sky-pass semantics: "layered"
## showed both star shells AND drifted them (each on its own
## slow world-space rotation about the viewer - the floating
## parallax the user specced), "flat" shows the far shell
## alone, static, "off" no stars. The dial touches nothing
## else - since GRADFIX9 the two star shells are the whole
## stack. Every layer stays parented to the room
## (world space, centred on the eye): the drift is a
## rotation about the viewer, never a slide with the view.
## STARFIELD (this round): "layered" now stands the star
## VOLUME and its backdrop instead of the two shells (see
## the BG_VOLUME_* constants); "flat" and "off" keep the
## meanings above exactly. The comfort law is unchanged -
## the volume hangs on the room, world-locked, and its
## drift is rotation about the viewer.
func set_starfield_mode(mode: String) -> void:
	_starfield_mode = mode if ["layered", "flat", "off"].has(mode) else "layered"
	_apply_starfield_mode()


func starfield_mode() -> String:
	return _starfield_mode


## The wall motion (FIX163): the gait is real again -
## "smooth" is the production roll driver (a held stick or
## edge dwell rolls; see _roll_extend / _roll_follow),
## "stepped" is the OPTIMIZE discrete step train, kept
## exactly. The SETUP panel's WALL MOTION dial and the
## config both land here; an invalid value resolves to
## "smooth" (the default), never an error. The driver mode
## is the same word: the gait IS the driver.
func set_wall_motion_mode(mode: String) -> void:
	var telemetry_old_mode: String = _wall_motion_mode ## scroll telemetry: the dial event's before (read-only)
	_wall_motion_mode = mode if mode == "stepped" or mode == "smooth" else "smooth"
	if _roll_dir != 0 and _wall_motion_mode != "smooth":
		_end_roll() ## a gait change away from smooth lands the standing roll first
	if _scroll_telemetry_started and telemetry_old_mode != _wall_motion_mode:
		var dial_fields: Dictionary = _telemetry_context()
		dial_fields["old_mode"] = telemetry_old_mode
		dial_fields["new_mode"] = _wall_motion_mode
		dial_fields["source"] = "setup_panel" if _setup_panel_up else "set_wall_motion_mode"
		_telemetry_record("wall_motion_mode_changed", dial_fields)


func wall_motion_mode() -> String:
	return _wall_motion_mode


func _wall_driver_mode() -> String:
	return _wall_motion_mode ## FIX163: the driver is the gait (the roll driver under "smooth", the step train under "stepped")


func wall_driver_mode() -> String:
	return _wall_driver_mode()


## ------------------------------------------------ scroll telemetry hooks
## The witness's read-only hooks (see the state block at
## _scroll_telemetry). _telemetry_context snapshots the
## standing scroll state for a record; nothing here assigns
## anything outside the logger.

func _telemetry_start_if_needed() -> void:
	if _scroll_telemetry_started or not visible:
		return
	_scroll_telemetry_started = _scroll_telemetry.start({
		"build_stamp": ScrollTelemetry.BUILD_STAMP,
		"base_commit": ScrollTelemetry.BASE_COMMIT,
		"face_px": [CARD_FACE_PX.x, CARD_FACE_PX.y], ## GF18-HALFRES: the face texture size in force, so a returned log self-identifies the diagnostic's one variable
		"log_path": ScrollTelemetry.LOG_PATH,
		"wall_motion_mode_at_boot": wall_motion_mode(),
		"wall_driver_mode_at_boot": _wall_driver_mode(),
		"wall_radius": WALL_RADIUS, ## OPTIMIZE telemetry header
		"gait": "stepped", ## OPTIMIZE telemetry header
		"view_at_room_entry": "tournament" if _tournament else "library",
		"filter_at_room_entry": _filter,
		"sort_at_room_entry": _sort,
		"room_mode_at_entry": _mode,
		"visible_games_at_entry": _visible_games.size(),
		"columns_at_entry": _columns,
		"centre_index_at_entry": _centre_index,
	})


func _telemetry_context() -> Dictionary:
	var centre_col: int = -1
	if _centre_index >= 0 and _centre_index < _panels.size():
		centre_col = _grid_coord(_centre_index).x
	return {
		"wall_motion_mode": _wall_motion_mode,
		"wall_driver_mode": _wall_driver_mode(),
		"room_mode": _mode,
		"tournament": _tournament,
		"setup_panel_up": _setup_panel_up,
		"submit_panel_up": _submit_panel_up,
		"placard_up": _placard_up,
		"decl_up": _decl_up,
		"launch_wait": _launching_game_id != "",
		"focused_panel_index": _panels.find(_focused) if _focused != null else -1,
		"centre_index": _centre_index,
		"centre_column": centre_col,
		"columns": _columns,
		"swing_active": _swing_active,
		"swing_target_yaw_deg": rad_to_deg(_swing_to),
		"drum_yaw_deg": rad_to_deg(_drum_yaw),
		"applied_yaw_deg": rad_to_deg(_wall.rotation.y) if _wall != null else rad_to_deg(_drum_yaw),
		"angular_velocity_deg_s": rad_to_deg(_swing_vel),
		"gait": "stepped",
		"roll_dir": _roll_dir,
		"hold_dir_x": _joy_hold_dir.x,
		"hold_dir_y": _joy_hold_dir.y,
		"hold_steps": _joy_hold_steps,
	}


func _telemetry_record(kind: String, fields: Dictionary) -> void:
	if not _scroll_telemetry_started or not visible:
		return
	_telemetry_drain_art_events()
	_scroll_telemetry.record(kind, fields)


## GRADFIX17: stage one art-pipeline event for the scroll
## telemetry log. Callable from any thread (the decode pump
## stages its decode start/end here): the whole cost is one
## mutex, one dictionary append, one unlock. Costs and wall
## stamps are measured BY THE SEAM and carried in fields -
## the record's own t_ms is the drain time (within a frame
## on the main thread, a frame or two for the pump), never
## the evidence. The pending array is capped: a witness
## that grows without bound would become the fault it hunts.
func _art_event(event: String, fields: Dictionary) -> void:
	if _art_tel_mode < 0:
		_art_tel_mode = 0 if OS.get_environment("PVLDS_GF17_TEL") == "off" else 1
	if _art_tel_mode == 0:
		return
	var rec: Dictionary = {"event": event}
	for key: Variant in fields.keys():
		rec[key] = fields[key]
	_art_tel_mutex.lock()
	if _art_tel_pending.size() < 1024:
		_art_tel_pending.append(rec)
	_art_tel_mutex.unlock()


## Main thread only: move staged art events into the log as
## kind "art" records (a NEW kind - the shipped kinds keep
## their exact shape for Chris's A/B reads). Called from
## _telemetry_record, so drains ride the log's own cadence.
func _telemetry_drain_art_events() -> void:
	if not _scroll_telemetry_started:
		return
	_art_tel_mutex.lock()
	var staged: Array[Dictionary] = _art_tel_pending.duplicate()
	_art_tel_pending.clear()
	_art_tel_mutex.unlock()
	for rec: Dictionary in staged:
		_scroll_telemetry.record("art", rec)


## OPTIMIZE round: the wall's residency account - what the
## room's face cache holds at this moment, measured the way
## the GF18 gauge measured it (live face textures, bytes
## estimated from pixel size at 4 bytes/px). This is the
## eviction law's own gauge: resident faces/bytes, the
## evictions since boot, and the law's margin and cap.
func residency_stats() -> Dictionary:
	var face_bytes: int = 0
	for key: Variant in _face_tex_cache.keys():
		var entry: Variant = _face_tex_cache[key]
		if entry is Array:
			var earr: Array = entry as Array
			if earr.size() > 0 and earr[0] is Texture2D:
				var tex: Texture2D = earr[0] as Texture2D
				face_bytes += tex.get_width() * tex.get_height() * 4
	return {
		"resident_faces": _face_tex_cache.size(),
		"resident_bytes": face_bytes,
		"evicted_total": _evicted_total,
		"margin_cols": EVICT_MARGIN_COLS,
		"cap_faces": RESIDENT_FACES_CAP,
	}


## OPTIMIZE round: the staged pipeline's apply account -
## applies since boot, how many landed while the drum
## travelled, and the most that ever landed in one engine
## frame (APPLY_CAP_PER_FRAME is the law; the
## debug_opt_nc="streamahead" seam exists to break it).
func art_frame_stats() -> Dictionary:
	return {
		"applies_total": _applies_total,
		"applies_during_travel": _applies_during_travel,
		"max_applies_one_frame": _applies_max_one_frame,
		"swaps_total": _swaps_total,
		"swaps_during_travel": _swaps_during_travel,
		"max_swaps_one_frame": _swaps_max_one_frame,
	}


## Count one landed staged apply (the apply-cap account).
func _note_apply(travelling: bool) -> void:
	_applies_total += 1
	if travelling:
		_applies_during_travel += 1
	var fid: int = Engine.get_process_frames()
	if fid != _applies_frame_id:
		_applies_frame_id = fid
		_applies_this_frame = 0
	_applies_this_frame += 1
	_applies_max_one_frame = maxi(_applies_max_one_frame, _applies_this_frame)


## Count one landed staged SWAP (FACECACHE): a fill the
## composed-face cache served as a pointer swap. Swaps ride
## their own account - the apply cap exists to bound the
## main-thread cost of composed RENDERS, and a swap is not
## one (the GF18 measurement put it at ~0.34 ms), so a swap
## never spends the cap's frame and never inflates its max.
func _note_swap(travelling: bool) -> void:
	_swaps_total += 1
	if travelling:
		_swaps_during_travel += 1
	var fid: int = Engine.get_process_frames()
	if fid != _swaps_frame_id:
		_swaps_frame_id = fid
		_swaps_this_frame = 0
	_swaps_this_frame += 1
	_swaps_max_one_frame = maxi(_swaps_max_one_frame, _swaps_this_frame)


## OPTIMIZE telemetry: a step's travel began (from _set_centre's
## retarget). Chained retargets mid-swing extend the standing
## step's target; the record lands when the swing lands.
func _step_begin(from_col: int, to_col: int) -> void:
	if _step_from_col < 0:
		_step_from_col = from_col
		_step_start_msec = Time.get_ticks_msec()
	_step_to_col = to_col


## OPTIMIZE telemetry: the standing step landed - emit its
## record with the measured settle duration.
func _step_landed() -> void:
	if _step_from_col < 0:
		return
	var fields: Dictionary = _telemetry_context()
	fields["from_centre"] = _step_from_col
	fields["to_centre"] = _step_to_col
	fields["settle_ms"] = float(Time.get_ticks_msec() - _step_start_msec)
	_telemetry_record("step", fields)
	_step_from_col = -1
	_step_to_col = -1


## STARFIELD: the legacy sky (the two shells standing in
## layered) is what the NC seams PVLDS_BG_NC=shells and =uv
## stand - the shipped sky is the volume.
func _bg_legacy_sky() -> bool:
	return debug_bg_nc == "shells" or debug_bg_nc == "uv"


## A radius's place on the volume's log scale: 0 at the
## near edge (BG_VOLUME_RADII[0]), 1 at the far edge. Drift
## rate, size shrink and dimming all read this one scale.
func _volume_log_t(radius: float) -> float:
	var r_min: float = BG_VOLUME_RADII[0]
	var r_max: float = BG_VOLUME_RADII[BG_VOLUME_RADII.size() - 1]
	return clampf(log(radius / r_min) / log(r_max / r_min), 0.0, 1.0)


## A band's drift rate: the standing endpoints (near
## BG_DRIFT_NEAR_DEG, far BG_DRIFT_FAR_DEG) interpolated on
## the log scale - nearer bands turn faster, by depth.
func _volume_rate(radius: float) -> float:
	return lerpf(BG_DRIFT_NEAR_DEG, BG_DRIFT_FAR_DEG, _volume_log_t(radius))


func _apply_starfield_mode() -> void:
	var legacy: bool = _bg_legacy_sky()
	if _bg_starfield != null:
		# The far shell stands in FLAT (its shipped seat) and
		# under a legacy seam in layered; the volume's layered
		# sky replaces it otherwise.
		_bg_starfield.visible = _starfield_mode == "flat" or (legacy and _starfield_mode == "layered")
	if _bg_starfield_near != null:
		_bg_starfield_near.visible = legacy and _starfield_mode == "layered"
	if _bg_backdrop != null:
		_bg_backdrop.visible = not legacy and _starfield_mode == "layered"
	for band: MultiMeshInstance3D in _bg_volume_bands:
		band.visible = not legacy and _starfield_mode == "layered"


## The drift, one frame's worth (GRADFIX4 item 5d): in
## LAYERED mode each star shell turns about the viewer at
## its own speed (BG_DRIFT_*_DEG) - world-space rotation, so
## a head turn sweeps both layers across the view opposite
## the turn, the near layer faster, with the drift adding
## on top. FLAT and OFF stand still. Called from _process;
## never gated on input state. STARFIELD: the shipped
## layered sky is the volume - each BAND turns at its own
## depth-scaled rate between the same endpoints (see
## _volume_rate); the shell path below survives only for
## the legacy NC seams.
func _update_background(delta: float) -> void:
	if _starfield_mode != "layered":
		return
	if _bg_legacy_sky():
		if _bg_starfield != null:
			_bg_starfield.rotation.y += deg_to_rad(BG_DRIFT_FAR_DEG) * delta
		if _bg_starfield_near != null:
			_bg_starfield_near.rotation.y += deg_to_rad(BG_DRIFT_NEAR_DEG) * delta
		return
	# STARFIELD: each volume band turns at its own
	# depth-scaled rate - one rotation increment per band,
	# nothing allocated, nothing else touched.
	for i: int in range(_bg_volume_bands.size()):
		var band: MultiMeshInstance3D = _bg_volume_bands[i]
		band.rotation.y += deg_to_rad(_volume_rate(BG_VOLUME_RADII[i])) * delta


## The standing sky's measurable pair, far first: the two
## shells under a legacy seam, the volume's outermost and
## innermost bands in the shipped layered sky. The sky
## proofs isolate and read these two.
func starfield_sky_pair() -> Array:
	if _bg_legacy_sky():
		return [_bg_starfield, _bg_starfield_near]
	if _bg_volume_bands.is_empty():
		return [_bg_starfield, _bg_starfield_near]
	return [_bg_volume_bands[_bg_volume_bands.size() - 1], _bg_volume_bands[0]]


## STARFIELD: the volume's band nodes, near to far (the
## proofs read them; empty before the background builds).
func starfield_volume_bands() -> Array:
	var out: Array = []
	for band: MultiMeshInstance3D in _bg_volume_bands:
		out.append(band)
	return out


## STARFIELD: the starless backdrop node (LAYERED only).
func starfield_backdrop_node() -> MeshInstance3D:
	return _bg_backdrop


## STARFIELD: whether the volume is the standing sky right
## now (layered dialled, no legacy seam, bands built).
func starfield_volume_standing() -> bool:
	return not _bg_legacy_sky() and _starfield_mode == "layered" and not _bg_volume_bands.is_empty()


## STARFIELD: one star's standing local position in a
## volume band (band 0 = innermost), read off the band's
## own instance data - the parallax proofs project these.
func starfield_volume_star(band_idx: int, star_idx: int) -> Vector3:
	if band_idx < 0 or band_idx >= _bg_volume_bands.size():
		return Vector3.ZERO
	var mm: MultiMesh = _bg_volume_bands[band_idx].multimesh
	if mm == null or star_idx < 0 or star_idx >= mm.instance_count:
		return Vector3.ZERO
	return mm.get_instance_transform(star_idx).origin




## FIELDPASS: one star's standing instance colour in a
## volume band - the tint census's read (the starfield
## smoke judges the warm/blue/neutral mix off these).
func starfield_volume_star_color(band_idx: int, star_idx: int) -> Color:
	if band_idx < 0 or band_idx >= _bg_volume_bands.size():
		return Color(0, 0, 0, 0)
	var mm: MultiMesh = _bg_volume_bands[band_idx].multimesh
	if mm == null or star_idx < 0 or star_idx >= mm.instance_count:
		return Color(0, 0, 0, 0)
	return mm.get_instance_color(star_idx)


## The drift's standing state (the sky-pass proofs read it):
## the standing pair's accumulated world-space yaws about
## the viewer, plus the volume's own census when it stands.
func starfield_drift_state() -> Dictionary:
	var pair: Array = starfield_sky_pair()
	var far_node: Node3D = pair[0] as Node3D
	var near_node: Node3D = pair[1] as Node3D
	var volume_standing: bool = not _bg_legacy_sky() and _starfield_mode == "layered" and not _bg_volume_bands.is_empty()
	var band_yaws: Array = []
	var band_rates: Array = []
	var star_count: int = 0
	for i: int in range(_bg_volume_bands.size()):
		band_yaws.append(rad_to_deg(_bg_volume_bands[i].rotation.y))
		band_rates.append(_volume_rate(BG_VOLUME_RADII[i]))
		if _bg_volume_bands[i].multimesh != null:
			star_count += _bg_volume_bands[i].multimesh.instance_count
	return {
		"mode": _starfield_mode,
		"far_yaw_deg": rad_to_deg(far_node.rotation.y) if far_node != null else 0.0,
		"near_yaw_deg": rad_to_deg(near_node.rotation.y) if near_node != null else 0.0,
		"far_speed_deg_s": BG_DRIFT_FAR_DEG,
		"near_speed_deg_s": BG_DRIFT_NEAR_DEG,
		"volume": volume_standing,
		"band_count": _bg_volume_bands.size(),
		"band_radii": BG_VOLUME_RADII.duplicate(),
		"band_yaws_deg": band_yaws,
		"band_rates_deg_s": band_rates,
		"star_count": star_count,
		"backdrop_visible": _bg_backdrop != null and _bg_backdrop.visible,
	}


func _build_background() -> void:
	_bg_root = Node3D.new()
	_bg_root.name = "BackgroundStack"
	if debug_bg_nc == "drum" and _wall != null:
		_wall.add_child(_bg_root)
	else:
		add_child(_bg_root)
	# The starfield shell: one inward sphere, a procedural
	# direction-field star shader - no texture, the room's
	# far enclosure (it replaces the flat room's backdrop
	# cylinder, retired above). In LAYERED mode it drifts on
	# its own world-space rotation (see _update_background).
	var stars: MeshInstance3D = MeshInstance3D.new()
	stars.name = "StarfieldShell"
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = BG_STAR_RADIUS
	sphere.height = BG_STAR_RADIUS * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	stars.mesh = sphere
	var sm: ShaderMaterial = ShaderMaterial.new()
	var sh: Shader = Shader.new()
	sh.code = BG_STAR_SHADER_UV if debug_bg_nc == "uv" else BG_STAR_SHADER
	sm.shader = sh
	stars.material_override = sm
	stars.position = EYE
	_bg_root.add_child(stars)
	_bg_starfield = stars
	# The near star shell (the GRAD FIX round): a second,
	# nearer sphere of brighter, sparser pinpoints with no
	# sky of its own - the far shell shows through it.
	# Layered mode stands both and drifts both (the field
	# parallaxes under head motion AND under the drift);
	# flat keeps the far shell alone, static; off kills
	# both. Both shells stay centred on the eye in world
	# space, like every layer.
	var near_stars: MeshInstance3D = MeshInstance3D.new()
	near_stars.name = "StarfieldNearShell"
	var near_sphere: SphereMesh = SphereMesh.new()
	near_sphere.radius = BG_STAR_NEAR_RADIUS
	near_sphere.height = BG_STAR_NEAR_RADIUS * 2.0
	near_sphere.radial_segments = 48
	near_sphere.rings = 24
	near_stars.mesh = near_sphere
	var nsm: ShaderMaterial = ShaderMaterial.new()
	var nsh: Shader = Shader.new()
	nsh.code = BG_STAR_NEAR_SHADER_UV if debug_bg_nc == "uv" else BG_STAR_NEAR_SHADER
	nsm.shader = nsh
	near_stars.material_override = nsm
	near_stars.position = EYE
	_bg_root.add_child(near_stars)
	_bg_starfield_near = near_stars
	# GRADFIX9: the wireframe shell is REMOVED (Chris's
	# order, 2026-10-31 - "drop the wireframe shell
	# entirely, like the ring and the fins"). The dome's
	# faint latitude/longitude line shell read, looking
	# straight down, as lines converging at a central point
	# and radiating outward over the whole globe - the
	# nadir pole pinch his capture showed. No builder, no
	# mesh, no field remains; wireframe_shell_count() is
	# the standing census and the smokes assert zero.
	# Nothing replaces it: the stack is the two star
	# shells alone.
	# GRADFIX4 (item 5e): the orbit ring is REMOVED. The old
	# 63/17 tilt read as a straight scratch line across the
	# sky from below (his capture), and the reworked 32/7
	# tilt with a thicker tube still read as a band, not a
	# ring, in the level and below grabs - a 9 m great circle
	# only ever shows a gently curved arc inside a headset's
	# field of view, never a closed ring. The task's fork
	# named the outcome: rework until it reads as a ring, or
	# remove it. The drifting pinpoint layers are the sky
	# now; _bg_ring stays null and background_layers() omits
	# it.
	_build_star_volume()
	_apply_starfield_mode()


## STARFIELD: the volume itself (see the BG_VOLUME_*
## constants): a starless backdrop sphere, then the bands
## of real star positions. Every instance is written ONCE
## here - transforms face the eye (each quad's basis aims
## its face at the centre the bands hang on), colours carry
## tint x depth-dim x per-star shade. Nothing in the
## volume is touched per frame except the bands' own
## rotations (see _update_background).
func _build_star_volume() -> void:
	var backdrop: MeshInstance3D = MeshInstance3D.new()
	backdrop.name = "StarfieldBackdrop"
	var bsphere: SphereMesh = SphereMesh.new()
	bsphere.radius = BG_BACKDROP_RADIUS
	bsphere.height = BG_BACKDROP_RADIUS * 2.0
	bsphere.radial_segments = 48
	bsphere.rings = 24
	backdrop.mesh = bsphere
	var bsm: ShaderMaterial = ShaderMaterial.new()
	var bsh: Shader = Shader.new()
	bsh.code = BG_BACKDROP_SHADER
	bsm.shader = bsh
	backdrop.material_override = bsm
	backdrop.position = EYE
	_bg_root.add_child(backdrop)
	_bg_backdrop = backdrop
	# One shared quad and shader for every star in the field.
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2.ONE
	var qsm: ShaderMaterial = ShaderMaterial.new()
	var qsh: Shader = Shader.new()
	# FIELDPASS (item 1): the falloff shader is the shipped
	# shape; the NC seam restores the flat square.
	qsh.code = BG_VOLUME_STAR_SHADER_FLAT if debug_fieldpass_nc == "squares" else BG_VOLUME_STAR_SHADER
	qsm.shader = qsh
	quad.material = qsm
	_bg_volume_mat = qsm ## the volume's one shared star material
	var r_min: float = BG_VOLUME_RADII[0]
	for band_idx: int in range(BG_VOLUME_RADII.size()):
		var radius: float = BG_VOLUME_RADII[band_idx]
		var count: int = int(round(BG_VOLUME_COUNT_BASE * pow(radius / r_min, BG_VOLUME_COUNT_GROWTH)))
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = quad
		mm.instance_count = count
		# One fixed seed per band: the field is the same
		# field on every boot and every machine.
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 7919 + band_idx * 104729
		var log_t: float = _volume_log_t(radius)
		var angular: float = BG_VOLUME_STAR_DEG * lerpf(1.0, BG_VOLUME_FAR_SHRINK, log_t)
		var base_size: float = radius * tan(deg_to_rad(angular))
		var bright: float = lerpf(1.0, BG_VOLUME_FAR_DIM, log_t)
		for s: int in range(count):
			var z: float = rng.randf_range(-1.0, 1.0)
			var theta: float = rng.randf() * TAU
			var ring_r: float = sqrt(maxf(0.0, 1.0 - z * z))
			var dir: Vector3 = Vector3(ring_r * cos(theta), z, ring_r * sin(theta))
			var pos: Vector3 = dir * radius
			var up: Vector3 = Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
			var spread: float = 1.0 if debug_fieldpass_nc == "squares" else BG_VOLUME_POINT_SPREAD
			var basis: Basis = Basis.looking_at(dir, up).scaled(Vector3.ONE * base_size * spread * rng.randf_range(0.75, 1.25))
			mm.set_instance_transform(s, Transform3D(basis, pos))
			var shade: float = bright * rng.randf_range(0.55, 1.0)
			# FIELDPASS (item 1): the per-star tint - the
			# reference field's own mix: most stars neutral,
			# a faint warm and a faint blue minority.
			var tint_roll: float = rng.randf()
			var tint: Color = BG_VOLUME_TINT_NEUTRAL
			if tint_roll > 0.92:
				tint = BG_VOLUME_TINT_WARM
			elif tint_roll > 0.84:
				tint = BG_VOLUME_TINT_BLUE
			mm.set_instance_color(s, Color(tint.r * shade, tint.g * shade, tint.b * shade))
		var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
		node.name = "StarfieldVolumeBand%d" % band_idx
		node.multimesh = mm
		node.custom_aabb = AABB(Vector3.ONE * -(radius + 2.0), Vector3.ONE * (radius + 2.0) * 2.0)
		node.position = EYE
		_bg_root.add_child(node)
		_bg_volume_bands.append(node)


## The haze a card wears by its column's distance from the
## centre (the background stack's fourth layer): full
## presence inside 6 columns, easing to HAZE_FLOOR at the
## window's edge - far cards dim and cool into the room
## instead of ending at a hard window edge.
func _haze_for(idx: int) -> float:
	if _centre_index < 0 or idx < 0 or idx >= _visible_games.size():
		return 1.0
	var dist: int = absi(_grid_coord(idx).x - _grid_coord(_centre_index).x)
	if dist <= 6:
		return 1.0
	return lerpf(1.0, HAZE_FLOOR, clampf(float(dist - 6) / 4.0, 0.0, 1.0))


# -------------------------------------------------------------- library

func _recompute_visible() -> void:
	_filter_note = ""
	_collect_visible()
	# Empty-net guard (the letter-jump round): a standing net
	# whose last member just left the filter's set (the last
	# THE favorite un-flagged from inside the net) must not
	# present as an empty room either - the net lifts, the
	# plain filtered list shows, and the banner says why.
	# The Tournament Room is exempt from both guards below:
	# its empty states (no key, no live challenges, a failed
	# fetch) are real states with their own state panel, not
	# a broken filter to fall back from.
	if not _tournament and _visible_games.is_empty() and _letter_net != "" and _scanner != null and not _scanner.games.is_empty():
		_filter_note = "%s view is empty here - showing the full list" % _letter_net
		_letter_net = ""
		_collect_visible()
	# Empty-filter guard: a filter that matches nothing in a non-empty
	# library must never present as an empty room (that is exactly how
	# the sample-database trap showed up in the field - a black wall
	# and "1/1"). Fall back to ALL and let the banner say why. VR
	# stays the default only when VR-tagged games actually exist.
	if not _tournament and _filter != "all" and _visible_games.is_empty() and _scanner != null and not _scanner.games.is_empty():
		_filter_note = "%s filter found none - showing ALL" % str(FILTER_LABELS[_filter])
		_filter = "all"
		_collect_visible()
	var pages: int = page_count()
	if _page >= pages:
		_page = maxi(0, pages - 1)


## The current filter's collection, unsorted and net-free:
## the set the wall draws from, and the set the alphabet
## strip's presence is read over (the strip indexes what the
## filter could show, never just the standing net's members -
## its letters must stay pickable from inside a net view,
## because picking one is how the net exits).
func _collect_filtered() -> Array[GameEntry]:
	var source: Array[GameEntry] = []
	if _scanner == null:
		return source
	if _filter == "recents":
		for gid: String in _store.recents:
			var g: GameEntry = _scanner.game_by_id(gid)
			if g != null:
				source.append(g)
	else:
		# GRADFIX11: the NEW filter's judging instant,
		# taken once per collection so every game in the
		# set is judged against the same clock.
		var now: int = int(Time.get_unix_time_from_system())
		for g: GameEntry in _scanner.games:
			match _filter:
				"all":
					source.append(g)
				"vr":
					if g.is_vr_tagged():
						source.append(g)
				"favorites":
					if _store.is_favorite(g.game_id):
						source.append(g)
				"new":
					if g.is_new(now):
						source.append(g)
	return source


func _collect_visible() -> void:
	if _tournament:
		# The Tournament Room's wall: one panel per live
		# challenge (or a single state panel saying why there
		# are none), in the league's own order - no sort, no
		# net. _tournament_rows stays aligned 1:1 with
		# _visible_games; the games are the matched library
		# entries (launchable) or synthetic stand-ins for
		# tables he does not own and for state panels (inert).
		_tournament_rows = _build_tournament_rows()
		_visible_games = []
		for r: Variant in _tournament_rows:
			_visible_games.append((r as Dictionary)["game"] as GameEntry)
		return
	_tournament_rows = []
	var source: Array[GameEntry] = _collect_filtered()
	if _letter_net != "":
		# The net view: exactly the net's members out of the
		# filter's set, in title order - the THE set sorted by
		# the word after "The" falls out of the name sort,
		# whose key is the sort title (see _title_key).
		var members: Array[GameEntry] = []
		for g: GameEntry in source:
			if LetterIndex.in_net(g.title, _letter_net):
				members.append(g)
		source = members
	_visible_games = source
	if _letter_net != "":
		_sort_by_name()
	elif _filter == "new":
		# GRADFIX11: the NEW filter's standing order is
		# recency - newest first - not the SORT stop's
		# order. The letter net above still name-sorts
		# (a letter pick stays inside NEW, as it does in
		# favorites), and recents below still keeps its
		# store order; the SORT stop keeps governing the
		# other filters exactly as before.
		_sort_by_newness()
	elif _filter != "recents":
		_sort_visible()


## ------------------------------------------------------ Tournament Room

## Main's delivery of the WoVP state: whose key, the
## last-good boards (live or the disk cache's), when they
## landed, and the last fetch's failure when it failed. The
## wall renders exactly this and nothing else - no boards
## are ever invented locally, and a failed refresh keeps
## the last good boards WITH their stamp and the failure
## stated (see _tournament_banner_line), never dressed as
## live.
## NEXTROUND (item 4): Main's push of the PINemHi personal
## bests it read from the player's own install (the room
## never touches the disk for this). A changed map re-seats
## the standing boards - their content keys carry the best.
## SCOREMARK: the front mark's truth for one game - it
## holds at least one of the player's own PINemHi Personal
## rows in the map Main pushed (RoomSpecs.pinemhi_marked
## carries the semantics + the NC seams). The front face
## key's pmh segment and every front spec read this, so a
## rows push re-names and re-renders exactly the fronts
## whose mark state moved.
func _has_pinemhi_score(game: GameEntry) -> bool:
	return RoomSpecs.pinemhi_marked(game, _pinemhi_rows, _pinemhi_best_rows)


## PINEMHI MARKS + STRUCKLIGHT: the corner's three-state
## value for one game (RoomSpecs.pinemhi_mark_state carries
## the semantics + the honesty rule + the precedence).
## HOLLOW rides the Best rows Main pushes for the card
## backs; STRUCK rides the unsupported set from the same
## resolved push (the monitor's own NOT SUPPORTED markers,
## resolved per game by ROM stem, romfind join as
## fallback). Every front consumer reads this: the specs,
## the detail hand-off, and the face keys (via
## _pmh_segment), so a push re-names and re-renders
## exactly the fronts whose state moved.
func _pinemhi_mark(game: GameEntry) -> int:
	return RoomSpecs.pinemhi_mark_state(game, _pinemhi_rows, _pinemhi_best_rows, _pinemhi_unsupported)


## The face key's mark segment: |pmh1 / |pmh2 / |pmh3, or
## nothing when the corner is unmarked. (The flipped back's
## keys carry their own |pmh0 / |pmh1 rows-presence segment
## - a different stamp for a different face, untouched.)
func _pmh_segment(game: GameEntry) -> String:
	var mark: int = _pinemhi_mark(game)
	return "" if mark == RoomSpecs.PINEMHI_MARK_NONE else "|pmh" + str(mark)


func set_pinemhi_bests(bests: Dictionary) -> void:
	if bests == _pinemhi_bests:
		return
	_pinemhi_bests = bests
	if _tournament:
		# The boards' content keys carry the best line, so
		# a re-render under the new key is the refresh's
		# whole job (the render's own key check decides).
		for idx: int in range(_board_nodes.size()):
			_render_tournament_board(idx)


## FIX137: Main's ONE push of the library PINemHi boards
## (PinemhiScores.resolve_library_boards - every game's
## personal + online rows resolved by its db ROMs, the
## title key as the stated fallback, the struck evidence
## resolved with them). This setter is the only door the
## data enters by: it splits the resolved boards into the
## three standing views (Personal rows, Best rows, the
## unsupported set - all keyed by game_id now, never by
## title shape, so two same-titled games can no longer
## wear one board between them) and applies the standing
## disciplines the three retired pushes carried:
## - the rows' stamp is their name: when a push carries
##   different rows (either shelf), the stamp bumps and a
##   back standing open re-renders under its new key -
##   the heal. A repeat push of the same boards touches
##   nothing: no churn. Under PVLDS_BACKTRIM_NC=nostamp
##   the stamp never bumps and the heal never runs, so
##   the backtrim legs fail by name against the stale back.
## - the same push moves the FRONT marks (a game that
##   gained its first Personal row, lost its last, gained
##   a Best record, or gained a NOT SUPPORTED marker
##   re-names its front through the key's pmh segment),
##   so any changed view re-asks the standing faces; the
##   fill's own key check leaves unchanged faces
##   unrendered, and its state-row guard keeps tournie
##   boards out of it.
func set_pinemhi_library_boards(boards: Dictionary) -> void:
	var rows_map: Dictionary = {}
	var best_map: Dictionary = {}
	var unsup_map: Dictionary = {}
	for gid: Variant in boards.keys():
		var entry: Dictionary = boards[gid] as Dictionary
		var personal: Dictionary = entry.get("personal", {}) as Dictionary
		if not personal.is_empty():
			rows_map[gid] = personal
		var best: Dictionary = entry.get("best", {}) as Dictionary
		if not best.is_empty():
			best_map[gid] = best
		if bool(entry.get("struck", false)):
			unsup_map[gid] = true
	var rows_changed: bool = rows_map != _pinemhi_rows
	var best_changed: bool = best_map != _pinemhi_best_rows
	var unsup_changed: bool = unsup_map != _pinemhi_unsupported
	if not rows_changed and not best_changed and not unsup_changed:
		_pinemhi_boards = boards
		return
	_pinemhi_boards = boards
	_pinemhi_rows = rows_map
	_pinemhi_best_rows = best_map
	_pinemhi_unsupported = unsup_map
	if (rows_changed or best_changed) and RoomSpecs.backtrim_nc != "nostamp":
		_pinemhi_stamp += 1
		if _flip_idx >= 0:
			_flip_key = _card_back_key(_flip_idx)
			_refresh_card_back()
	for idx: int in range(_panels.size()):
		_fill_one_face(idx, _gen)


## CARDBACK: Main's push of the IPDB cache (facts by game
## id + the cache stamp). PINEMHI1: the facts' consumer
## is the loading marquee now, which reads this map live
## at raise time - no standing render keys on the facts,
## so the push simply stores them (the BACKTRIM back
## heal retired with the Spec Sheet it served).
func set_ipdb_facts(facts: Dictionary, stamp: int) -> void:
	_ipdb_facts = facts
	_ipdb_stamp = stamp


## FIX157: THE tournament place law - the one rebuild every
## tournament data landing runs (set_wovp_data and
## set_pinemhi_weekly both call this; the law used to be
## carried as two copies, and the copies are where this
## bug breed lives). The player's place survives a boards
## landing: _rebuild_wall drops the focus to nothing, and a
## fetch lands on every tournament entry (the rail press
## asks for one; a return restore asks too) - so a player
## standing focused on a panel when the live boards arrived
## lost his focus to the rebuild, and the return landing's
## seat with it (the RETURN round's submit loop: exit
## table, back at its board, Y - with no focus there is no
## Y). The place is read BEFORE the recompute and re-seated
## after, when it still stands: the focused panel's game
## and - FIX157 - its POOL SEAT, or the rail stop the focus
## stands on. The seat matters because one game can stand
## at several seats (a WoVP challenge card and a PINemHi
## weekly board of the same table): the game alone names
## the FIRST match, so a weekly return the restore had
## seated on its board was moved to the game's challenge
## card by the boot fetch's landing (convicted on the
## return smoke's WEEKLY scenario: the place law re-seated
## Medieval Madness wk:main -> ch:fixture-ch-extra-bw2).
## The seat names the place first; the game keeps its
## standing road for places that carry no seat (a seat
## that no longer stands falls back to the game's first
## standing panel, exactly the pre-FIX157 landing). Focus
## anywhere else (a modal panel's quads) reads no place and
## keeps the rebuild's own landing exactly. The FOCUSFIX
## tail completes a cold entry's seat: no real challenge
## stood before this rebuild (only the notice panel), the
## preserved place is the TOURNAMENT stop the entry landed
## on, and the centred row is now a challenge - focus moves
## up to the centred challenge card, so real and drawn
## focus agree after the rebuild too.
func _tournament_place_law_rebuild() -> void:
	var place_id: String = ""
	var place_seat: String = ""
	var place_stop: String = ""
	if _focused != null and _panels.has(_focused):
		place_id = _focused.payload
		place_seat = pool_seat_for_idx(_panels.find(_focused))
	elif _focused != null:
		# A rail stop's focus is a place too: a return that
		# lands at the room's default (the TOURNAMENT stop)
		# must still be standing on it after the entry
		# fetch's rebuild, not nowhere.
		for k: Variant in _rail_quads.keys():
			if _rail_quads[k] == _focused:
				place_stop = str(k)
				break
	# FOCUSFIX: was a real challenge standing before this
	# rebuild? A cold entry (no cached boards) can only
	# stand its notice panel, so its seat waits for the
	# boards themselves - read BEFORE the recompute.
	var had_challenge: bool = false
	for row0: Variant in _tournament_rows:
		if str((row0 as Dictionary).get("kind", "")) == "challenge":
			had_challenge = true
			break
	_recompute_visible()
	_rebuild_wall()
	var seated: bool = false
	if place_seat != "":
		var sidx: int = _tournament_row_index_for_seat(place_seat)
		if sidx >= 0:
			_set_centre(sidx, true)
			if sidx < _panels.size():
				_set_focused(_panels[sidx])
			seated = true
	if not seated and place_id != "":
		for i: int in range(_visible_games.size()):
			if _visible_games[i].game_id == place_id:
				_set_centre(i, true)
				if i < _panels.size():
					_set_focused(_panels[i])
				break
	elif not seated and place_stop != "":
		_land_on_rail_stop(place_stop)
	if not had_challenge and place_stop == "tournament" and debug_focus_nc != "tournland" \
			and _centre_index >= 0 and _centre_index < _tournament_rows.size() \
			and str((_tournament_rows[_centre_index] as Dictionary).get("kind", "")) == "challenge":
		_land_on_wall_card()


func set_wovp_data(d: Dictionary) -> void:
	_wovp_has_key = bool(d.get("has_key", false))
	_wovp_user_id = str(d.get("user_id", ""))
	_wovp_shots_folder = str(d.get("shots_folder", _wovp_shots_folder))
	_wovp_challenges = []
	var arr: Variant = d.get("challenges", [])
	if arr is Array:
		var a: Array = arr
		for c: Variant in a:
			if c is WovpChallenge:
				_wovp_challenges.append(c)
	_wovp_fetched_at = int(d.get("fetched_at", 0))
	_wovp_live = bool(d.get("live", false))
	_wovp_fetch_error = str(d.get("fetch_error", ""))
	_wovp_skipped_count = int(d.get("skipped_count", 0))
	_wovp_fetch_seq = int(d.get("fetch_seq", 0))
	# FIX124: the per-challenge shot URLs ride the same
	# push, stored BEFORE the recompute below rebuilds
	# the rows - a synthetic unowned entry reads its URL
	# from this map at birth (see _tournament_unowned_game).
	if d.has("shot_urls") and d.get("shot_urls") is Dictionary:
		_wovp_shot_urls = (d.get("shot_urls") as Dictionary).duplicate()
	if _tournament:
		# RETURN round: the player's place survives a boards
		# landing. _rebuild_wall drops the focus to nothing,
		# and a fetch lands on every tournament entry (the
		# rail press asks for one; a return restore asks too) -
		# so a player standing focused on a challenge card
		# when the live boards arrived lost his focus to the
		# rebuild, and the return landing's seat with it (the
		# submit loop's first step: exit table, back at its
		# board, Y - with no focus there is no Y). The law
		# itself is the one tournament place law now (FIX157:
		# _tournament_place_law_rebuild, shared with
		# set_pinemhi_weekly - the two carried copies are
		# where the same-game wrong-seat bug lived).
		_tournament_place_law_rebuild()
	else:
		# Fresh boards can give the flipped card a back it
		# did not have (or change the one it has): the back's
		# key carries the fetch stamp, so a re-render under
		# the new key is the refresh's whole job.
		if _flip_idx >= 0:
			_flip_key = _card_back_key(_flip_idx)
			_refresh_card_back()
	# Fresh WoVP data re-derives the tournie borders
	# (GRADFIX8 item 4): a challenge that appeared gains
	# its ring, one that ended loses it - on the standing
	# wall, without waiting for a rebuild.
	_apply_tourney_borders()
	# SUBMITPANEL (Part B): if the submit panel's read-back
	# is armed, this push may be the fresh fetch it waits
	# on - judge it (the sequence inside decides whether
	# anything actually landed).
	_rb_evaluate()


## PINEMHI2 (Part A): Main's delivery of the PINemHi
## weekly state - the three contests (live or the disk
## cache's), when they landed, whether they are live, the
## last fetch's failure, and his PINemHi name for the
## his-row accent. Mirrors set_wovp_data's discipline,
## place preservation included: a push that lands while
## the Tournament Room stands rebuilds the wall under the
## player's standing place.
func set_pinemhi_weekly(d: Dictionary) -> void:
	_pinemhi2_contests = []
	var arr: Variant = d.get("contests", [])
	if arr is Array:
		var a: Array = arr
		for c: Variant in a:
			if c is Dictionary:
				_pinemhi2_contests.append(c)
	_pinemhi2_fetched_at = int(d.get("fetched_at", 0))
	_pinemhi2_live = bool(d.get("live", false))
	_pinemhi2_fetch_error = str(d.get("fetch_error", ""))
	_pinemhi2_player_name = str(d.get("player_name", ""))
	_pinemhi2_bests = (d.get("bests", {}) as Dictionary).duplicate() ## FIX132: the weekly boards' best lines ride the same push
	_pinemhi2_shots = (d.get("shots", {}) as Dictionary).duplicate() ## FIX132: and their tables' author-shot URLs
	_pinemhi2_games = (d.get("games", {}) as Dictionary).duplicate() ## FIX134: and their tables' db game ids (the launch resolution)
	if _tournament:
		# The one tournament place law (FIX157:
		# _tournament_place_law_rebuild, shared with
		# set_wovp_data): the standing place is read before
		# the recompute and re-seated after, when it still
		# stands; a cold entry whose seat waited for real
		# boards completes on the centred challenge.
		_tournament_place_law_rebuild()


## PINEMHI2: the board spec a weekly row renders - its
## contest's weekly board, or the PINemHi failure face
## when the row carries no contest. {} for any other row.
## The fill path and the smoke legs read the same spec.
func pinemhi_board_spec_for(idx: int) -> Dictionary:
	if idx < 0 or idx >= _tournament_rows.size():
		return {}
	var row: Dictionary = _tournament_rows[idx] as Dictionary
	var kind: String = str(row.get("kind", ""))
	if kind == "pinemhi_sep":
		return RoomSpecs.pinemhi_separator_spec() ## FIX132: the family separator's face
	if kind != "pinemhi":
		return {}
	var contest: Dictionary = row.get("contest", {}) as Dictionary
	if contest.is_empty():
		return RoomSpecs.pinemhi_state_spec(row.get("lines", []))
	# FIX134: the board's freshness is its OWN contest's
	# (Main stamps a per-contest "live" on the push), and
	# its launch standing rides too - an unowned board
	# wears the NOT IN YOUR LIBRARY chip.
	var spec: Dictionary = RoomSpecs.pinemhi_weekly_board_spec(contest, _pinemhi2_player_name,
		_pinemhi2_fetched_at, bool(contest.get("live", _pinemhi2_live)),
		_pinemhi2_bests.get(str(contest.get("id", "")), {}) as Dictionary, ## FIX132: his best, resolved by Main
		bool(row.get("owned", false)))
	# FIX132: the table's author shot, when the shot
	# cache already holds it, rides the spec as the
	# board's framed art header (the WoVP cards' own art
	# source). An uncached shot simply leaves the header
	# off; its arrival heals the face (refresh_shot_faces).
	# FIX134: the contest's own shot (Main's map) wins over
	# the row game's - an owned row's game is the shared
	# library entry, whose shot is the library's business.
	var game: GameEntry = row.get("game") as GameEntry
	var shot_url: String = str(_pinemhi2_shots.get(str(contest.get("id", "")), ""))
	if shot_url == "" and game != null:
		shot_url = game.shot_url
	if shot_url != "" and ArtProvider.shot_is_cached(shot_url):
		var tex: Texture2D = _pinemhi2_art_cache.get(shot_url, null) as Texture2D
		if tex == null:
			tex = TextureFactory.load_art_texture(ArtProvider.shot_cache_path_for(shot_url))
			if tex != null:
				_pinemhi2_art_cache[shot_url] = tex
		if tex != null:
			spec["art_texture"] = tex
			# FIX134 (Part C): the fit law. A weekly board
			# wearing its art header plus a full standings
			# page outgrows the face: measured on the live
			# Sorcerer board, 8 score rows ended at 1095 of
			# 1080 (the last row cut at the panel's edge)
			# and a 10-row board at 1225, while the 6-row
			# Elvis board ended at 1008 and stood clean -
			# the field's garbled card and its clean
			# neighbour are the same board at different
			# lengths. When the contest runs long, the
			# header gives back pixels and the section gaps
			# tighten (the ONETEN back's row_separation
			# door), so every weekly kind ends on the face
			# with its art still standing. Six rows or
			# fewer: the layout is exactly FIX132's.
			var score_rows: int = 0
			for rv2: Variant in (spec.get("rows", []) as Array):
				if str((rv2 as Dictionary).get("kind", "")) == "score":
					score_rows += 1
			if score_rows >= 9:
				spec["art_height_px"] = 140
				spec["row_separation"] = 2
			elif score_rows >= 7:
				spec["art_height_px"] = 210
				spec["row_separation"] = 2
	return spec


## PINEMHI2 smoke support: the standing weekly push, as
## Main delivered it (the room's own truth for the legs).
func pinemhi_weekly_state() -> Dictionary:
	return {
		"contests": _pinemhi2_contests.size(),
		"fetched_at": _pinemhi2_fetched_at,
		"live": _pinemhi2_live,
		"fetch_error": _pinemhi2_fetch_error,
		"player_name": _pinemhi2_player_name,
	}


func tournament_active() -> bool:
	return _tournament


## READOUT reads for the smoke: the numbers line as it
## stands above the bar ("" when it does not stand), the
## plate's standing line and second line, and the
## geometry the legs judge (the numbers label's seat and
## type size, the plate's standing size).
func readout_numbers_text() -> String:
	return _numbers_label.text if _numbers_label != null else ""


func readout_numbers_stand() -> bool:
	return _numbers_label != null and _numbers_label.visible


func readout_numbers_seat() -> Vector3:
	return _numbers_label.position if _numbers_label != null else Vector3.ZERO


func readout_numbers_font() -> int:
	return _numbers_label.font_size if _numbers_label != null else 0


## AUTOFIND: Main applies the standing update state as the
## room is entered - and only then. The segment never
## appears mid-session: a feed answer landing while the
## room stands waits for the next entry (the desk's banner
## is the at-desk surface, and it follows the same
## session dismissal).
func set_update_available(available: bool) -> void:
	_update_available = available
	_seat_update_segment()


## AUTOFIND: seat + show the update segment. The numbers
## line is centered, so its text's right edge sits at half
## its measured width (fallback-font measure x pixel_size
## - the Label3D probe pinned the drawn width to exactly
## that); the segment label is left-aligned, so its text
## starts at its own position. The seat is the numbers
## right edge plus the " - " the line itself would draw.
## Called from _refresh_banner (the numbers text's owner)
## and from set_update_available.
func _seat_update_segment() -> void:
	if _update_label == null or _numbers_label == null:
		return
	var show: bool = _update_available and _numbers_text != ""
	_update_label.visible = show
	if not show:
		return
	var font: Font = ThemeDB.fallback_font
	var text_w: float = font.get_string_size(_numbers_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _numbers_label.font_size).x * _numbers_label.pixel_size
	var gap_w: float = font.get_string_size(" - ", HORIZONTAL_ALIGNMENT_LEFT, -1, _numbers_label.font_size).x * _numbers_label.pixel_size
	_update_label.position = Vector3(
		_numbers_label.position.x + text_w * 0.5 + gap_w,
		_numbers_label.position.y,
		_numbers_label.position.z)


## Smoke census of the update segment: the applied state,
## the label's standing, and its seat against the numbers
## text's measured right edge (adjacency, in metres).
func readout_update_segment() -> Dictionary:
	var right_edge: float = 0.0
	if _numbers_label != null:
		var font: Font = ThemeDB.fallback_font
		right_edge = _numbers_label.position.x + font.get_string_size(_numbers_text, HORIZONTAL_ALIGNMENT_LEFT, -1, _numbers_label.font_size).x * _numbers_label.pixel_size * 0.5
	return {
		"available": _update_available,
		"visible": _update_label.visible if _update_label != null else false,
		"text": _update_label.text if _update_label != null else "",
		"seat_x": _update_label.position.x if _update_label != null else 0.0,
		"numbers_right_edge": right_edge,
		"modulate": _update_label.modulate if _update_label != null else Color(),
	}


func status_plate_text() -> String:
	return _status_label.text if _status_label != null else ""


func status_sub_text() -> String:
	if _controls_label == null or not _controls_label.visible:
		return ""
	return _controls_label.text


func status_plate_size() -> Vector2:
	if _status_plate != null and _status_plate.mesh is QuadMesh:
		return (_status_plate.mesh as QuadMesh).size
	return Vector2.ZERO


## The standing view's rows (the smoke's read of the wall's
## own truth): aligned with _visible_games while the
## Tournament Room stands, empty otherwise.
func tournament_rows() -> Array:
	return _tournament_rows.duplicate()


## RETURN round: where a launch of this game comes from, in
## the store's record shape ({surface, challenge_id}).
## ORIGINVIEW adds the library half's facts: the standing
## filter ("filter") and the launched game itself
## ("game_id"), so a return can re-enter the view the launch
## left and seat the game in it. The classification keys on
## (this view, the launched game), not
## on the input path, so the A-press, the pointer's Launch,
## and the detail view's Play all classify alike: in the
## Tournament Room, the launched game's own challenge row
## names the origin (by challenge ID, never by index); a
## tournie launch that somehow matches no row still records
## the tournament surface with an empty ID, which restores
## to the room's default landing. Everywhere else the origin
## is the library.
## FIX157: the tournament half names the launching ROW, not
## just its game. Every seat-bearing row can name the
## origin - a WoVP challenge by its challenge (seat
## "ch:<id>") and a PINemHi weekly contest by its contest
## (seat "wk:<id>") - and the record carries the row's pool
## seat beside the challenge ID. Before this, the scan below
## matched challenge rows only: a weekly launch fell through
## to an empty challenge ID, and the return - holding a
## record that named no row - took the gone-challenge
## fallback (the TOURNAMENT rail stop) while the launched
## board stood right there (Chris's field report, 2026-11-23:
## a PINemHi tournie table played from its detail screen
## returned focus to the filter bar). When two seat-bearing
## rows stand for one game, the row the launch was actually
## pressed/opened on (its seat recorded at the door, see
## _launch_seat) names the origin; the first match is the
## fallback for doors that record no seat.
func launch_origin_for(game: GameEntry) -> Dictionary:
	## ORIGINVIEW NC (PVLDS_ORIGINVIEW_NC=nofilter): the
	## record drops the filter - the pre-ORIGINVIEW shape -
	## so the originview smoke's legs fail by name.
	var filter: String = "" if debug_originview_nc == "nofilter" else _filter
	var game_id: String = game.game_id if game != null else ""
	if game == null or not _tournament:
		return {"surface": "library", "challenge_id": "",
			"filter": filter, "game_id": game_id}
	## FIX157 NC (PVLDS_FIX157_NC=noseat): the record drops
	## the seat and the weekly rows - the pre-FIX157 shape -
	## so the return smoke's weekly legs fail by name.
	var noseat: bool = debug_fix157_nc == "noseat"
	var fallback: Dictionary = {}
	for i: int in range(_tournament_rows.size()):
		var r: Dictionary = _tournament_rows[i] as Dictionary
		var kind: String = str(r.get("kind", ""))
		if kind != "challenge" and (noseat or kind != "pinemhi"):
			continue
		var row_game: GameEntry = r.get("game") as GameEntry
		if row_game == null or row_game.game_id != game.game_id:
			continue
		var seat: String = "" if noseat else pool_seat_for_idx(i)
		if seat == "" and kind == "pinemhi":
			continue ## a weekly row with no contest names no seat - it cannot name an origin
		var ch: WovpChallenge = r.get("challenge") as WovpChallenge
		var record: Dictionary = {"surface": "tournament",
			"challenge_id": ch.challenge_id if ch != null else "",
			"seat": seat,
			"filter": filter, "game_id": game_id}
		if seat != "" and seat == _launch_seat:
			return record
		if fallback.is_empty():
			fallback = record
	if not fallback.is_empty():
		return fallback
	return {"surface": "tournament", "challenge_id": "", "seat": "",
		"filter": filter, "game_id": game_id}


## The row index of one challenge in the standing tournament
## view, by challenge ID - or -1 when it does not stand
## (ended, refreshed away, never there).
func _tournament_row_index_for_challenge(challenge_id: String) -> int:
	if challenge_id == "":
		return -1
	for i: int in range(_tournament_rows.size()):
		var r: Dictionary = _tournament_rows[i] as Dictionary
		if str(r.get("kind", "")) != "challenge":
			continue
		var ch: WovpChallenge = r.get("challenge") as WovpChallenge
		if ch != null and ch.challenge_id == challenge_id:
			return i
	return -1


## FIX157: the row index of one seat in the standing
## tournament view (see pool_seat_for_idx) - or -1 when no
## row stands at it (the contest rolled over, the challenge
## ended, the rows refreshed away).
func _tournament_row_index_for_seat(seat: String) -> int:
	if seat == "":
		return -1
	for i: int in range(_tournament_rows.size()):
		if pool_seat_for_idx(i) == seat:
			return i
	return -1


## The challenge ID of the focused card in the Tournament
## Room, or "" when focus stands anywhere else (a rail stop,
## a state row, the library). The return smoke's read of
## where a return landing actually put the player.
func tournament_focused_challenge_id() -> String:
	if not _tournament or _focused == null:
		return ""
	var idx: int = _panels.find(_focused)
	if idx < 0 or idx >= _tournament_rows.size():
		return ""
	var r: Dictionary = _tournament_rows[idx] as Dictionary
	if str(r.get("kind", "")) != "challenge":
		return ""
	var ch: WovpChallenge = r.get("challenge") as WovpChallenge
	return ch.challenge_id if ch != null else ""


## FIX157: the pool seat of the focused panel in the
## Tournament Room ("ch:<id>" / "wk:<id>"), or "" when focus
## stands anywhere else (a rail stop, a seatless row, the
## library). The seat twin of tournament_focused_challenge_id
## - the return smoke's read of where a weekly return
## landing actually put the player.
func tournament_focused_seat() -> String:
	if not _tournament or _focused == null:
		return ""
	var idx: int = _panels.find(_focused)
	if idx < 0:
		return ""
	return pool_seat_for_idx(idx)


## The Tournament Room's warning line (READOUT): the
## plate's warning states, in the exact words they have
## always stood in - a warning outranks every other plate
## tenant, the controls line included. "" means the
## routine state stands (boards live, fresh, reachable)
## and the plate is free for the controls line. The
## count and the updated stamp are no longer this line's
## business: they are numbers, and numbers live above the
## bar now (see _numbers_line).
func _tournament_warning_line() -> String:
	if _db_warning_active:
		return DB_WARNING_TEXT ## FIX114: the database warning outranks the WoVP states too - the boards join against this same library
	if not _wovp_has_key:
		return "Tournament Room - no WoVP key yet (add it in SETUP)"
	if _wovp_challenges.is_empty():
		if _wovp_fetch_error != "" and _wovp_fetched_at == 0:
			return "Tournament Room - could not reach WoVP"
		if _wovp_fetched_at == 0:
			return "Tournament Room - fetching..."
		return "Tournament Room - no live challenges right now"
	if _wovp_fetch_error != "":
		# FIX185: the reason rides the line, verbatim -
		# before this round the failure's words stood
		# nowhere the player could read them.
		return "Tournament Room - refresh failed, showing the last good boards: " + _wovp_fetch_error
	if _wovp_skipped_count > 0:
		return "Tournament Room - %d challenge(s) could not be read and were skipped" % _wovp_skipped_count
	if not _wovp_live:
		return "Tournament Room - saved boards, not yet refreshed"
	return ""


## The pre-READOUT tournie banner, whole - kept only as
## the PVLDS_READOUT_NC=filtertext seam's restored line.
func _tournament_banner_line() -> String:
	if not _wovp_has_key:
		return "Tournament Room - no WoVP key yet (add it in SETUP)"
	if _wovp_challenges.is_empty():
		if _wovp_fetch_error != "" and _wovp_fetched_at == 0:
			return "Tournament Room - could not reach WoVP"
		if _wovp_fetched_at == 0:
			return "Tournament Room - fetching..."
		return "Tournament Room - no live challenges right now"
	var line: String = "Tournament Room - %d live challenges" % _wovp_challenges.size()
	if _wovp_fetched_at > 0:
		line += " - updated " + WovpTime.format_stamp(_wovp_fetched_at)
	if _wovp_fetch_error != "":
		line += " - refresh failed, showing the last good boards: " + _wovp_fetch_error
	elif _wovp_skipped_count > 0:
		line += " - %d challenge(s) could not be read and were skipped" % _wovp_skipped_count
	elif not _wovp_live:
		line += " - saved boards, not yet refreshed"
	return line


## The standing view's rows from the standing data. A
## challenge he owns joins his library by its VPS game id
## against the scanner's match data (the join is game-level
## - the build the wall launches is his default), and the
## build half of the truth rides along in the row: whether
## any of his builds IS the challenge's build, by the VPS
## table-file id the challenge carries. The board's chip
## reads the pair (owned, build_owned) - see
## RoomSpecs.tournament_board_spec.
func _build_tournament_rows() -> Array:
	var rows: Array = []
	if not _wovp_has_key:
		rows.append(_tournament_state_row([
			"No WoVP key yet.",
			"Add your key in SETUP - PASTE KEY there (copy it first), or paste it in LaunchPin's desktop window.",
			"The key lives only on this PC.",
		]))
	elif _wovp_challenges.is_empty():
		if _wovp_fetch_error != "" and _wovp_fetched_at == 0:
			rows.append(_tournament_state_row([
				"Could not reach WoVP.",
				_wovp_fetch_error,
				"Press REFRESH on the rail to try again.",
			]))
		elif _wovp_fetched_at == 0:
			rows.append(_tournament_state_row([
				"Fetching your live challenges from WoVP...",
			]))
		else:
			rows.append(_tournament_state_row([
				"No live challenges right now.",
				"Last checked " + WovpTime.format_stamp(_wovp_fetched_at) + ".",
			]))
	else:
		for ch: WovpChallenge in _wovp_challenges:
			var game: GameEntry = _match_challenge(ch)
			var owned: bool = game != null
			if not owned:
				game = _tournament_unowned_game(ch)
			rows.append({"kind": "challenge", "challenge": ch, "game": game, "owned": owned,
				"build_owned": owned and _challenge_build_owned(game, ch), "lines": []})
	# PINEMHI2 (Part A): the weekly boards append in EVERY
	# case above - behind the WoVP rows (or their state
	# row), never displacing them.
	rows.append_array(_build_pinemhi_rows())
	return rows


## PINEMHI2 (Part A): the weekly rows from the standing
## push. One row per contest, in the client's order, its
## panel a board-mode panel (like the state row's).
## PINEMHI2 stood these as facts on boards, never launch
## paths (a synthetic stand-in game, the launch law
## leaving A inert); FIX134 (Part B, Chris's order)
## reverses that for contests whose table is in his
## library - those seat on the library entry itself and
## launch like WoVP cards, and the rest keep the stand-in
## and say NOT IN YOUR LIBRARY on their board. No contests and a failed
## first fetch stand ONE failure row in plain words; no
## contests and no failure (never fetched - the boot
## fetch makes it transient) stand nothing.
func _build_pinemhi_rows() -> Array:
	var out: Array = []
	if not _pinemhi2_contests.is_empty():
		# FIX132: the family separator stands at the head
		# of the weekly run - one deep-teal panel naming
		# the family, so the WoVP boards and the PINemHi
		# boards never blend on the wall (Chris's order).
		var sep_game: GameEntry = GameEntry.new()
		sep_game.game_id = "pinemhi:sep"
		sep_game.title = "PINemHi Weekly"
		out.append({"kind": "pinemhi_sep", "contest": {}, "game": sep_game, "owned": false,
			"build_owned": false, "lines": []})
		for cv: Variant in _pinemhi2_contests:
			var c: Dictionary = cv as Dictionary
			var cid: String = str(c.get("id", ""))
			# FIX134 (Part B): a contest Main resolved to a
			# db game that the scanner maps into his library
			# seats its board on THAT entry, owned - the WoVP
			# challenge treatment: the panel click opens the
			# entry's detail view, its Play launches, A
			# launches. A contest unresolved (or resolved to
			# a game his library does not hold) keeps the
			# synthetic stand-in, unowned, and its board
			# carries the NOT IN YOUR LIBRARY chip.
			var game: GameEntry = null
			var owned: bool = false
			var db_id: String = str(_pinemhi2_games.get(cid, ""))
			if db_id != "" and _scanner != null:
				game = _scanner.game_by_id(db_id)
				owned = game != null
			if game == null:
				game = GameEntry.new()
				game.game_id = "pinemhi:" + cid
				game.title = str(c.get("table", ""))
				# FIX132: the table's author shot rides the
				# row as data (FIX124's discipline), so no
				# later rebuild can strip it.
				game.shot_url = str(_pinemhi2_shots.get(cid, ""))
			out.append({"kind": "pinemhi", "contest": c, "game": game, "owned": owned,
				"build_owned": false, "lines": []})
	elif _pinemhi2_fetch_error != "" and _pinemhi2_fetched_at == 0:
		var fgame: GameEntry = GameEntry.new()
		fgame.game_id = "pinemhi:state"
		fgame.title = "PINemHi Weekly"
		out.append({"kind": "pinemhi", "contest": {}, "game": fgame, "owned": false,
			"build_owned": false, "lines": [
				"PINemHi weekly boards could not be fetched.",
				_pinemhi2_fetch_error,
				"Press REFRESH on the rail to try again.",
			]})
	return out


func _tournament_state_row(lines: Array) -> Dictionary:
	var game: GameEntry = GameEntry.new()
	game.game_id = "wovp:state"
	game.title = "Tournament Room"
	return {"kind": "state", "challenge": null, "game": game, "owned": false, "lines": lines}


func _tournament_unowned_game(ch: WovpChallenge) -> GameEntry:
	var game: GameEntry = GameEntry.new()
	game.game_id = "wovp:none:" + ch.challenge_id
	game.title = ch.table_name if ch.table_name != "" else ch.name
	game.manufacturer = ch.table_manufacturer
	game.year = ch.table_year
	# FIX124: the entry is born wearing the shot URL the
	# WoVP push resolved for this challenge (see
	# _wovp_shot_urls). Rows are re-created on EVERY
	# tournament rebuild; a URL stapled on afterwards (the
	# pre-FIX124 way) died with the entry at the next
	# rebuild - the PINemHi weekly push rebuilds without
	# re-resolving - and the card fell back to its title
	# face for good. As row data the URL survives every
	# rebuild, in any push order.
	if debug_fix124_nc != "nostaple":
		game.shot_url = str(_wovp_shot_urls.get(ch.challenge_id, ""))
	return game


func _match_challenge(ch: WovpChallenge) -> GameEntry:
	if _scanner == null:
		return null
	if ch.table_external_id != "":
		var by_id: GameEntry = _scanner.game_by_id(ch.table_external_id)
		if by_id != null:
			return by_id
	# FIX124: the id join missed. His file can be in the
	# library, fully playable, and still carry a local:
	# id the join can never hit (the scanner's tier chain
	# refused it a db identity) - the field case (Batman
	# Stern 2008, Spider-Man Vault Edition, 2026-11-15:
	# owned tables flagged NOT IN YOUR LIBRARY). Second
	# chance: the identity the challenge itself carries.
	var by_identity: GameEntry = _match_challenge_by_identity(ch)
	if by_identity != null:
		return by_identity
	# FIX125: both joins missed. Until now every miss path
	# was silent - the field log could not distinguish
	# "the fallback never ran" from "ran, no candidate"
	# from "ran, ambiguous" (INVESTIGATION2). One line per
	# challenge, carrying the wanted identity, so the next
	# field case is readable from the log alone.
	if not _tournament_miss_logged.has(ch.challenge_id):
		_tournament_miss_logged[ch.challenge_id] = true
		print("TOURNAMENT MISS: challenge %s (%s, %s %d, ext %s) matched no library game" % [
			ch.challenge_id, ch.table_name, ch.table_manufacturer, ch.table_year,
			ch.table_external_id if ch.table_external_id != "" else "-"])
	return null


## FIX124: the fallback join - the challenge's own
## name + manufacturer + year against the library's
## games, all three agreeing under the db's name
## normalization. Conservative by design: it claims
## owned ONLY on a unique match. Two candidates, a
## year mismatch, or a maker mismatch all stay unowned,
## exactly as the bare id join left them - the fallback
## must never claim a table he does not have.
func _match_challenge_by_identity(ch: WovpChallenge) -> GameEntry:
	if debug_fix124_nc == "nofallback":
		return null
	if ch.table_name == "" or ch.table_year == 0 or ch.table_manufacturer == "":
		return null
	var want_name: String = VpsDatabase.normalize_name(ch.table_name)
	var want_maker: String = VpsDatabase.normalize_name(ch.table_manufacturer)
	if want_name == "" or want_maker == "":
		return null
	var found: GameEntry = null
	for g: GameEntry in _scanner.games:
		if g.year != ch.table_year:
			continue
		if VpsDatabase.normalize_name(g.title) != want_name:
			continue
		if VpsDatabase.normalize_name(g.manufacturer) != want_maker:
			continue
		if found != null:
			# A second game carries the same identity:
			# ambiguous - stays unowned rather than
			# claiming the wrong table his.
			return null
		found = g
	if found != null:
		print("TOURNAMENT MATCH: challenge %s (%s, %s %d) missed the id join; joined by name+maker+year to '%s' (%s)" % [
			ch.challenge_id, ch.table_name, ch.table_manufacturer, ch.table_year, found.title, found.game_id])
	return found


## Whether any of his builds of this game IS the challenge's
## build, by the VPS table-file id the challenge carries
## (WovpChallenge.version_external_id). A build his scan
## resolved to the game only - its table_file_id still "" -
## is not the challenge's build, and neither is a db build
## of the game he happens not to hold. A challenge carrying
## no version id specifies no build, so there is nothing to
## miss: every build of the game serves, and this reads true.
func _challenge_build_owned(game: GameEntry, ch: WovpChallenge) -> bool:
	if game == null or ch == null:
		return false
	if ch.version_external_id == "":
		return true
	for b: TableBuild in game.builds:
		if b.table_file_id == ch.version_external_id:
			return true
	return false


## GRADFIX8 (item 4): the tournie border's data, derived
## from the SAME cached WoVP challenges the Tournament
## Room renders (_wovp_challenges, pushed by Main via
## set_wovp_data - no network at room time, and a cache
## refresh re-derives this whole map, so a challenge that
## ends loses its border on the next push/rebuild).
## game_id -> {type_code, color, challenge_id, end_unix}
## for every library game holding at least one live
## challenge. A game with several wears its SOONEST-
## CLOSING challenge's colour (smallest end_unix; an
## end-less challenge sorts last; an exact end tie breaks
## on the smaller challenge_id, so the pick is stable
## across refreshes of the same data).
func tourney_border_map() -> Dictionary:
	var out: Dictionary = {}
	if debug_gf8_nc == "noborder":
		return out
	for cv: Variant in _wovp_challenges:
		var ch: WovpChallenge = cv as WovpChallenge
		if ch == null:
			continue
		var g: GameEntry = _match_challenge(ch)
		if g == null:
			continue
		var end_key: int = ch.end_unix if ch.end_unix > 0 else 2000000000
		var cur: Dictionary = out.get(g.game_id, {}) as Dictionary
		var take: bool = cur.is_empty() or end_key < int(cur.get("end_key", 0)) \
			or (end_key == int(cur.get("end_key", 0)) and ch.challenge_id < str(cur.get("challenge_id", "")))
		if take:
			out[g.game_id] = {
				"type_code": ch.type_code,
				"color": RoomSpecs.challenge_type_color(ch.type_code),
				"challenge_id": ch.challenge_id,
				"end_unix": ch.end_unix,
				"end_key": end_key,
			}
	return out


## The border's shared material for one challenge type:
## minted once per type (four types exist), shared by
## every bordered card of that type. The animation runs
## off the shader's TIME - no per-frame CPU anywhere.
func _tourney_border_mat(type_code: String, color: Color) -> ShaderMaterial:
	var existing: ShaderMaterial = _border_mats.get(type_code) as ShaderMaterial
	if existing != null:
		return existing
	if _border_shader == null:
		_border_shader = Shader.new()
		_border_shader.code = TOURNEY_BORDER_SHADER
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = _border_shader
	m.render_priority = -5 ## the ring draws before the face (-3) and its furniture; its interior is discarded, so nothing is covered
	m.set_shader_parameter("border_color", color)
	m.set_shader_parameter("global_alpha", clampf(_wall_alpha_applied, 0.0, 1.0))
	_border_mats[type_code] = m
	return m


## Seat (or clear) every pooled card's tournie border
## from the standing WoVP data. Runs over the whole pool
## - not just the standing window - so a card pooled by
## an earlier view can never carry a stale border into
## this one, and a refresh that ends a challenge clears
## its card wherever it stands. The border shows only
## in the LIBRARY (Table Select): in the Tournament
## Room every card is a challenge card and the boards
## beside them are the headline there.
func _apply_tourney_borders() -> void:
	var map: Dictionary = tourney_border_map()
	var in_library: bool = not _tournament
	for key: Variant in _panel_pool.keys():
		var nodes: Dictionary = _panel_pool[key] as Dictionary
		if str(nodes.get("mode", "")) != "card":
			continue
		var border: MeshInstance3D = nodes.get("border") as MeshInstance3D
		if border == null:
			continue
		# FIX140: the game id rides the entry itself - the
		# pool key carries the mode now, so the key alone no
		# longer names the game.
		var info: Dictionary = map.get(str(nodes.get("game_id", "")), {}) as Dictionary
		var on: bool = in_library and not info.is_empty()
		border.visible = on
		nodes["border_on"] = on
		if on:
			var type_code: String = str(info.get("type_code", ""))
			var color: Color = info.get("color", Color.WHITE)
			border.material_override = _tourney_border_mat(type_code, color)
			nodes["border_type"] = type_code
			nodes["border_color"] = color
		else:
			nodes["border_type"] = ""
			nodes["border_color"] = Color(0.0, 0.0, 0.0, 0.0)


## One game's standing border state (the grad census's
## read): whether its ring stands, and the colour/type
## it was applied with.
func tourney_border_state(game_id: String) -> Dictionary:
	var nodes: Dictionary = pool_nodes(game_id, "card")
	if nodes.is_empty():
		return {"on": false, "type_code": "", "color": Color(0.0, 0.0, 0.0, 0.0), "has_node": false}
	var border: MeshInstance3D = nodes.get("border") as MeshInstance3D
	return {
		"on": bool(nodes.get("border_on", false)) and border != null and border.visible,
		"type_code": str(nodes.get("border_type", "")),
		"color": nodes.get("border_color", Color(0.0, 0.0, 0.0, 0.0)),
		"has_node": border != null,
	}


## FOCUSFIX: the transition seat - focus takes the wall's
## centred card, the element the pop already names. The pop
## follows the CENTRE (DOME5's law), never the focus, so a
## landing that seats focus on the bar while the centre
## stands at the wall's first card draws one element as
## focused (the popped card) while input acts on another
## (the bar) - Chris's two reports, 2026-11-06: entering the
## Tournament Room left the TOURNAMENT stop lifted with the
## tables standing above it, and B's return to Table Select
## left focus on the bar under a popped top-left table. The
## seat is RETURN's restore seat reused (centre snap, then
## the centred panel focused), so every arrival at a wall -
## entry, return, restore - lands the same way. False when
## no card stands to take it (the caller keeps its fallback).
func _land_on_wall_card() -> bool:
	if _centre_index < 0 or _centre_index >= _panels.size():
		return false
	_set_centre(_centre_index, true)
	_set_focused(_panels[_centre_index])
	return true


## Enter the Tournament Room: the wall becomes the boards
## (whatever data already stands - the cache at boot), and
## a fetch is requested so what stands becomes live. Focus
## lands on the wall's first challenge card (FOCUSFIX: the
## TOURNAMENT stop keeps its presence accent - the strip
## colours law - but the focus lift leaves it; a press that
## changes the VIEW lands on what the player came to see).
## A state-only wall (no key, fetching, no live challenges)
## has no card to seat: the rail landing stands there.
func _enter_tournament() -> void:
	_failed_game_id = ""
	_status_note = ""
	_tournament = true
	_letter_net = ""
	_page = 0
	_centre_index = 0
	_recompute_visible()
	_rebuild_wall()
	_persist_view()
	var seated: bool = false
	if debug_focus_nc != "tournland" and _centre_index >= 0 and _centre_index < _tournament_rows.size():
		var row: Dictionary = _tournament_rows[_centre_index] as Dictionary
		if str(row.get("kind", "")) == "challenge":
			seated = _land_on_wall_card()
	if not seated:
		_land_on_rail_stop("tournament")
	tournament_refresh_requested.emit()


## Leave the Tournament Room for a library view. Called by
## every rail branch that rebuilds the wall as the library
## (filters, sort) and by a letter pick - the views are
## alternatives, never layers.
func _exit_tournament() -> void:
	_tournament = false


## B in the Tournament view returns to Table Select
## (GRADFIX4 item 4 - the user's hand voted: "I feel like I
## want to press B in tournie screen to get to table
## select"). B was unassigned in the room's wall mode when
## this was written - it served only the detail view's
## escape and the SETUP panel's close - so this claimed
## no other mapping. BACKSTEP (2026-11-07) supersedes the
## wall-mode half: B is now BACK in the library wall too
## (see _back_step_to_all); this tournament branch keeps
## its own meaning and its precedence in the poll. The
## exit mirrors the rail exits exactly (fresh centre, the
## library wall rebuilt, the view persisted). Its landing
## originally took the bar's tournament stop; FOCUSFIX
## (2026-11-06) supersedes the landing: focus takes the
## library wall's centred card, the table the pop already
## names - the player's report was that he arrived back at
## Table Select with his presses acting on the bar while
## the top-left table stood drawn as the focused one.
func _b_exit_tournament() -> void:
	_exit_tournament()
	_page = 0
	_centre_index = 0
	_recompute_visible()
	_rebuild_wall()
	_persist_view()
	if debug_focus_nc == "tournland" or not _land_on_wall_card():
		_land_on_rail_stop("tournament")


## RETURN round: a session that launched from the Tournament
## Room returns to it. Called by Main at room entry when a
## consumed return-origin record names this surface (the
## boards Main just pushed are the data the rows build from,
## cache or live). Mirrors _enter_tournament's landing, then
## seats the launched challenge - centred, focused, its board
## beside it - when it still stands; when it has gone (ended,
## refreshed away, rescanned away), the landing is the manual
## entry's own default: the TOURNAMENT rail stop, the room at
## its first row. Either way a fetch is requested, exactly as
## a manual entry asks, so the board beside the card is live
## for what the player came back to do (Y - submit).
## FIX157: the seat the record carries (launch_origin_for)
## names the row across both families - a weekly contest's
## return seats its board exactly as a challenge's seats its
## card; before, the challenge-only lookup sent every weekly
## return down the no-longer-standing fallback above.
func restore_tournament_return(challenge_id: String, seat: String = "") -> void:
	_failed_game_id = ""
	_status_note = ""
	_tournament = true
	_letter_net = ""
	_page = 0
	_centre_index = 0
	_recompute_visible()
	_rebuild_wall()
	_persist_view()
	# FIX157: the record's seat names the launching row
	# across both families (challenge and weekly); the
	# challenge ID keeps its standing road for records
	# written before the seat rode along.
	var idx: int = _tournament_row_index_for_seat(seat)
	if idx < 0:
		idx = _tournament_row_index_for_challenge(challenge_id)
	if idx >= 0:
		_set_centre(idx, true)
		if idx < _panels.size():
			_set_focused(_panels[idx])
		if seat != "":
			print("ROOM RETURN: back to the Tournament Room - seat %s standing, focused" % seat)
		else:
			print("ROOM RETURN: back to the Tournament Room - challenge %s standing, focused" % challenge_id)
	else:
		_land_on_rail_stop("tournament")
		print("ROOM RETURN: back to the Tournament Room - challenge '%s' no longer standing, default landing" % challenge_id)
	tournament_refresh_requested.emit()


## ORIGINVIEW: a session that launched from a library FILTER
## VIEW returns to that view. Called by Main at room entry
## when a consumed return-origin record names the library and
## carries a non-ALL filter. The view is re-entered through
## the rail's own filter press (_handle_rail), so the landing
## - wall contents, strip dress, the view's presence colour,
## the persisted view - is exactly a manual press's landing;
## then the launched game is seated in it, centred and
## focused (the RETURN tournament law's library twin), so the
## element drawn focused is the element input acts on
## (FOCUSFIX) and the strip keeps the presence colour WITHOUT
## the focus lift. Fallbacks, in the open: a filter the rail
## does not carry (a stale or corrupt record) restores
## nothing - the entry's own landing stands; the launched
## game no longer standing in the view (its membership
## changed across the session) lands the view at its default
## place - its centred card focused, the _enter_tournament
## seating - and an empty view keeps the rail landing the
## press itself made. No path seats focus on a strip stop as
## a side effect of the game being gone.
func restore_library_return(filter: String, game_id: String) -> void:
	if not FILTERS.has(filter) or filter == "all":
		return
	_failed_game_id = ""
	_status_note = ""
	_handle_rail("filter:" + filter)
	var idx: int = -1
	for i: int in range(_visible_games.size()):
		if _visible_games[i].game_id == game_id:
			idx = i
			break
	if idx >= 0 and idx < _panels.size():
		_set_centre(idx, true)
		_set_focused(_panels[idx])
		print("ROOM RETURN: back to the library's %s view - '%s' standing, centred and focused" % [filter, _visible_games[idx].title])
	elif _land_on_wall_card():
		print("ROOM RETURN: back to the library's %s view - the launched game no longer stands in it, the view's default landing" % filter)
	else:
		print("ROOM RETURN: back to the library's %s view - no card stands in it, the rail landing stands" % filter)
	# The restore is this entry's boot seating, and it takes
	# the boot seating guard with it (the BOOTFIX law, see
	# setup and _follow_centre): the seating above moved the
	# focus and centre "by another path", which by the
	# guard's own release rule would drop it - and a pointer
	# that has not moved yet (a resting mouse on the flat
	# path, a resting laser in the headset) would then walk
	# the centre off the restored seat through _follow_centre
	# while the focus stays, splitting drawn focus from real.
	# Re-armed on the restore's seating, the guard holds the
	# landing until the player's first genuine act, exactly
	# as it holds the setup restore's. The hover reference
	# re-samples against the restored wall.
	_boot_guard = true
	_boot_focus_ref = _focused
	_boot_centre_ref = _centre_index
	_boot_hover_sampled = false
	_boot_hover_ref = null


func page_count() -> int:
	if _visible_games.is_empty():
		return 1
	return int(ceil(float(_visible_games.size()) / float(PAGE_SIZE)))


## SNAPPY: the sort comparators' string work, memoized. The
## shipped comparators recomputed the sort title, the
## lowercase title, and the lowercase maker/designer on EVERY
## comparison (~2 x n log n string builds per sort - the
## SNAPPY micro-bench measured the name sort at ~5.9 ms for
## 360 games on the harness box). Every one of those strings
## is a pure function of an immutable title/maker string, so
## each is computed once per room and read back. The
## comparisons themselves - and therefore the wall's standing
## order, ties included - are byte-identical to the shipped
## comparators; only the recomputation is gone. (The keyed-
## sort alternative was measured faster still and REJECTED:
## on the real VPS db it reorders 165 full ties the shipped
## comparator resolves its own way - a behaviour change in a
## frozen round.)
var _title_key_cache: Dictionary = {} ## title -> sort key
var _lower_cache: Dictionary = {} ## string -> its lowercase


func _lower_of(s: String) -> String:
	var hit: Variant = _lower_cache.get(s)
	if hit is String:
		return hit as String
	var lowered: String = s.to_lower()
	_lower_cache[s] = lowered
	return lowered


## The wall's title key: the sort title (a leading "The "
## dropped - LetterIndex), lowercased. Title sort files The
## Addams Family under A, which is what makes the alphabet
## strip's letters and the wall's own pages one truth: a
## letter's first page in title sort is where that letter's
## games actually start. Every other sort tiebreaks on the
## same key, so "the title the wall sorts by" is one notion.
func _title_key(g: GameEntry) -> String:
	var hit: Variant = _title_key_cache.get(g.title)
	if hit is String:
		return hit as String
	var key: String = LetterIndex.sort_title(g.title).to_lower()
	_title_key_cache[g.title] = key
	return key


func _title_less(a: GameEntry, b: GameEntry) -> bool:
	var ka: String = _title_key(a)
	var kb: String = _title_key(b)
	if ka != kb:
		return ka < kb
	return _lower_of(a.title) < _lower_of(b.title)


func _sort_by_name() -> void:
	_visible_games.sort_custom(_title_less)


## GRADFIX11: the NEW filter's order - newest file fact
## first (GameEntry.newest_stamp, descending); ties break
## on the same title key _sort_by_name uses, so equal-age
## games stand in the wall's one title order.
func _sort_by_newness() -> void:
	_visible_games.sort_custom(func(a: GameEntry, b: GameEntry) -> bool:
		var as_: int = a.newest_stamp()
		var bs: int = b.newest_stamp()
		if as_ != bs:
			return as_ > bs
		return _title_less(a, b))


func _sort_visible() -> void:
	match _sort:
		"name":
			_sort_by_name()
		"year":
			_visible_games.sort_custom(func(a: GameEntry, b: GameEntry) -> bool:
				var ay: int = a.year if a.year > 0 else 9999
				var by: int = b.year if b.year > 0 else 9999
				if ay != by:
					return ay < by
				return _title_less(a, b))
		"manufacturer":
			_visible_games.sort_custom(func(a: GameEntry, b: GameEntry) -> bool:
				if _lower_of(a.manufacturer) != _lower_of(b.manufacturer):
					return _lower_of(a.manufacturer) < _lower_of(b.manufacturer)
				return _title_less(a, b))
		"designer":
			_visible_games.sort_custom(func(a: GameEntry, b: GameEntry) -> bool:
				var ad: String = _lower_of(a.designers[0]) if not a.designers.is_empty() else "zzzz"
				var bd: String = _lower_of(b.designers[0]) if not b.designers.is_empty() else "zzzz"
				if ad != bd:
					return ad < bd
				return _title_less(a, b))


# ---------------------------------------------------------------- wall

# ---------------------------------------------------------------- the drum

## Grid math: a game's place on the shelf - its column and
## its band. The shelf fills TOP TO BOTTOM in a column,
## then steps right (COLUMN-MAJOR, GRADFIX3 - the user's
## design call): consecutive games run down one column's
## three bands before the next column begins, so a title's
## horizontal position is monotonic with its alphabetical
## rank - far right is always late alphabet. The shipped
## row-major fill ran the alphabet along a band and wrapped
## it back to the left edge one band down, so a title's
## column said nothing about its letter ("I may get there
## and find the table is actually a few spots from the left
## side" - his words). The row-major mapping survives only
## behind the NC seam (debug_grid_nc, from harness env
## PVLDS_GRID_NC=rowmajor), so the census's column-order
## leg can fail against it by name.
const BAND_COUNT: int = 3 ## the shelf's bands per column (== ROW_ELEVATIONS.size())

## The Tournament wall's block (GRADFIX4 item 3): with the
## bookend fins nuked (GRADFIX3), the challenge grid leaned
## on them and collapsed into a single skinny column with
## dead space around it. The challenges now compose a proper
## shelf section of their own on the drum grid: a TWO-BAND
## block (the middle and bottom bands - the pair straddling
## the eye line) starting TOURN_BLOCK_COL0 columns in, so the
## block stands composed mid-window with intentional ends
## instead of hugging the shelf's start. The seat map stays
## a bijection (the pad-walk and focus legs depend on it);
## the NC seam (rowmajor) restores the library map over the
## block too, and the layout legs fail by name.
const TOURN_BLOCK_COL0: int = 4
const TOURN_BAND0: int = 1
const TOURN_BAND_COUNT: int = 2


## GRADFIX7 item 2: the Tournament pair layout. Challenge i
## (league order) belongs to pair-group g = i/2 and band
## b = 1 + (i%2) (elevations +5/-15 deg). Group g owns grid
## columns 4+2g (left slot) and 5+2g (right slot) of band b.
## The board stands in the group's OUTER slot and the card in
## the INNER slot: with G = ceil(n/2) groups and the
## (fractional) centre gc = (G-1)/2, groups left of centre
## put their board LEFT (g < gc), groups right of centre put
## it RIGHT (g > gc), and the centre group itself (g == gc)
## puts it RIGHT - the deterministic centre default. Side
## rule in Chris's words: the left-column table's board is on
## the LEFT of its card, the right-column table's on the
## RIGHT - outward, always. The single state row seats
## unpaired at (4, band 1), as it always has.
func _tourn_innerside_nc() -> bool:
	return OS.get_environment("PVLDS_GRADFIX7_NC") == "innerside"


func _tourn_state_idx(idx: int) -> bool:
	return _tournament and idx >= 0 and idx < _tournament_rows.size() \
		and str((_tournament_rows[idx] as Dictionary).get("kind", "")) == "state"


## PINEMHI2: the rows whose panel IS a board - the lone
## state row and the weekly rows. Every card-face path
## (fill, swap, compose-ahead, heal, audit, eviction,
## landing census) skips them: their faces are rendered
## by _fill_tournament_state_faces onto the board panel,
## never through the card-face pipeline.
func _tourn_board_panel_idx(idx: int) -> bool:
	return _tournament and idx >= 0 and idx < _tournament_rows.size() \
		and str((_tournament_rows[idx] as Dictionary).get("kind", "")) in ["state", "pinemhi", "pinemhi_sep"]


## PINEMHI2: how many of the standing tournament rows
## are WoVP challenges - the pair block's own census.
## The weekly rows append behind them and never join the
## pairing, so the block's geometry (its group count, and
## with it every board's side) is computed from the
## challenges alone: WoVP seats are identical whether or
## not weekly data stands behind them.
func _tourn_challenge_count() -> int:
	var n: int = 0
	for rv: Variant in _tournament_rows:
		if str((rv as Dictionary).get("kind", "")) == "challenge":
			n += 1
	return n


## PINEMHI2: a weekly row's seat - the weekly panels are
## board panels (no pair, no companion), standing in a
## run of their own on the middle band in the columns
## right after the WoVP pair block (after the lone state
## row's column when no challenges stand).
## The weekly run's first column: the pair block's width
## past TOURN_BLOCK_COL0. The separator stands here, at the
## family's head (FIX135); the contest boards seat one
## column further right (see _pinemhi_coord).
func _pinemhi_run_start() -> int:
	var groups: int = maxi(1, int(ceil(float(maxi(1, _tourn_challenge_count())) / 2.0)))
	return TOURN_BLOCK_COL0 + 2 * groups


func _pinemhi_coord(idx: int) -> Vector2i:
	var ordinal: int = 0
	var sep_stands: bool = false
	for i: int in range(_tournament_rows.size()):
		var k: String = str((_tournament_rows[i] as Dictionary).get("kind", ""))
		if k == "pinemhi_sep":
			sep_stands = true
		if i < idx and k == "pinemhi":
			ordinal += 1
	# FIX135: the separator's own column stands between the
	# pair block and the first contest board - the boards
	# shift one column right to make room for it.
	return Vector2i(_pinemhi_run_start() + (1 if sep_stands else 0) + ordinal, TOURN_BAND0)


func _tourn_pair_coords(idx: int) -> Dictionary:
	var g: int = idx / 2
	var band: int = TOURN_BAND0 + idx % TOURN_BAND_COUNT
	var groups: int = maxi(1, int(ceil(float(maxi(1, _tourn_challenge_count())) / 2.0)))
	var gc: float = float(groups - 1) / 2.0
	var board_left: bool = float(g) < gc
	var left_col: int = TOURN_BLOCK_COL0 + 2 * g
	var right_col: int = left_col + 1
	var card_coord: Vector2i = Vector2i(right_col, band) if board_left else Vector2i(left_col, band)
	var board_coord: Vector2i = Vector2i(left_col, band) if board_left else Vector2i(right_col, band)
	if _tourn_innerside_nc():
		var swap: Vector2i = card_coord
		card_coord = board_coord
		board_coord = swap
	return {"card": card_coord, "board": board_coord, "side": "left" if board_coord.x < card_coord.x else "right"}


func _board_coord(idx: int) -> Vector2i:
	if not _tournament or idx < 0 or idx >= _tournament_rows.size():
		return Vector2i(-1, -1)
	if str((_tournament_rows[idx] as Dictionary).get("kind", "")) != "challenge":
		return Vector2i(-1, -1) ## only a challenge row carries a companion board; state and weekly rows ARE boards
	return (_tourn_pair_coords(idx)["board"] as Vector2i)


func _grid_coord(index: int) -> Vector2i:
	if debug_grid_nc == "rowmajor":
		return Vector2i(index % _columns, index / _columns)
	if _tournament:
		if _tourn_state_idx(index):
			return Vector2i(TOURN_BLOCK_COL0, TOURN_BAND0)
		if index >= 0 and index < _tournament_rows.size():
			var kind: String = str((_tournament_rows[index] as Dictionary).get("kind", ""))
			# FIX135: the separator seats at the head of the
			# weekly run, on its own column. Before this case
			# existed it fell through to the pair layout below,
			# which seated it on the first weekly board's own
			# column - the two panels stood coplanar, the
			# separator's ink composited across the board's
			# standings, and every seat-keyed walk resolved
			# the shared seat to the inert separator, so the
			# first weekly card never took focus or launched
			# (Chris's field report on 1.1.22).
			if kind == "pinemhi_sep":
				return Vector2i(_pinemhi_run_start(), TOURN_BAND0)
			if kind == "pinemhi":
				return _pinemhi_coord(index)
		return (_tourn_pair_coords(index)["card"] as Vector2i)
	return Vector2i(index / BAND_COUNT, index % BAND_COUNT)


## The unclamped shelf index at a grid place, under the
## standing mapping - the raw material _index_at clamps.
func _raw_index(col: int, row: int) -> int:
	if debug_grid_nc == "rowmajor":
		return row * _columns + col
	if _tournament:
		# Defined over CARD coords only (GRADFIX7 item 2):
		# a board's column has no card in it and maps to -1.
		var want: Vector2i = Vector2i(col, row)
		for i: int in range(_visible_games.size()):
			if _grid_coord(i) == want:
				return i
		return -1
	return col * BAND_COUNT + row


func _index_at(col: int, row: int) -> int:
	return clampi(_raw_index(col, row), 0, maxi(0, _visible_games.size() - 1))


## A card's transform on the sphere (the prototype's
## _card_transform_at, verbatim): the point at (column angle,
## band elevation) on WALL_RADIUS around EYE, facing the eye.
func _card_transform_at(col: int, row: int) -> Transform3D:
	var az: float = deg_to_rad(float(col) * ANGLE_STEP_DEG)
	var el: float = deg_to_rad(ROW_ELEVATIONS[clampi(row, 0, ROW_ELEVATIONS.size() - 1)])
	var dir: Vector3 = Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	var pos: Vector3 = EYE + Vector3(0.0, WALL_LIFT, 0.0) + dir * WALL_RADIUS
	var z_axis: Vector3 = (EYE - pos).normalized()
	var x_axis: Vector3 = Vector3.UP.cross(z_axis).normalized()
	var y_axis: Vector3 = z_axis.cross(x_axis)
	return Transform3D(Basis(x_axis, y_axis, z_axis), pos)


## A library that fits on one page stays centred as a group,
## regardless of which game was restored or receives focus.
func _library_fits_one_page() -> bool:
	return not _tournament and not _visible_games.is_empty() and _visible_games.size() <= PAGE_SIZE


## Larger shelves turn to the requested column. A single page
## rests halfway between its outer columns, including even counts.
func _yaw_for_column(col: int) -> float:
	if _library_fits_one_page():
		return deg_to_rad(float(_columns - 1) * 0.5 * ANGLE_STEP_DEG)
	return deg_to_rad(float(col) * ANGLE_STEP_DEG)


## Shared card materials (the prototype's palette): the dark
## frame every card wears, the amber it takes while it is the
## highlighted card, and the nameplate's dark plate.
func _frame_mat(amber: bool) -> StandardMaterial3D:
	if amber:
		if _mat_frame_amber == null:
			_mat_frame_amber = _unshaded_mat(Color(1.0, 0.66, 0.16), 1.0)
		return _mat_frame_amber
	if _mat_frame_dark == null:
		_mat_frame_dark = _unshaded_mat(Color(0.025, 0.03, 0.06), 1.0)
	return _mat_frame_dark


func _plate_mat() -> StandardMaterial3D:
	if _mat_plate == null:
		_mat_plate = _unshaded_mat(Color(0.0, 0.0, 0.0), 0.66)
		# The nameplate's rung in the card stack (see
		# _make_card_nodes): above the face (-3), below the
		# label (0). The NC seam leaves it undeclared.
		if OS.get_environment("PVLDS_GRAD_NC") != "nofaceorder":
			_mat_plate.render_priority = -2
	return _mat_plate


func _unshaded_mat(color: Color, alpha: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(color, alpha)
	if alpha < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## FIX139: the LOADING marker plates' material - the
## nameplate plate's dark, a touch more opaque, on a higher
## rung than the nameplate stack: the marker stands IN FRONT
## of the face and of the nameplate, should a grown plate
## reach down into its band (during the wait the bottom of
## the surface says LOADING, full stop).
func _loading_plate_mat() -> StandardMaterial3D:
	if _mat_loading_plate == null:
		_mat_loading_plate = _unshaded_mat(Color(0.0, 0.0, 0.0), 0.85)
		_mat_loading_plate.render_priority = 6
	return _mat_loading_plate


## FIX139: the LOADING marker's word - the nameplate label's
## conventions (white, dark outline, centred) at a one-word
## size, seated in the marker plate's band.
func _make_loading_label(parent: Node, strip_y: float) -> Label3D:
	var l: Label3D = Label3D.new()
	l.text = "LOADING"
	l.position = Vector3(0.0, strip_y, 0.024)
	l.pixel_size = LABEL_PIXEL_SIZE
	l.font_size = LOADING_FONT_SIZE
	l.width = 258.0
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.outline_size = 7
	l.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	l.modulate = Color(0.96, 0.97, 1.0)
	l.render_priority = 8
	parent.add_child(l)
	return l


func _make_card_quad(parent: Node, size: Vector2, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var qm: QuadMesh = QuadMesh.new()
	qm.size = size
	mi.mesh = qm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


## A card's title label (the prototype's _make_label settings):
## white, centre-wrapped inside the nameplate's column, with
## the dark outline the busy art behind it demands.
## FIX162: a card's PINemHi mark word — a Label3D riding the
## flip pivot over the shader-drawn mark badge (the word itself
## is text, the nameplate's discipline: §4.2). Seated from
## ClickableQuad.MARK_RECT (its position/width are re-derived
## by _sync_mark_label whenever the register changes, including
## the MARKWORD disc seat); starts hidden — _sync_mark_label
## is its only visibility writer.
func _make_mark_label(parent: Node) -> Label3D:
	var l: Label3D = Label3D.new()
	l.text = "PINemHi"
	l.pixel_size = CARD_SIZE.x / float(CARD_FACE_PX.x)
	l.font_size = 30
	l.width = ClickableQuad.MARK_RECT.z * float(CARD_FACE_PX.x)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.modulate = Color(0.98, 0.98, 1.0)
	l.position = Vector3(
		(ClickableQuad.MARK_RECT.x + ClickableQuad.MARK_RECT.z * 0.5 - 0.5) * CARD_SIZE.x,
		(0.5 - (ClickableQuad.MARK_RECT.y + ClickableQuad.MARK_RECT.w * 0.5)) * CARD_SIZE.y, 0.006)
	l.visible = false
	parent.add_child(l)
	return l


func _make_card_label(parent: Node, text: String) -> Label3D:
	var l: Label3D = Label3D.new()
	l.text = text
	l.position = Vector3(0.0, LABEL_STRIP_Y, 0.012)
	l.pixel_size = LABEL_PIXEL_SIZE
	l.font_size = LABEL_FONT_SIZE
	l.width = LABEL_WIDTH_PX
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.outline_size = 7
	l.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	l.modulate = Color(0.96, 0.97, 1.0)
	parent.add_child(l)
	return l


## Mint one game's card nodes (once per library adoption; the
## pool re-seats them per view - see _panel_pool). The root is
## the panel ClickableQuad the whole room already speaks
## (payload = game_id); riding on its flip pivot in card mode:
## the frame quad behind, the nameplate plate + title label
## in front - and the card's BACK (a holder turned PI on the
## pivot: its own frame, its info face), which the flip shows
## instead of the front past the turn's midpoint (GRADFIX6
## item 1). GRADFIX13 (item 2) strips the Launch plinths the
## front and back used to carry: no Launch quad is minted
## (nodes["launch"] / nodes["back_launch"] are null; the
## plinth NC seam mints them again). Board mode mints the
## bare board panel at the board's own size (its face
## carries its own text; no plate, no label, no frame, no
## back - the state row has nothing to flip to).
func _make_card_nodes(game: GameEntry, mode: String) -> Dictionary:
	var size: Vector2 = RoomSpecs.board_panel_size() if mode == "board" else CARD_SIZE
	var q: ClickableQuad = ClickableQuad.new()
	# GRADFIX15 (item 1): a board-mode panel (the tournament
	# state face) starts on the CLEAR texture, like a standing
	# board - no face yet reads as no fill, never a dark slab.
	q.setup("panel", game.game_id, clear_tex() if mode == "board" else _placeholder_tex, size)
	if mode == "board" and debug_fieldpass_nc != "slab":
		# FIELDPASS (item 2): a board-mode panel's face is
		# FRAMELESS (CardFace hides a board's ground - the
		# text block stands on transparency), so the quad's
		# filled highlight frame - a solid quad behind the
		# face - shows THROUGH it whole when the panel takes
		# focus: the bright-cyan slab Chris convicted in the
		# field ("focus background is fugly"). The board
		# panel carries no filled frame; its focus reads off
		# the standing signals - the pop toward the viewer
		# and its band - the machined strip's own precedent
		# (its sections suppress the frame for the lift).
		# The NC seam (PVLDS_FIELDPASS_NC=slab) restores the
		# frame so the pinemhi2 focus-frame legs fail by name.
		q.suppress_frame = true
	# The quad's own highlight frame is sized off the face
	# (x1.055): on a dome card that ring would outgrow the
	# prototype's frame geometry the clearance proof measured,
	# so the card-mode frame below replaces it - the built-in
	# frame is shrunk to the face itself, where the card's own
	# frame quad (a hair larger, behind) covers its edge.
	if mode == "card":
		q.set_frame_size(CARD_FRAME_SIZE)
		# FIX162: a wall card's face is a SHADER face from
		# birth (the prepared art as the material's own
		# texture; badges composited in the fragment shader).
		# It starts undressed on the placeholder — the
		# never-blank progression (placeholder, backglass
		# rest, dressed) runs through the fill's bind doors.
		q.use_card_face_shader(_placeholder_tex)
	var nodes: Dictionary = {"root": q, "mode": mode, "game_id": game.game_id}
	# FIX141: the face key THIS panel's quad was last bound
	# under ("" = never). _panel_face_key stamps the game's
	# face CONTENT; this stamps the PANEL's wearing of it -
	# with a panel per row, the game stamp alone would judge
	# a second panel standing while it wears the placeholder
	# (see _face_is_standing).
	nodes["face_key"] = ""
	var pivot: Node3D = q.flip_pivot()
	# FIX139: the LOADING marker - a dark plate + the one
	# word, on the pivot at the surface's bottom band. Minted
	# hidden on EVERY panel, card and board alike (a weekly
	# board is its own surface; a challenge card is a card);
	# _refresh_launch_marker is the only writer of its
	# visibility, keyed to the launch state.
	var loading_y: float = -size.y * 0.5 + LOADING_STRIP_H * 0.5 + 0.004
	var lm_plate: MeshInstance3D = _make_card_quad(pivot,
		Vector2(size.x, LOADING_STRIP_H), Vector3(0.0, loading_y, 0.016),
		_loading_plate_mat())
	lm_plate.visible = false
	nodes["loading_plate"] = lm_plate
	var lm_label: Label3D = _make_loading_label(pivot, loading_y)
	lm_label.visible = false
	nodes["loading_label"] = lm_label
	if mode == "card":
		nodes["frame"] = _make_card_quad(pivot, CARD_FRAME_SIZE, Vector3(0.0, 0.0, -0.007), _frame_mat(false))
		# The tournie border (GRADFIX8 item 4): a ring quad
		# on the SAME pivot, behind the frame - it rides the
		# drum, the pop and the flip exactly as the card
		# does, with no transform of its own to shear or
		# lag. Hidden until _apply_tourney_borders seats a
		# live challenge's colour on it; its material is
		# the shared per-type ShaderMaterial (assigned
		# there, never minted per card).
		var border: MeshInstance3D = MeshInstance3D.new()
		border.name = "TourneyBorder"
		var tbqm: QuadMesh = QuadMesh.new()
		tbqm.size = TOURNEY_BORDER_OUTER
		border.mesh = tbqm
		border.position = Vector3(0.0, 0.0, -0.010)
		border.visible = false
		pivot.add_child(border)
		nodes["border"] = border
		nodes["border_on"] = false
		nodes["border_type"] = ""
		nodes["border_color"] = Color(0.0, 0.0, 0.0, 0.0)
		nodes["label"] = _make_card_label(pivot, game.title)
		# The plate starts at the strip's floor size; _seat_card
		# grows it to the title block's measured height once the
		# label is in the tree and its AABB is real.
		nodes["plate"] = _make_card_quad(pivot, LABEL_STRIP_SIZE, Vector3(0.0, LABEL_STRIP_Y, 0.005), _plate_mat())
		# FIX162: the PINemHi mark's word, riding over the
		# shader's mark badge (see _make_mark_label).
		nodes["mark_label"] = _make_mark_label(pivot)
		# The back assembly: a holder turned PI inside the
		# pivot, so the pivot's own half-turn brings it square
		# to the player. Its local frame is the front's mirror:
		# frame behind (-0.007), face at +0.001 (a breath proud
		# of the front face's plane, so the two never z-fight
		# at the turn's edge-on instant). Hidden until the
		# flip's midpoint swap (see _apply_flip_side).
		# GRADFIX13 (item 2): the back carries NO Launch
		# button - the plinth is stripped everywhere (Chris:
		# "they all launch, we know they launch, you press A
		# to launch, its not necessary"). The NC seam
		# PVLDS_GF13_NC=plinth mints the button again, on its
		# old seat, so the strip's census legs fail by name.
		var back: Node3D = Node3D.new()
		back.name = "CardBack"
		back.rotation.y = PI
		back.visible = false
		pivot.add_child(back)
		nodes["back_frame"] = _make_card_quad(back, CARD_FRAME_SIZE, Vector3(0.0, 0.0, -0.007), _frame_mat(false))
		var bface: MeshInstance3D = MeshInstance3D.new()
		bface.name = "CardBackFace"
		var bqm: QuadMesh = QuadMesh.new()
		bqm.size = CARD_SIZE
		bface.mesh = bqm
		var bmat: StandardMaterial3D = StandardMaterial3D.new()
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		# GRADFIX15 (item 1): the back face is a frameless board
		# face (its texture is text on transparency), so its
		# material blends alpha like the standing boards' -
		# without this the transparent field would render as
		# an opaque black slab - and it stands on the clear
		# texture until its first real capture lands.
		bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bmat.albedo_texture = clear_tex()
		bface.material_override = bmat
		bface.position = Vector3(0.0, 0.0, 0.001)
		back.add_child(bface)
		nodes["back"] = back
		nodes["back_mat"] = bmat
		if _plinth_nc():
			var blq: ClickableQuad = ClickableQuad.new()
			blq.setup("panel_launch", game.game_id, _placeholder_tex, PANEL_LAUNCH_SIZE)
			blq.position = Vector3(0.0, RoomSpecs.board_launch_y(), 0.020)
			blq.pick_enabled = false
			back.add_child(blq)
			nodes["back_launch"] = blq
		else:
			nodes["back_launch"] = null
		nodes["back_key"] = "" ## the content key this card's back texture was rendered for ("" = never)
		nodes["back_tex_real"] = false ## the back's standing texture is a real capture, not the fallback solid
	# GRADFIX13 (item 2): the front Launch plinth is stripped
	# with the back's - no quad is minted, and every consumer
	# of nodes["launch"] / _panel_launches treats the null as
	# the standing law (the arrays stay parallel, null-filled,
	# exactly as back_launch entries always could be). Only
	# the plinth NC mints the button, on its old seats.
	var lq: ClickableQuad = null
	if _plinth_nc():
		lq = ClickableQuad.new()
		lq.setup("panel_launch", game.game_id, _placeholder_tex, PANEL_LAUNCH_SIZE)
		lq.position = Vector3(0.0, RoomSpecs.board_launch_y() if mode == "board" else PANEL_LAUNCH_Y, 0.020)
		pivot.add_child(lq)
	nodes["launch"] = lq
	# The card's layer stack, declared (the GRAD FIX round):
	# at equal render priority the transparent sort could seat
	# the depth-writing face AFTER its own nameplate and label
	# and paint over both - the "names come and go" fault. The
	# order is now contractual: the quad's highlight frame
	# first, the face next, then the plate (its material's
	# priority, in _plate_mat), the power overlay above the
	# face (-1, in _build_power_overlay), the label at the
	# default 0, and (plinth NC only) the Launch pair on top.
	# The NC seam PVLDS_GRAD_NC=nofaceorder restores the
	# undeclared stack.
	if OS.get_environment("PVLDS_GRAD_NC") != "nofaceorder":
		q.set_stack_order(-4, -3)
		if lq != null:
			lq.set_stack_order(0, 1)
	return nodes


## GRADFIX13 (item 2): the Launch-plinth negative control -
## true only when the harness asks for the stripped plinths
## back (PVLDS_GF13_NC=plinth), so the strip's census legs
## can fail against the restored furniture by name.
func _plinth_nc() -> bool:
	return OS.get_environment("PVLDS_GF13_NC") == "plinth"


## FIX140: the panel pool's one contract. The pool holds one
## node set per (game, MODE) - a library card and a Tournament
## board are different panels for the same game_id, and in the
## Tournament Room they stand SIMULTANEOUSLY (an owned weekly
## board seats on its library entry - the very game a WoVP
## challenge card may also seat). Every fetch and mint walks
## through _pool_key / pool_nodes; no consumer keys the pool
## by game_id alone. Under the NC seam
## (PVLDS_FIX140_NC=sharedroot) the key collapses to the bare
## game_id - the pre-fix shape - and _pool_card's mismatch
## free returns with it, so the fix140 legs fail by name.
## FIX141: the key carries a third component, the SEAT - the
## standing row's own identity (see pool_seat_for_idx). Two
## rows of the SAME game in the SAME mode (two WoVP challenges
## on one table; two weekly contests resolved to one table)
## are different panels standing at different seats, so the
## (game, mode) key alone collided exactly as the game-only
## key had: the second seat stole the first row's panel.
## Under the FIX141 NC seam (PVLDS_FIX141_NC=pergame) the key
## drops the seat - the FIX140 shape - so the fix141 legs
## fail by name while the fix140 legs still pass.
func _pool_key(game_id: String, mode: String, seat: String = "") -> String:
	if RoomSpecs.fix140_nc == "sharedroot":
		return game_id
	if RoomSpecs.fix141_nc == "pergame":
		return game_id + "|" + mode
	return game_id + "|" + mode + "|" + seat


## One game's pooled nodes for one mode at one seat ({} when
## that seat has none standing). The public face of the pool
## contract - Main's censuses and smokes read through here
## too. The seat defaults to "" (the seatless rows: the
## library's cards, the state rows, the separator).
func pool_nodes(game_id: String, mode: String, seat: String = "") -> Dictionary:
	return _panel_pool.get(_pool_key(game_id, mode, seat), {}) as Dictionary


## FIX141: a standing row's seat - the identity its panel is
## pooled under. Challenge rows seat by their challenge,
## weekly rows by their contest; every other row (and the
## library, which has no rows) is seatless. Derived in this
## one place from the standing rows, so the seat loop, the
## marker writer and every per-idx fetch name the same seat.
## Rows are built 1:1 from the challenge/contest lists, whose
## ids are unique; should two rows ever derive the same base
## seat (the same challenge listed twice), an ordinal suffix
## keeps them distinct - deterministically, since the rows
## rebuild in the same order from the same pushes.
func _row_seat_base(idx: int) -> String:
	if not _tournament or idx < 0 or idx >= _tournament_rows.size():
		return ""
	var row: Dictionary = _tournament_rows[idx] as Dictionary
	match str(row.get("kind", "")):
		"challenge":
			var ch: WovpChallenge = row.get("challenge") as WovpChallenge
			return "ch:" + ch.challenge_id if ch != null else ""
		"pinemhi":
			var contest: Dictionary = row.get("contest", {}) as Dictionary
			var cid: String = str(contest.get("id", ""))
			return "wk:" + cid if cid != "" else ""
	return ""


func pool_seat_for_idx(idx: int) -> String:
	var base: String = _row_seat_base(idx)
	if base == "":
		return ""
	var dup: int = 0
	for j: int in range(idx):
		if _row_seat_base(j) == base:
			dup += 1
	return base if dup == 0 else base + "#" + str(dup + 1)


## Get a game's card nodes from the pool, minting them if this
## mode has none. FIX140: a mode mismatch is no longer a
## collision to resolve - the other mode's set is a different
## pool entry, standing at its own seat, and is never freed,
## re-minted or borrowed here. FIX141: the seat (the caller's
## row identity, pool_seat_for_idx) splits same-mode rows of
## one game the same way - another row's set is a different
## entry and is never borrowed here either. (The pre-fix body keyed the
## pool by game_id alone and freed the standing set on a
## mismatch: a game seated as a weekly board and then as a
## challenge card lost the board's root under its row -
## freed-quad errors and a segfault, convicted in FIX139's
## staging. The NC seam restores that body whole.)
func _pool_card(game: GameEntry, mode_override: String = "", seat: String = "") -> Dictionary:
	# Since the Tournament redesign, challenge panels are
	# CARDS (the board stands beside the centred one as
	# furniture); only the state row still wears a board face.
	# PINEMHI2: the weekly rows wear board faces too - their
	# panels ARE their boards (no card, no companion).
	# FIX135: the seat loop passes the ROW's mode - a weekly
	# board row is a board whatever game it seats. Keying the
	# mode on the game id alone built an owned weekly row
	# (seated on its library entry since FIX134) as a library
	# CARD: nameplate and plate standing over the board's
	# last rows, the full focus frame, the narrower size.
	var mode: String = mode_override
	if mode == "":
		mode = "board" if (_tournament and (game.game_id == "wovp:state" or game.game_id.begins_with("pinemhi:"))) else "card"
	if RoomSpecs.fix140_nc == "sharedroot":
		# NC (PVLDS_FIX140_NC=sharedroot): the pre-FIX140
		# pool, verbatim - one set per game_id, a mismatch
		# freed and re-minted at the new mode's size.
		var old: Dictionary = _panel_pool.get(game.game_id, {}) as Dictionary
		if not old.is_empty() and str(old.get("mode", "")) != mode:
			var old_root: ClickableQuad = old.get("root") as ClickableQuad
			if old_root != null and is_instance_valid(old_root):
				if old_root.get_parent() != null:
					old_root.get_parent().remove_child(old_root)
				old_root.queue_free()
			old = {}
			_panel_face_key.erase(game.game_id)
		if old.is_empty():
			old = _make_card_nodes(game, mode)
			_panel_pool[game.game_id] = old
		return old
	var nodes: Dictionary = _panel_pool.get(_pool_key(game.game_id, mode, seat), {}) as Dictionary
	if nodes.is_empty():
		nodes = _make_card_nodes(game, mode)
		_panel_pool[_pool_key(game.game_id, mode, seat)] = nodes
	return nodes


## Seat a pooled card on the drum at its shelf place and set
## its per-view state: transform, base position and pop
## direction for the pop's bookkeeping, the nameplate's grown
## plate (first seat only), and the Launch button's seat
## (below the plate - or at the card's top when a long title's
## plate grows down over the low seat).
func _seat_card(idx: int, nodes: Dictionary) -> void:
	var q: ClickableQuad = nodes["root"] as ClickableQuad
	if str(nodes.get("mode", "")) == "board":
		# A board-mode panel is the Tournament state row: it
		# carries no Launch, ever - hide its Launch quad from
		# the first frame, not whenever the async state fill
		# lands (the fill re-asserts the same law; GRADFIX6's
		# fill reorder - window faces before state faces, so
		# entry never waits - exposed the seat-time gap).
		var slq: ClickableQuad = nodes.get("launch") as ClickableQuad
		if slq != null:
			slq.visible = false
			slq.pick_enabled = false
	var coord: Vector2i = _grid_coord(idx)
	var t: Transform3D = _card_transform_at(coord.x, coord.y)
	if q.get_parent() != _wall:
		_wall.add_child(q)
	q.transform = t
	_panel_base_pos[idx] = t.origin
	_panel_pop_dir[idx] = t.basis.z.normalized()
	if str(nodes.get("mode", "")) == "card" and not bool(nodes.get("plate_done", false)):
		nodes["plate_done"] = true
		# The seat-time derivation: the label has not shaped
		# its text yet at this point in the seat (its AABB
		# still reads empty - measured over the whole fixture
		# library, GRADFIX2), so what this applies is the
		# strip's floor plate with the Launch at the low seat.
		# The standing derivation below re-derives both from
		# the label's REAL AABB once the text stands shaped;
		# this pass only guarantees a plate exists from the
		# first frame.
		var label0: Label3D = nodes["label"] as Label3D
		nodes["plate_basis_h"] = -1.0
		_apply_card_plate(nodes, label0.get_aabb())


## Derive a card's nameplate and Launch seat from a title
## block: the plate grows to the block's measured height
## (the strip's floor size for a one-line name), and the
## Launch button moves to the card's top when the grown
## plate's bottom would reach its low seat - the plate
## never shares ground with the button, by construction.
## Whether a card's STANDING face is an art face, for the
## plate law below (GRADFIX7 item 1): the stamped face key's
## art segment is non-empty AND the fill recorded a real art
## aspect for the panel's current seat. A styled title card
## (empty art segment, aspect 0) is NOT an art face even
## though its plate and label stand hidden - the plate law
## must not read geometry off a face that is not standing.
func _nodes_face_is_art(nodes: Dictionary) -> bool:
	var root: ClickableQuad = nodes.get("root") as ClickableQuad
	if root == null:
		return false
	var gid: String = root.payload
	if gid == "":
		return false
	var fkey: String = str(_panel_face_key.get(gid, ""))
	var parts: PackedStringArray = fkey.split("|")
	if parts.size() <= 1 or parts[1] == "":
		return false
	# FIX141: the aspect is THIS panel's seat's - found by
	# the root's identity, not by the first row naming the
	# game (a second row of the game has its own aspect,
	# still 0 until its own fill lands).
	for idx: int in range(_panels.size()):
		if _panels[idx] == root:
			return idx < _panel_art_aspect.size() and _panel_art_aspect[idx] > 0.0
	return false


func _apply_card_plate(nodes: Dictionary, aabb: AABB) -> void:
	var plate: MeshInstance3D = nodes["plate"] as MeshInstance3D
	var block_h: float = maxf(LABEL_STRIP_SIZE.y, aabb.size.y + 0.034)
	var block_cy: float = LABEL_STRIP_Y + aabb.position.y + aabb.size.y * 0.5
	var pq: QuadMesh = plate.mesh as QuadMesh
	if pq != null:
		pq.size = Vector2(LABEL_STRIP_SIZE.x, block_h)
	plate.position = Vector3(0.0, block_cy, 0.005)
	# GRADFIX13 (item 2): the plate derivation used to also
	# seat the card's Launch button - low, or at the card's
	# top (PANEL_LAUNCH_Y_TOP) when a long title's grown
	# plate would reach the low seat (the GRADFIX2/GRADFIX7
	# seat law). The plinth is stripped, so the seat law
	# dies with it: the plate derives from the live label
	# AABB alone, and a long multi-line name's block now
	# answers to nothing below it - the card's face bottom
	# is the only bound (the census's name legs re-prove
	# the block standing whole on its plate). Under the
	# plinth NC the button is minted again and the old seat
	# law re-applies, so the NC's census can convict it.
	var lq: ClickableQuad = nodes.get("launch") as ClickableQuad
	if lq != null:
		var plate_bottom: float = block_cy - block_h * 0.5
		var top_seat: bool = plate_bottom < -0.40 and _nodes_face_is_art(nodes)
		lq.position = Vector3(0.0, PANEL_LAUNCH_Y_TOP if top_seat else PANEL_LAUNCH_Y, 0.020)


## The GRADFIX2 item 1 fix: the nameplate derivation runs
## again from the label's LIVE AABB. At seat time the
## label's geometry does not exist yet (the AABB reads
## empty for every card - the probe over the fixture
## library: 103 of 103), so the shipped derivation sized
## every plate at the one-line floor and never moved a
## Launch: multi-line names overflowed the plate and their
## last line fell under the low Launch plinth - No Fear's
## third line, Capt. Fantastic's, Indiana Jones's, and The
## Addams Family's first line standing off its plate
## (item 5: the label was whole; the plate was one line
## tall). The refresh re-derives plate and Launch seat
## from the shaped block, per card, until the AABB it
## applied matches the label's standing AABB. The NC seam
## PVLDS_GRADFIX_NC=staleplate restores the shipped
## seat-time-only behaviour so the census's plinth legs
## fail against it by name.
func _refresh_card_plate(nodes: Dictionary) -> bool:
	if OS.get_environment("PVLDS_GRADFIX_NC") == "staleplate":
		return true
	if str(nodes.get("mode", "")) != "card":
		return true
	var label: Label3D = nodes["label"] as Label3D
	if label == null:
		return true
	var aabb: AABB = label.get_aabb()
	if aabb.size.y <= 0.0:
		return false ## not shaped yet - a later sweep retries
	if absf(aabb.size.y - float(nodes.get("plate_basis_h", -1.0))) < 0.001:
		return true ## the standing derivation already wears this block
	nodes["plate_basis_h"] = aabb.size.y
	_apply_card_plate(nodes, aabb)
	return true


## One sweep of the standing wall's plate refresh; true
## when every standing card's plate wears its label's
## standing AABB. Driven from _process while a rebuild's
## plates are pending (a label shapes within a frame or
## two of standing; the sweep retires itself).
func _refresh_all_card_plates() -> bool:
	var settled: bool = true
	for idx: int in range(_panels.size()):
		if idx >= _visible_games.size():
			break
		# FIX140: the seat's own mode - a weekly board seat
		# reads its board entry (which has no plate to
		# refresh), never the game's card entry.
		# FIX141: and its own seat - a second row of the same
		# game refreshes its own panel's plate, never the
		# first row's.
		var nodes: Dictionary = pool_nodes(_visible_games[idx].game_id,
			"board" if _tourn_board_panel_idx(idx) else "card", pool_seat_for_idx(idx))
		if not nodes.is_empty() and not _refresh_card_plate(nodes):
			settled = false
	return settled


## (The shelf's bookend fins - DOME3's dark slabs with amber
## bars, one column past each shelf end - were removed
## entirely by GRADFIX8 item 5, Chris's order: "doesn't fit
## aesthetic", after days of trying to be rid of them. No
## replacement geometry. The Tournament view already stood
## without them since GRADFIX3; the library's pair followed
## here - builder, window gating and rebuild seating are
## all gone, and bookend_fin_count() below is the census
## that proves no fin node stands in either view.)


## Centre the drum on a shelf index: the swing target moves,
## the window and the centred frame follow, and the page
## bookkeeping (the rail's readout, the persisted view) is
## derived here so every travel - step, jump, pick, restore -
## keeps one truth. Input is never gated by the swing: a step
## mid-swing retargets from the drum's current angle.
func _set_centre(index: int, snap: bool = false) -> void:
	if _visible_games.is_empty():
		return
	_roll_dir = 0 ## FIX163: any centre command supersedes a standing roll (the roll's own drive never calls here - it commits centre itself, in _roll_follow)
	_roll_source = 0
	var clamped: int = clampi(index, 0, _visible_games.size() - 1)
	var col: int = _grid_coord(clamped).x
	var target: float = _yaw_for_column(col)
	var changed: bool = clamped != _centre_index
	var from_col: int = _grid_coord(_centre_index).x if _centre_index >= 0 and _centre_index < _panels.size() else col
	_centre_index = clamped
	_page = _centre_index / PAGE_SIZE
	if snap or _wall == null:
		_drum_yaw = target
		_swing_to = target
		_swing_vel = 0.0
		_swing_active = false
		_swing_journey = false
		_roll_dir = 0 ## a teleport kills the roll outright (already cleared at the door; restated for the snap's own record)
		_step_from_col = -1 ## a teleport is not a step: no settle record
		_step_to_col = -1
		if _wall != null:
			_wall.rotation.y = target
	elif target != _swing_to or not _swing_active:
		if absf(target - _drum_yaw) < 0.0001 and absf(_swing_vel) < 0.001:
			_drum_yaw = target
			_swing_to = target
			_swing_vel = 0.0
			_swing_active = false
			_swing_journey = false
			if _wall != null:
				_wall.rotation.y = target
		else:
			# A retarget only names the new target and
			# recalibrates the spring from the distance left:
			# the velocity is NOT reset - the drum bends its
			# path instead of restarting a curve (the GRAD
			# FIX round's glide; see _update_swing). A
			# retarget that arrives while the drum is already
			# travelling the same way marks a journey: the
			# spring softens to the stepping cadence, so a
			# held scroll chains discrete steps instead of
			# settling between them - a train of steps with
			# settle plateaus, never a cruise (OPTIMIZE: the
			# held-stick cruise is deleted with the SMOOTH
			# driver; the poll's repeat cadence retargets
			# through this same path).
			if _swing_active and absf(_swing_vel) > 0.05 \
					and signf(target - _drum_yaw) == signf(_swing_vel):
				_swing_journey = true
			_swing_to = target
			var cols: float = absf(target - _drum_yaw) / deg_to_rad(ANGLE_STEP_DEG)
			_swing_cols = cols
			_swing_duration = clampf(0.14 + 0.055 * sqrt(maxf(cols, 1.0)), SWING_MIN_SEC, SWING_MAX_SEC)
			_swing_active = true
			_step_begin(from_col, col) ## OPTIMIZE telemetry: the step record opens (it lands in _update_swing)
	if changed:
		# GRADFIX17 telemetry: a centre change's parts, timed
		# - this block is the per-column work travel pays,
		# and a slow part names itself in the log.
		var tel_c_t0: int = Time.get_ticks_usec()
		_refresh_window()
		var tel_c_t1: int = Time.get_ticks_usec()
		_refresh_card_frames()
		var tel_c_t2: int = Time.get_ticks_usec()
		_request_window_fill()
		var tel_c_ms: float = float(Time.get_ticks_usec() - tel_c_t0) / 1000.0
		if tel_c_ms >= 4.0:
			_art_event("seg", {
				"seg": "set_centre", "cost_ms": tel_c_ms,
				"window_ms": float(tel_c_t1 - tel_c_t0) / 1000.0,
				"frames_ms": float(tel_c_t2 - tel_c_t1) / 1000.0,
				"fill_ms": float(Time.get_ticks_usec() - tel_c_t2) / 1000.0,
				"col": col, "roll_dir": _roll_dir, "snap": snap,
			})
		# No companion follows the centre any more (the flip
		# replaced the wing/board): a centre change is one of
		# the flip's closing conditions, and _update_flip
		# reads it per frame - no hook needed here.


## Per-frame swing drive, from _process. ONE driver stands
## (OPTIMIZE round): STEPPED - the critically damped spring
## (the classic smooth-damp form) carries the drum to its
## target, velocity included. The prototype's per-step cubic
## ease-out restarted its curve at every retarget, so a
## stepped journey - or a laser hover sweeping the shelf -
## moved as dart-and-settle, dart-and-settle: the ratchet the
## player reported (the GRAD FIX round). The spring never
## restarts: a retarget bends the path, the velocity carries
## through, and travel reads as one continuous glide. Its
## stiffness is calibrated from the standing duration law
## (tau = duration / 3.5), so arrival times stay inside the
## envelope the law always promised - motion never gates
## input and no journey takes longer than it used to - and
## the landing is exact: inside a hair of the target the drum
## snaps onto it, at rest, like it always did.
##
## FIX163: the SMOOTH gait rides this same spring. In the
## stepped gait a held stick repeats discrete steps at the
## poll's step-repeat cadence, each retargeting through
## _set_centre's journey logic above - a train of discrete
## steps with settle plateaus, exactly as OPTIMIZE left it.
## In the smooth gait the poll arms the ROLL on the hold's
## second step (see _roll_extend): the target keeps extending
## ahead of the drum so the spring never lands, and the
## centre is DERIVED from the drum's yaw as it passes each
## column (_roll_follow) - position is the truth, and every
## roll exit settles through _end_roll, at most half a
## column from where the drum was released.
func _update_swing(delta: float) -> void:
	if _roll_dir != 0:
		_roll_extend() ## FIX163: the roll's target extension (may end the roll - the shelf's end, a context break)
	if _swing_active and _wall != null:
		var tau: float = maxf(_swing_duration / (3.5 + 0.55 * log(maxf(_swing_cols, 1.0))), 0.02)
		if _swing_journey:
			tau = maxf(tau, 0.11)
		var omega: float = 2.0 / tau
		var x: float = omega * delta
		var ex: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
		var change: float = _drum_yaw - _swing_to
		var temp: float = (_swing_vel + omega * change) * delta
		_swing_vel = (_swing_vel - omega * temp) * ex
		_drum_yaw = _swing_to + (change + temp) * ex
		if absf(_drum_yaw - _swing_to) < 0.00035 and absf(_swing_vel) < 0.05:
			_drum_yaw = _swing_to
			_swing_vel = 0.0
			_swing_active = false
			_swing_journey = false
			_step_rest_timer = STEP_REST_SEC ## OPTIMIZE finish: a queued hold-repeat waits out this rest (the inter-step plateau)
			_step_landed() ## OPTIMIZE telemetry: the step record closes with its settle duration
		_wall.rotation.y = _drum_yaw
	if _roll_dir != 0 and _wall != null:
		_roll_follow() ## FIX163: the centre (and the focus) follow the drum's actual yaw


## FIX163: the production SMOOTH gait's roll (this is the
## shape the retired NC cruise seam prototyped, rebuilt on
## the FIX163 step-0 conviction). While the roll stands, the
## swing's target keeps extending column by column ahead of
## the drum, so the spring never lands and no settle plateau
## forms. Armed by the _process poll on a held stick's second
## same-direction step, or by _follow_centre on an edge
## hold's second emitted step. The invariants:
##
## - POSITION IS THE TRUTH. The centre is derived from the
##   drum's actual yaw (_roll_follow), never from the
##   target, and the FOCUS rides the roll - the seam left
##   focus at the arm point, and _follow_centre re-seated
##   the drum on that stale focus the frame the roll ended:
##   the field's snap-back (a whole roll's travel, reversed)
##   and, under a continued hold into the shelf's end, its
##   loop (snap back, re-arm, roll again - 96 re-arms in
##   one 30 s box hold; see the FIX163 STATUS step 0).
## - ONE EXIT DOOR. Every way out - release, direction
##   change, the shelf's end, a context break, a gait
##   change - passes through _end_roll, which settles the
##   spring on the column nearest the drum (or the end
##   column), so _follow_centre resumes to a focus and a
##   centre that already agree.
## - ENDS STOP. The extension clamps to the shelf; a roll
##   that reaches the end dies there and settles ON the end
##   column. The centre sequence is monotonic by
##   construction (the spring cannot overshoot, and the
##   derived centre only moves with the yaw).

## The roll's context law (the seam's, verbatim in
## substance): the roll stands only while its world stands -
## the plain library wall, no panel or placard up, no load
## wait, a card focused.
func _roll_context_stands() -> bool:
	return _mode == "wall" and not _tournament and not _placard_up and not _decl_up and not _setup_panel_up \
		and _launching_game_id == "" and _focused != null and _panels.find(_focused) >= 0


## The extension half (runs before the spring integrates):
## the seam's pace law, unchanged - re-extend one column
## when the drum closes within 0.6 column of the target,
## the standing duration law recalibrates the spring. (That
## law produced the roll the field called "fast" twice.)
func _roll_extend() -> void:
	if _columns <= 0 or not _roll_context_stands():
		_end_roll()
		return
	var step_rad: float = deg_to_rad(ANGLE_STEP_DEG)
	var target_col: int = clampi(int(roundf(_swing_to / step_rad)), 0, _columns - 1)
	if absf(_drum_yaw - _swing_to) < step_rad * 0.6:
		var next_col: int = clampi(target_col + _roll_dir, 0, _columns - 1)
		if next_col == target_col:
			_end_roll(target_col) ## the shelf's end: the roll dies and settles ON the end column
			return
		_swing_to = _yaw_for_column(next_col)
		_swing_cols = absf(_swing_to - _drum_yaw) / step_rad
		_swing_duration = clampf(0.14 + 0.055 * sqrt(maxf(_swing_cols, 1.0)), SWING_MIN_SEC, SWING_MAX_SEC)
		_swing_active = true


## The derivation half (runs after the spring integrates):
## the centre column is the column nearest the drum's ACTUAL
## yaw, committed as the drum passes it - and the focus
## rides to the same panel, so focus, centre and drum can
## never disagree when the roll ends.
func _roll_follow() -> void:
	if _columns <= 0 or _panels.is_empty():
		return
	var step_rad: float = deg_to_rad(ANGLE_STEP_DEG)
	var col: int = clampi(int(roundf(_drum_yaw / step_rad)), 0, _columns - 1)
	var centre_col: int = _grid_coord(_centre_index).x if _centre_index >= 0 and _centre_index < _panels.size() else -1
	if col != centre_col:
		_roll_commit(col)


## Commit the centre (and the focus) to a column's panel -
## the roll's own bookkeeping: no swing retarget (the roll
## owns the target), the window and the centred frame
## follow, the fill is requested, exactly the work a stepped
## centre change pays in _set_centre.
func _roll_commit(col: int) -> void:
	var band: int = _grid_coord(_centre_index).y if _centre_index >= 0 and _centre_index < _panels.size() else 0
	var idx: int = _panel_in_column(col, band)
	if idx < 0:
		return
	if idx != _centre_index:
		_centre_index = idx
		_page = _centre_index / PAGE_SIZE
		_refresh_window()
		_refresh_card_frames()
		_request_window_fill()
	if _panels[idx] != _focused:
		_set_focused(_panels[idx])


## The roll's one exit door: the roll clears, centre and
## focus commit to the settle column, and the spring is
## retargeted onto it by the standing duration law - its
## velocity carried, never reset (the GRAD glide law). With
## no column named, the settle column is the follow law's
## committed centre - the position truth, already the
## drum's nearest column as of the last completed follow -
## so a release anywhere settles within half a column of
## where the drum stood when the roll let go, and the
## answer never depends on how much of one more frame the
## spring integrated toward the extended target first
## (the smoothroll smoke's release-0 conviction: a fresh
## nearest(yaw) read after that extra frame flipped the
## settle a full column past the release point at harness
## pacing).
func _end_roll(settle_col: int = -1) -> void:
	if _roll_dir == 0:
		return
	_roll_dir = 0
	_roll_source = 0
	if _columns <= 0 or _panels.is_empty():
		return
	var step_rad: float = deg_to_rad(ANGLE_STEP_DEG)
	var col: int = settle_col
	if col < 0:
		if _centre_index >= 0 and _centre_index < _panels.size():
			col = _grid_coord(_centre_index).x
		else:
			col = clampi(int(roundf(_drum_yaw / step_rad)), 0, _columns - 1)
	col = clampi(col, 0, _columns - 1)
	_roll_commit(col)
	var target: float = _yaw_for_column(col)
	if absf(target - _drum_yaw) < 0.0001 and absf(_swing_vel) < 0.001:
		_drum_yaw = target
		_swing_to = target
		_swing_vel = 0.0
		_swing_active = false
		_swing_journey = false
		if _wall != null:
			_wall.rotation.y = target
		return
	_swing_to = target
	_swing_cols = absf(target - _drum_yaw) / step_rad
	_swing_duration = clampf(0.14 + 0.055 * sqrt(maxf(_swing_cols, 1.0)), SWING_MIN_SEC, SWING_MAX_SEC)
	_swing_journey = false ## a settle is not a journey: the spring keeps its short-travel stiffness
	_swing_active = true


## debug_opt_nc="costume" seam ONLY (empty in every real
## run): the deleted GF19 costume's symptom in miniature -
## while a swing travels, the drawn window's panel faces are
## swapped to blank (the clear texture) and restored at
## settle, so the dressed-during-step leg fails by name.
## Hooks: called per frame from _update_pop where the GF19
## tick stood.
func _nc_costume_tick() -> void:
	if debug_opt_nc != "costume":
		return
	var travelling: bool = _swing_active or page_slide_active()
	if travelling:
		if _panel_window_lo >= 0:
			for idx: int in range(_panels.size()):
				if _nc_costume_saved.has(idx):
					continue
				var cc: int = _grid_coord(idx).x
				if cc < _panel_window_lo or cc > _panel_window_hi:
					continue
				_nc_costume_saved[idx] = _panels[idx].current_texture()
				_panels[idx].set_texture(clear_tex())
		_nc_costume_on = true
	elif _nc_costume_on:
		for idx_v: Variant in _nc_costume_saved.keys():
			var idx: int = int(idx_v)
			if idx >= 0 and idx < _panels.size():
				var tex: Texture2D = _nc_costume_saved[idx_v] as Texture2D
				if tex != null:
					_panels[idx].set_texture(tex)
		_nc_costume_saved.clear()
		_nc_costume_on = false


## The amber frame and raised card share one visual target.
## Pointer hover can change that target without moving the wall.
func _refresh_card_frames() -> void:
	var target: ClickableQuad = _pop_target_panel()
	for idx: int in range(_panels.size()):
		if idx >= _panel_frames.size():
			break
		var f: MeshInstance3D = _panel_frames[idx]
		if f != null:
			# GRADFIX17: only the old and new highlighted frames
			# ever change material (two shared materials,
			# centre or dark) - assigning the standing one
			# again is a renderer write for nothing, per
			# panel per column. Compare and skip.
			var want_mat: StandardMaterial3D = _frame_mat(_panels[idx] == target)
			if f.material_override != want_mat:
				f.material_override = want_mat


## The drawn window: cards within VISIBLE_HALF_COLUMNS of the
## centred column are visible (and, in plain browsing, pickable);
## the rest are dark and inert.
func _refresh_window() -> void:
	var n: int = _visible_games.size()
	if n == 0 or _panels.is_empty():
		_panel_window_lo = -1
		_panel_window_hi = -1
		return
	var fc: int = _grid_coord(_centre_index).x
	_panel_window_lo = maxi(0, fc - VISIBLE_HALF_COLUMNS)
	_panel_window_hi = mini(_columns - 1, fc + VISIBLE_HALF_COLUMNS)
	var browsing: bool = _mode == "wall" and not _placard_up and not _decl_up and not _setup_panel_up and not _submit_panel_up and _launching_game_id == ""
	for idx: int in range(_panels.size()):
		var c: int = _grid_coord(idx).x
		var vis: bool = c >= _panel_window_lo and c <= _panel_window_hi
		_panels[idx].visible = vis
		if browsing:
			_panels[idx].pick_enabled = vis
			if idx < _panel_launches.size() and _panel_launches[idx] != null:
				_panel_launches[idx].pick_enabled = vis and not (_tournament and not _tournament_launchable(idx))
	for bi: int in range(_board_nodes.size()):
		var bnode2: MeshInstance3D = _board_nodes[bi] as MeshInstance3D
		if bnode2 == null:
			continue
		var bc2: Vector2i = _board_coord(bi)
		bnode2.visible = bc2.x >= _panel_window_lo and bc2.x <= _panel_window_hi
	# The haze follows the centre (see _haze_for): re-apply
	# the standing wall fade with the new centre's factors.
	# GRADFIX17: the pass itself now knows the haze moved
	# (it watches the centre column) and writes only the
	# alphas that actually change - the old shape defeated
	# its change guard here (resetting it to -1) so EVERY
	# centre change rewrote every alpha on the wall.
	_apply_wall_alpha(_wall_alpha_applied)
## Whether a Tournament panel may launch: only a challenge row
## he owns (a state row and a not-owned board carry no launch
## at all - the fill also hides their buttons; this is the
## pick-side of the same law).
func _tournament_launchable(idx: int) -> bool:
	if idx < 0 or idx >= _tournament_rows.size():
		return false
	var row: Dictionary = _tournament_rows[idx] as Dictionary
	var kind: String = str(row.get("kind", ""))
	# FIX134 (Part B): an owned weekly board launches too -
	# its row's game IS the library entry (see
	# _build_pinemhi_rows). The weekly state row (no
	# contest, never owned) and the separator stay inert.
	return (kind == "challenge" or kind == "pinemhi") and bool(row.get("owned", false))


## Whether REFRESH stands as a live rail stop right now
## (GRADFIX16 item 1). THE CONVICTION (Chris's field report,
## 2026-11-02, on the GRADFIX14 build): REFRESH stood drawn
## on the library rail but could not be selected - every
## gate in the room keyed on _tournament: _build_rail built
## the quad pick-dead, _rebuild_wall re-armed it only while
## the Tournament Room stood, _refresh_focusables admits
## only pick_enabled quads (so the focus walk, the bumper
## neighbour walk, the descent edge and the rail's trigger
## anchor list all skipped it), the pointer rig picks only
## pick_enabled quads (and _on_select refuses the rest), the
## strip lift lifts only the FOCUSED section, and
## _handle_rail's own wovp_refresh branch was tournament-
## gated besides. THE FIX: REFRESH is a rail stop in EVERY
## view, like every other stop - pressing it emits
## tournament_refresh_requested (Main re-pulls the WoVP
## boards; the fetch is view-agnostic and the room caches
## the boards for the Tournament Room), focus lands on it,
## and it lifts like any other stop. The NC value
## "refreshgate" (PVLDS_GF16_NC) restores the shipped
## tournament-only gating at this one seam, so every gate
## downstream re-closes at once.
func _refresh_pickable() -> bool:
	return debug_gf16_nc != "refreshgate" or _tournament


func _rebuild_wall() -> void:
	if debug_bulge_dump:
		_bulge_dump_open() ## FIX166 BULGE: the dump window opens with the rebuild - the bulge lives in the rebuild's first seconds
	# The NC costume seam's blank swap belongs to the wall
	# being torn down too - drop it without restoring (the
	# rebuild re-dresses every face itself).
	_nc_costume_saved.clear()
	_nc_costume_on = false
	# The power-on's performer and its overlay die with
	# the wall being torn down: drop the state without
	# touching the (about to be freed) nodes.
	_power_reset_state()
	# The flip's standing turn belongs to the wall being
	# torn down: snap it shut before the new wall seats (the
	# pooled cards keep their nodes - a pivot left turned
	# would seat its card backwards).
	_snap_flip_shut()
	for q2: ClickableQuad in _panels:
		if q2 != null and is_instance_valid(q2):
			q2.set_flip_angle(0.0)
			q2.set_face_shown(true)
	# The SETUP panel's focus, remembered across the rebuild:
	# if a rebuild ever runs while the panel stands, the
	# player's place on the panel must survive it (the tail
	# below hands it back). Scan landings no longer rebuild
	# here at all - they defer to the panel's close (see
	# adopt_library) - but the confinement law is general.
	var panel_focus: ClickableQuad = _focused if _setup_panel_up else null
	_plates_pending = true ## the new wall's nameplates re-derive once their labels shape (see _refresh_card_plate)
	_face_path_memo.clear() # a rebuilt wall re-derives its paths (the pipeline filter's memo, see _face_path_memo)
	_gen += 1
	var gen: int = _gen
	wall_ready = false
	_swing_active = false
	_swing_vel = 0.0
	_swing_journey = false
	_roll_dir = 0 ## a rebuild kills the roll with the wall it travelled
	_step_from_col = -1
	_step_to_col = -1
	_pop_awake = true ## OPTIMIZE standing-cost cut: a rebuilt wall's pops start awake
	_pop_last_target = null
	# Standing cards return to the pool (they are NOT freed:
	# a rebuild re-seats the same nodes at the new view's
	# places, faces and all - freeing and re-minting 300+
	# cards per letter pick is the pick-latency tax the pool
	# exists to refuse). The banner is Room furniture now
	# (built once, below) and never rides the drum.
	for q: ClickableQuad in _panels:
		if q != null and is_instance_valid(q) and q.get_parent() == _wall:
			_wall.remove_child(q)
	for bn: Variant in _board_nodes:
		var bnode: MeshInstance3D = bn as MeshInstance3D
		if bnode != null and is_instance_valid(bnode) and bnode.get_parent() == _wall:
			_wall.remove_child(bnode)
	_board_nodes.clear()
	_board_base_pos.clear()
	_board_pop_dir.clear()
	_panels.clear()
	_panel_launches.clear()
	_panel_back_launches.clear()
	_panel_base_pos.clear()
	_panel_pop_dir.clear()
	_panel_pop.clear()
	_panel_pop_vel.clear()
	_panel_pop_applied.clear()
	_panel_art_aspect.clear()
	_panel_frames.clear()
	_panel_plates.clear()
	_panel_labels.clear()
	_panel_window_lo = -1
	_panel_window_hi = -1
	_wall_alpha_applied = 1.0 ## fresh quads start opaque; the marquee fade re-applies from there
	_panel_alpha_applied.clear() ## GRADFIX17: the alpha pass's write-on-change caches reset with the wall (fresh materials stand at their own defaults)
	_launch_alpha_applied.clear()
	_label_alpha_applied.clear()
	_board_alpha_applied.clear()
	_alpha_flat_applied.clear()
	_alpha_haze_centre = -999
	_set_focused(null)

	_placeholder_tex = TextureFactory.make_solid(Color(0.07, 0.07, 0.11))
	_panel_size = CARD_SIZE
	_panel_face_px = CARD_FACE_PX
	if _tournament:
		# The block's own extent: pad columns + the two-band
		# block (GRADFIX4 item 3 - see TOURN_BLOCK_COL0).
		_columns = TOURN_BLOCK_COL0 + 2 * maxi(1, int(ceil(float(maxi(1, _visible_games.size())) / float(TOURN_BAND_COUNT))))
		# PINEMHI2: the weekly run seats past the pair block
		# (see _pinemhi_coord) - the drum's extent covers its
		# last column too.
		var pinemhi_n: int = 0
		for rv2: Variant in _tournament_rows:
			if str((rv2 as Dictionary).get("kind", "")) == "pinemhi":
				pinemhi_n += 1
		if pinemhi_n > 0:
			var groups2: int = maxi(1, int(ceil(float(maxi(1, _tourn_challenge_count())) / 2.0)))
			# FIX135: +1 - the separator's own column at the
			# run's head (see _pinemhi_run_start).
			_columns = maxi(_columns, TOURN_BLOCK_COL0 + 2 * groups2 + 1 + pinemhi_n)
	else:
		_columns = maxi(1, int(ceil(float(maxi(1, _visible_games.size())) / 3.0)))
	if _status_label == null:
		_build_status_line()
	# Panels for the whole standing view, seated on the drum.
	for idx: int in range(_visible_games.size()):
		var game: GameEntry = _visible_games[idx]
		var nodes: Dictionary = _pool_card(game, "board" if (_tournament and _tourn_board_panel_idx(idx)) else "", pool_seat_for_idx(idx))
		_panels.append(nodes["root"] as ClickableQuad)
		_panel_launches.append(nodes["launch"] as ClickableQuad)
		_panel_back_launches.append(nodes.get("back_launch") as ClickableQuad)
		_panel_base_pos.append(Vector3.ZERO)
		_panel_pop_dir.append(Vector3.ZERO)
		_panel_pop.append(0.0)
		_panel_pop_vel.append(0.0)
		_panel_pop_applied.append(0.0)
		_panel_art_aspect.append(0.0)
		_panel_frames.append(nodes.get("frame") as MeshInstance3D)
		_panel_plates.append(nodes.get("plate") as MeshInstance3D)
		_panel_labels.append(nodes.get("label") as Label3D)
		_seat_card(idx, nodes)
	# The new wall's tournie borders (GRADFIX8 item 4):
	# pooled cards are re-seated above, so their rings
	# are re-derived from the standing WoVP data here -
	# a rebuild never inherits a stale or missing border.
	_apply_tourney_borders()
	# The Tournament Room's standing boards (GRADFIX7 item 2):
	# one beside every challenge card, in its pair's outer
	# slot. Seated here with placeholder faces; the textures
	# fill asynchronously at the rebuild's tail - never awaited
	# on this path (an await here re-creates the first-entry
	# freeze the phase-16 legs exist to convict).
	if _tournament:
		_seat_tournament_boards()
	# No bookend fins seat here any more (GRADFIX8 item 5):
	# the Tournament view dropped them at GRADFIX3 and the
	# library's pair is now gone too - the shelf ends bare.
	# The drum rests centred on the standing centre (a rebuild
	# is a new wall: it snaps, exactly as the flat wall rebuilt
	# flat; travel WITHIN a standing wall is the swing's job).
	_centre_index = clampi(_centre_index, 0, maxi(0, _visible_games.size() - 1))
	_page = _centre_index / PAGE_SIZE if not _visible_games.is_empty() else 0
	_drum_yaw = _yaw_for_column(_grid_coord(_centre_index).x) if not _visible_games.is_empty() else 0.0
	_swing_to = _drum_yaw
	_swing_vel = 0.0
	_wall.rotation.y = _drum_yaw
	# Rail: built ONCE and persistent across rebuilds (the feel
	# round, 2026-10-24). Destroying and recreating it on every
	# page flip made every button pop back into existence as its
	# texture streamed in - Chris: "the lower filter bar
	# refreshes itself every time, every button." The bar is
	# furniture: it stands while the wall moves. A rebuild just
	# resets the standing quads' pick/alpha state to the fresh-
	# build defaults the recreate used to provide (the placard
	# branch below re-inerts them when it has to) and re-dresses
	# them from the texture cache in this same frame.
	if _rail_quads.is_empty():
		_build_rail(_placeholder_tex)
	else:
		for k: Variant in _rail_quads.keys():
			var rq: ClickableQuad = _rail_quads[k] as ClickableQuad
			if rq != null:
				rq.pick_enabled = str(k) != "page_label"
				rq.set_content_alpha(1.0)
	# REFRESH takes the same reset as every other stop
	# (GRADFIX16 item 1: it is a live stop in every view -
	# see _refresh_pickable); only the NC's restored gating
	# re-closes it over the library wall.
	var refresh_q: ClickableQuad = _rail_quads.get("wovp_refresh") as ClickableQuad
	if refresh_q != null:
		refresh_q.pick_enabled = _refresh_pickable()
	# LOADING (item 2): the rail re-seats for the room
	# that stands - the tournie strip shrinks to its
	# working set, the library strip stands whole. Runs
	# after the resets above (they restore the standing
	# defaults; the layout applies the room's set over
	# them) and before _refresh_focusables, so the
	# focusable set is computed from the laid-out rail.
	_layout_rail()
	# The alphabet strip is furniture on the same terms: built
	# once beside the rail, and every rebuild re-lays it out
	# (the "#" slot's existence follows the library), re-reads
	# its pick states (greyed letters are not stops) and
	# re-dresses it from its texture cache in this same frame.
	if _strip_quads.is_empty():
		_build_strip(_placeholder_tex)
	_refresh_strip()
	_apply_rail_textures()
	_refresh_focusables()
	_refresh_window()
	_refresh_card_frames()
	_fill_wall_textures(gen)
	if _tournament:
		_request_tournament_board_fill()
	if _placard_up:
		# A rebuild while the placard stands (the launch-failure
		# path) must not resurrect live controls behind it.
		_inert_room_quads()
		_set_focused(_placard_back)
	if _decl_up:
		# The same law behind the declaration: a rebuild while
		# it stands must not resurrect live controls behind it.
		_inert_room_quads()
		_set_focused(_decl_back)
	if _setup_panel_up:
		# The same law behind the SETUP panel: the scan-landing
		# refresh must not resurrect live controls behind it,
		# and focus stays on the panel button it was on.
		_inert_room_quads()
		_set_focused(panel_focus if panel_focus != null else _setup_panel_scan_btn)
	if debug_bulge_dump and _bulge_dump_until_msec != 0:
		_bulge_dump_write_frame() ## FIX166 BULGE: the tail milestone - the wall as the rebuild leaves it


## The status line (the wall's banner, re-homed): the library
## summary / launch status the banner quad used to carry,
## moved low and forward - the dome's top band stands where
## the banner hung, and the prototype proved a low panel
## clears every label. A dark plate with a Label3D line: no
## factory render, so a status change is instant and the
## pick-latency caches never see it. Not a quad: it is not
## pickable, focusable, or part of any pick snapshot.
## The plate sits LOW and CLOSE (y 0.09, z -1.30, in front of
## and below the strip): the graduation census proved the
## rail/strip/status stack cannot share one depth without
## eating bottom-band labels, so the status line left the
## stack - down here its top edge rides at ~40 degrees of
## depression, below every label's sight line.
func _build_status_line() -> void:
	# The Console (GRADFIX5 item 3): the plate slims with the
	# bar - 2.3 x 0.11 -> 1.95 x 0.088, the type 30 -> 26 on a
	# 680 px measure - one line, tucked under the bar at the
	# same seat. The widebar NC restores the old plate.
	var wide: bool = _console_wide()
	_status_plate = _make_card_quad(self, Vector2(2.3, 0.11) if wide else Vector2(1.95, 0.088), Vector3(0.0, 0.09, -1.30), _plate_mat())
	_status_label = Label3D.new()
	_status_label.position = Vector3(0.0, 0.09, -1.288)
	_status_label.pixel_size = 0.0028 if wide else 0.0026
	_status_label.font_size = 30 if wide else 26
	_status_label.width = 780.0 if wide else 680.0
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.outline_size = 6
	_status_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	_status_label.modulate = Color(0.92, 0.95, 1.0)
	add_child(_status_label)
	# READOUT (Ruling 1): the numbers' new home. A small
	# Label3D centered above the strip bar - the bar's
	# centre rides _rail_seat_y (0.225) with tile height
	# RAIL_TILE_H (0.115), so its top edge stands at 0.2825
	# on the z -1.62 plane; the numbers seat at y 0.325 on
	# that same plane, in quiet type (font 20 against the
	# plate's 26): present, never forward - the line Chris
	# "hardly looks at" stops shouting from the low plate.
	# Like the plate, it is furniture: not pickable, not
	# focusable, part of no pick snapshot - a text set is
	# its whole cost, refreshed inside _refresh_banner.
	_numbers_label = Label3D.new()
	_numbers_label.position = Vector3(0.0, 0.325, -1.62)
	_numbers_label.pixel_size = 0.0022
	_numbers_label.font_size = 20
	_numbers_label.width = 900.0
	_numbers_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_numbers_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_numbers_label.outline_size = 5
	_numbers_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	_numbers_label.modulate = Color(0.78, 0.83, 0.92)
	_numbers_label.visible = false
	add_child(_numbers_label)
	# AUTOFIND: the update segment - a second small label
	# in the room's amber (NUMBER_POP), left-aligned so its
	# text starts exactly at its seat; _seat_update_segment
	# parks that seat off the numbers text's right edge
	# whenever the banner refresh runs. Hidden unless Main
	# applied a standing update at this entry.
	_update_label = Label3D.new()
	_update_label.text = "UPDATE AVAILABLE"
	_update_label.pixel_size = 0.0022
	_update_label.font_size = 20
	_update_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_update_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_update_label.outline_size = 5
	_update_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	_update_label.modulate = RoomSpecs.NUMBER_POP
	_update_label.visible = false
	add_child(_update_label)
	# READOUT (Ruling 2): the tournie controls line's
	# second line - the headline (Y - SUBMIT A SCORE)
	# rides the standing _status_label at a grown plate
	# seat (see _apply_plate_layout); this small line
	# under it names the screen's other unlabelled
	# command (A - PLAY). It stands only in the tournie
	# routine state; its seat here is the grown seat, and
	# _apply_plate_layout owns its visibility.
	_controls_label = Label3D.new()
	_controls_label.position = Vector3(0.0, 0.078, -1.288)
	_controls_label.pixel_size = 0.0022
	_controls_label.font_size = 19
	_controls_label.width = 680.0
	_controls_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_controls_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_controls_label.outline_size = 5
	_controls_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9)
	_controls_label.modulate = Color(0.78, 0.83, 0.92)
	_controls_label.text = "A - PLAY · X - MY SUBMISSIONS · START - TOP 10" ## FIX187: the line names every tournie command - MENU (the pad's START) cycles the focused card's board faces
	_controls_label.visible = false
	add_child(_controls_label)


func _build_rail(placeholder: Texture2D) -> void:
	# ~26 degrees below the eye line and far enough out that the full
	# rail width sits inside a 16:9 frustum (it was clipped at the
	# bottom edge of the flat view when it hugged the player).
	# The seat was re-tuned at graduation, three rounds deep.
	# The flat wall's rail (0.45 / -1.85) projected over the
	# dome's bottom band. The census then convicted the STACK:
	# rail + status plate + strip cannot fit between the
	# bottom labels' sight line and the floor at any single
	# depth - and an eye-centred ARC rail (constant depression,
	# zero label intrusions) spans +/-75 degrees of azimuth,
	# furniture beside the user's head. The shipped shape: the
	# status plate leaves the stack (a low console plate in
	# front of the strip, _build_status_line), and the two
	# remaining rows sit at the prototype panel's distance:
	# rail centre 0.225 (top 0.30 - at the widest in-zone stop
	# its top edge holds ~25.6 degrees of depression against
	# the labels' ~24.5), strip below it (STRIP_Y - 0.045
	# since Console pass 2, GRADFIX6), both at z -1.62.
	# Beyond the browsing zone the flat rail's far ends still
	# graze fringe labels in the desk projection; the census
	# counts and prints those, it does not convict them.
	var y: float = 0.225
	var z: float = -1.62
	# The Console (GRADFIX5 item 3): the same twelve stops at
	# x0.72 widths, gaps closed to RAIL_GAP, tiles RAIL_TILE_H
	# tall - total span 2.96 m against the old 4.225 (70%).
	# Console pass 2 (GRADFIX6 item 4): widths x0.90 again -
	# span 2.687 m, total angular width 79.3 degrees at the
	# rail's z -1.62 (see the constants block for the full
	# arithmetic). The widebar NC restores the pre-Console
	# row wholesale. GRADFIX8 (item 6) then drops the two
	# pager stops from both rows: the standing span is
	# 2.417 m over ten entries (see the GRADFIX8 note on the
	# defs below). GRADFIX11 (Chris's order) seats the NEW
	# filter tile after RECENTS in both rows: the standing
	# Console span is 2.591 m over eleven entries.
	var defs: Array = []
	# GRADFIX8 (item 6, Chris's order): the < > pager stops
	# are REMOVED from both bars' defs - unused, with the
	# thumbstick and bumpers covering travel. What stays is
	# the page-position READOUT (page_label): information,
	# not navigation - it keeps its seat in the row, now
	# directly right of TOURNAMENT, and _set_centre keeps
	# its text tracking the centred column's page exactly
	# as before. Page TRAVEL itself is untouched: the
	# bumpers (_bumper_page) and _handle_rail's page
	# branches remain the travel engine.
	if _console_wide():
		defs = [
			["filter:all", 0.30], ["filter:vr", 0.24], ["filter:favorites", 0.44], ["filter:recents", 0.40], ["filter:new", 0.24],
			["sort", 0.46], ["tournament", 0.44], ["page_label", 0.28],
			["wovp_refresh", 0.32], ["desk", 0.32], ["exit", 0.28],
		]
	else:
		defs = [
			["filter:all", 0.194], ["filter:vr", 0.156], ["filter:favorites", 0.285], ["filter:recents", 0.259], ["filter:new", 0.156],
			["sort", 0.298], ["tournament", 0.285], ["page_label", 0.182],
			["wovp_refresh", 0.207], ["desk", 0.207], ["exit", 0.182],
		]
	var gap: float = 0.035 if _console_wide() else RAIL_GAP
	var tile_h: float = 0.15 if _console_wide() else RAIL_TILE_H
	var total: float = 0.0
	for d: Variant in defs:
		total += float(d[1]) + gap
	total -= gap
	# LOADING (item 2): snapshot the built defs RAW (before
	# the strip scaling below mutates them) plus the seat
	# constants, so _layout_rail can re-seat the room's
	# working set at these same widths on every rebuild.
	_rail_defs = defs.duplicate(true)
	_rail_gap_v = gap
	_rail_tile_h_v = tile_h
	_rail_seat_y = y
	_rail_seat_z = z
	_rail_total_full = total
	_rail_sum_full = 0.0
	for d0: Variant in defs:
		_rail_sum_full += float(d0[1])
	# GRADFIX14 (item 1): in strip mode the sections sit
	# CONTIGUOUS - the gaps close to zero and their span is
	# absorbed into the sections at the shipped proportions,
	# so the bar's total span, seat and height are the
	# shipped rail's exactly, with no gaps between boxes
	# because there are no boxes. The widebar NC and the
	# tileboxes NC both keep the shipped gapped row.
	var strip_mode: bool = _strip_mode()
	if strip_mode:
		var sum_w: float = 0.0
		for d2: Variant in defs:
			sum_w += float(d2[1])
		var scale: float = total / sum_w
		for d3: Variant in defs:
			d3[1] = float(d3[1]) * scale
		gap = 0.0
	if strip_mode:
		# The bar stands FIRST: the sections take its plane
		# (below), so it must exist before they seat.
		_build_rail_bar(total, tile_h, y, z)
	var x: float = -total * 0.5
	for d: Variant in defs:
		var key: String = str(d[0])
		var w: float = float(d[1])
		var q: ClickableQuad = _make_quad(_rail, "rail", key, placeholder, Vector2(w, tile_h), Vector3(x + w * 0.5, y, z))
		if key == "page_label" or (key == "wovp_refresh" and not _refresh_pickable()):
			# page_label is a readout, never a stop. REFRESH
			# builds live like every other stop (GRADFIX16
			# item 1 - see _refresh_pickable); only the NC's
			# restored gating builds it pick-dead.
			q.pick_enabled = false
		_rail_quads[key] = q
		_rail_def_w[key] = w
		_rail_last_key = key
		if strip_mode:
			# The strip's sections carry no frame (the lift
			# is the highlight) and remember their flush
			# seat + lift direction for _update_rail_lift.
			q.suppress_frame = true
			# ONE PLANE (the machined law): a section seats
			# COPLANAR with the backing bar - the bar's own
			# basis, not _make_quad's per-quad face_point.
			# Individually eye-facing sections shingle over
			# each other from any viewpoint but the eye point
			# itself, eating each other's label ink at the
			# seams (convicted on the first strip grabs: AL /
			# RECEN / XIT truncations in the desk view); one
			# flat bar tiles exactly from everywhere, and its
			# lift direction is the bar's own normal for
			# every section.
			q.transform = Transform3D(_rail_bar.transform.basis, q.position)
			_rail_base_pos[key] = q.position
			_rail_pop_dir[key] = _rail_bar.transform.basis.z.normalized()
			_rail_pop[key] = 0.0
			_rail_pop_vel[key] = 0.0
			_rail_pop_applied[key] = 0.0
			_rail_tex_lifted[key] = false
		x += w + gap


## The machined strip's ONE backing bar (GRADFIX14 item 1):
## a single quad spanning the whole rail, wearing the bar's
## resting graphite gradient, seated a hair behind the
## section faces. It is what a lifted section lifts OFF -
## the recess it leaves is bar material, never a hole - and
## it makes the one-piece read structural, not a texture
## trick: bar_state counts it, and the tileboxes NC (no
## bar, gapped tiles) fails that count by name. Not a
## ClickableQuad: it is never pickable, focusable or a stop.
func _build_rail_bar(total: float, tile_h: float, y: float, z: float) -> void:
	var grad: Gradient = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 0.55, 1.0])
	grad.colors = PackedColorArray(RoomSpecs.STRIP_GRAD_REST)
	var gtex: GradientTexture2D = GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill_from = Vector2(0.5, 0.0)
	gtex.fill_to = Vector2(0.5, 1.0)
	gtex.width = 4
	gtex.height = 256
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = gtex
	_rail_bar = MeshInstance3D.new()
	_rail_bar.name = "RailStripBar"
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(total, tile_h)
	_rail_bar.mesh = qm
	_rail_bar.material_override = mat
	_rail_bar.position = Vector3(0.0, y, z)
	_rail.add_child(_rail_bar)
	ClickableQuad.face_point(_rail_bar, EYE)
	# A hair behind the section faces, along its own normal.
	_rail_bar.position += (_rail_bar.position - EYE).normalized() * 0.006


## LOADING (item 2, Chris's ruling 2026-11-07): the
## Tournament Room's rail working set - the TOURNAMENT
## door, REFRESH, SETUP (the "desk" stop), EXIT. Every
## other section leaves the tournie strip; the library
## strip stands whole. The order is the built defs'
## relative order, which is also the focus walk's.
const TOURNIE_RAIL_KEYS: Array[String] = ["tournament", "wovp_refresh", "desk", "exit"]


## The rail sections standing in the current room, in
## seat order: the library's whole built row, or the
## tournie working set while the Tournament Room stands.
func _rail_working_keys() -> Array[String]:
	if _tournament:
		return TOURNIE_RAIL_KEYS.duplicate()
	var out: Array[String] = []
	for d: Variant in _rail_defs:
		out.append(str((d as Array)[0]))
	return out


## LOADING (item 2): seat the rail's working set for the
## room that stands, from the built defs. A working
## section keeps its STANDING width (in strip mode, its
## strip-scaled width from the full row's own scale - so
## its cached face, rendered at that aspect, is exact),
## the working sections sit contiguous and centred, and
## the backing bar shrinks to their span. A section
## outside the set is invisible and unpickable - which is
## also its admission ticket out of every focus walk,
## since the walks, the anchors and _refresh_focusables
## all admit stops live by visibility + pick state.
## Press behaviour, the strip's lift and BACK are
## untouched: this is furniture placement only, run from
## _rebuild_wall's tail on every view change.
func _layout_rail() -> void:
	if _rail_quads.is_empty() or _rail_defs.is_empty():
		return
	var working: Array[String] = _rail_working_keys()
	var strip: bool = _strip_mode()
	var gap: float = 0.0 if strip else _rail_gap_v
	var scale: float = 1.0
	if strip and _rail_sum_full > 0.0:
		scale = _rail_total_full / _rail_sum_full
	var widths: Dictionary = {}
	var total: float = 0.0
	for d: Variant in _rail_defs:
		var key: String = str((d as Array)[0])
		if not working.has(key):
			continue
		var w: float = float((d as Array)[1]) * scale
		widths[key] = w
		total += w + gap
	total -= gap
	if _rail_bar != null:
		(_rail_bar.mesh as QuadMesh).size = Vector2(total, _rail_tile_h_v)
	var x: float = -total * 0.5
	for d2: Variant in _rail_defs:
		var key2: String = str((d2 as Array)[0])
		var q: ClickableQuad = _rail_quads.get(key2) as ClickableQuad
		if q == null:
			continue
		if not working.has(key2):
			q.visible = false
			q.pick_enabled = false
			continue
		var w2: float = float(widths[key2])
		q.visible = true
		if strip:
			# One plane (the machined law), in the lift
			# loop's own terms: the seat IS the base pos,
			# and the standing pop offset rides on it, so
			# _update_rail_lift's position writes agree
			# with the seat from the first frame.
			_rail_base_pos[key2] = Vector3(x + w2 * 0.5, _rail_seat_y, _rail_seat_z)
			q.transform = Transform3D(_rail_bar.transform.basis, _rail_base_pos[key2] as Vector3)
			q.position = (_rail_base_pos[key2] as Vector3) + (_rail_pop_dir[key2] as Vector3) * (RAIL_STRIP_LIFT * float(_rail_pop_applied.get(key2, 0.0)))
		else:
			q.position = Vector3(x + w2 * 0.5, _rail_seat_y, _rail_seat_z)
		q.pick_enabled = key2 != "page_label"
		x += w2 + gap
	# REFRESH keeps its standing pick rule (GRADFIX16
	# item 1) in whichever room stands.
	var refresh_q: ClickableQuad = _rail_quads.get("wovp_refresh") as ClickableQuad
	if refresh_q != null and working.has("wovp_refresh"):
		refresh_q.pick_enabled = _refresh_pickable()


## True while the rail stands as the machined strip
## (GRADFIX14 item 1): the shipped build, minus the two
## wholesale-restore NCs (the pre-Console widebar and this
## item's own tileboxes).
func _strip_mode() -> bool:
	return debug_gf14_nc != "tileboxes" and not _console_wide()


func _make_quad(parent: Node3D, action: String, payload: String, tex: Texture2D, size: Vector2, pos: Vector3) -> ClickableQuad:
	var q: ClickableQuad = ClickableQuad.new()
	q.setup(action, payload, tex, size)
	q.position = pos
	parent.add_child(q)
	ClickableQuad.face_point(q, EYE)
	return q


## How many games in the library are new right now,
## counted over the scanner's full set (GRADFIX11: net or
## no net - a standing letter net narrows the wall, never
## this count).
func _new_count() -> int:
	var new_now: int = int(Time.get_unix_time_from_system())
	var n: int = 0
	for g: GameEntry in _scanner.games:
		if g.is_new(new_now):
			n += 1
	return n


## READOUT (Ruling 1): the numbers line - the only part
## of the old banner that still stands every frame, in
## its new home above the bar, small. Filter-type and
## sort-type text is DELETED outright (the strip's own
## highlight already shows which filter/sort stands; the
## line never repeats it). What rides here is
## information, not dressing: the library's files/games
## counts, the NEW filter's membership count, a standing
## letter-net note; in the tournie room, the live
## challenge count and the updated stamp (freshness is
## information). Under the filtertext NC the numbers
## never stand - they are back on the plate with the
## rest of the restored line.
func _numbers_line() -> String:
	if debug_readout_nc == "filtertext":
		return ""
	if _tournament:
		if _wovp_challenges.is_empty():
			return ""
		var tline: String = "%d live challenges" % _wovp_challenges.size()
		if _wovp_fetched_at > 0:
			tline += " - updated " + WovpTime.format_stamp(_wovp_fetched_at)
		return tline
	var line: String = "%d files - %d games" % [
		_scanner.total_files, _scanner.games.size()]
	if _filter == "new":
		line += " - %d new" % _new_count()
	if _letter_net == "THE":
		line += " - THE tables"
	elif _letter_net == "#":
		line += " - number/symbol titles"
	return line


## READOUT: the low plate's line after the split. In the
## library it carries ONLY transient status - the
## empty-filter guard's explanation (_filter_note) and
## any launch status (_status_note) - and stands EMPTY
## otherwise. In the tournie room it carries the warning
## line whenever a warning state applies; the routine
## state's controls line is seated by _refresh_banner
## itself (it also drives the plate's grown layout).
func _plate_line() -> String:
	if debug_readout_nc == "filtertext":
		return _banner_line()
	if _tournament:
		return _tournament_warning_line()
	if _db_warning_active:
		return DB_WARNING_TEXT ## FIX114: the standing database warning takes the library plate alone, like a tournie warning takes its plate
	var line: String = ""
	if _filter_note != "":
		line = _filter_note
	if _status_note != "":
		line += (" - " if line != "" else "") + _status_note
	return line


## The banner's one line, pre-READOUT whole: library
## summary (counts, filter, sort), the empty-filter
## guard's explanation when it fired, and any transient
## launch status. Kept only as the
## PVLDS_READOUT_NC=filtertext seam's restored line -
## _plate_line/_numbers_line are the standing split.
func _banner_line() -> String:
	if _tournament:
		return _tournament_banner_line()
	var line: String = "%d files - %d games - filter %s - sort %s" % [
		_scanner.total_files, _scanner.games.size(),
		str(FILTER_LABELS[_filter]), str(SORT_LABELS[_sort])]
	if _filter == "new":
		line += " - %d new" % _new_count()
	if _letter_net == "THE":
		line += " - THE tables"
	elif _letter_net == "#":
		line += " - number/symbol titles"
	if _filter_note != "":
		line += " - " + _filter_note
	if _status_note != "":
		line += " - " + _status_note
	return line


## The status line's refresh: a text set, not a render - the
## plate + Label3D carry it now (see _build_status_line), so
## a banner change costs nothing and never enters the face
## caches. READOUT split the refresh into its two homes:
## the numbers above the bar (_numbers_line) and the
## plate's own line (_plate_line), plus the tournie
## routine state's controls line, which is seated here
## because it also drives the plate's grown layout.
func _refresh_banner() -> void:
	if _status_label == null or _scanner == null:
		return
	var nline: String = _numbers_line()
	if nline != _numbers_text:
		_numbers_text = nline
		if _numbers_label != null:
			_numbers_label.text = nline
	if _numbers_label != null:
		_numbers_label.visible = nline != ""
	# AUTOFIND: the update segment rides the numbers line -
	# reseated whenever the line is refreshed.
	_seat_update_segment()
	# The tournie routine state: no warning stands, so
	# the freed plate carries this screen's contextual
	# controls - the Y headline unmissable, A - PLAY on
	# the small second line. Warnings outrank it always:
	# any warning line at all and the hint does not stand.
	var routine: bool = _tournament and debug_readout_nc != "nohint" \
		and debug_readout_nc != "filtertext" and _tournament_warning_line() == ""
	var new_line: String = "Y - SUBMIT A SCORE" if routine else _plate_line()
	if new_line != _status_text:
		# OPTIMIZE standing-cost cut: the status label's text
		# is re-assigned only when the line actually changes
		# (a Label3D text set re-shapes the label; the banner
		# refresh runs on every fill and centre change).
		_status_text = new_line
		_sc_label_reassign += 1 ## OPTIMIZE standing-cost audit (observation only)
		_status_label.text = _status_text
	_apply_plate_layout(routine)


## READOUT (Ruling 2): the plate's two layouts. SHIPPED:
## the plate as it has always stood (1.95 x 0.088 at
## y 0.09, one centred line at font 26). GROWN (tournie
## routine state only): the plate grows 0.05 taller with
## its BOTTOM edge pinned - centre y 0.09 -> 0.115, top
## edge at ~39.4 degrees of depression from the eye
## against the shipped plate's ~40 - so no label sight
## line is eaten; the headline takes the upper seat at
## font 30 and the second line (A - PLAY) stands under
## it. Every other state (library, any tournie warning)
## stands at the shipped layout. Idempotent: a layout
## re-apply costs nothing.
func _apply_plate_layout(grown: bool) -> void:
	if _status_plate == null or grown == _plate_grown:
		return
	_plate_grown = grown
	var wide: bool = _console_wide()
	var base_size: Vector2 = Vector2(2.3, 0.11) if wide else Vector2(1.95, 0.088)
	if grown:
		(_status_plate.mesh as QuadMesh).size = base_size + Vector2(0.0, 0.05)
		_status_plate.position = Vector3(0.0, 0.115, -1.30)
		_status_label.position = Vector3(0.0, 0.141, -1.288)
		_status_label.font_size = 30
		if _controls_label != null:
			_controls_label.position = Vector3(0.0, 0.078, -1.288)
			_controls_label.visible = true
	else:
		(_status_plate.mesh as QuadMesh).size = base_size
		_status_plate.position = Vector3(0.0, 0.09, -1.30)
		_status_label.position = Vector3(0.0, 0.09, -1.288)
		_status_label.font_size = 30 if wide else 26
		if _controls_label != null:
			_controls_label.visible = false


## A rail stop's [label, accent] under the room's current
## state - the one place that knows what each button says.
func _rail_label_accent(key: String) -> Array:
	var label: String = ""
	var accent: bool = false
	if key.begins_with("filter:"):
		var f: String = key.trim_prefix("filter:")
		label = str(FILTER_LABELS[f])
		accent = f == _filter and not _tournament
	elif key == "sort":
		label = "SORT: " + str(SORT_LABELS[_sort])
	elif key == "tournament":
		label = "TOURNAMENT"
		accent = _tournament
	elif key == "wovp_refresh":
		label = "REFRESH"
	elif key == "page_label":
		label = "%d / %d" % [_page + 1, page_count()]
	elif key == "desk":
		label = "SETUP"
	elif key == "exit":
		label = "EXIT"
	return [label, accent]


func _rail_cache_key(label: String, accent: bool) -> String:
	return label + ("|a" if accent else "|p")


## A strip section face's cache key (GRADFIX14 item 1): the
## label, its accent state and its lift state - both lift
## variants of every standing label render once and cache,
## so a focus move never waits on a render.
func _rail_strip_cache_key(label: String, accent: bool, lifted: bool) -> String:
	return label + "|s" + ("a" if accent else "p") + ("l" if lifted else "r")


## Dress ONE rail section from the strip cache (GRADFIX14
## item 1): the face it wears follows its lift state
## (_rail_tex_lifted, driven by the lift spring's half-rise)
## as well as its label/accent. Change-guarded: a section
## already wearing the right face is untouched.
func _apply_rail_texture_for(key: String) -> void:
	var quad: ClickableQuad = _rail_quads.get(key) as ClickableQuad
	if quad == null:
		return
	var la: Array = _rail_label_accent(key)
	var lifted: bool = bool(_rail_tex_lifted.get(key, false))
	var ck: String = _rail_strip_cache_key(str(la[0]), bool(la[1]), lifted)
	if str(_rail_applied_key.get(key, "")) == ck:
		return
	if _rail_tex_cache.has(ck):
		quad.set_texture(_rail_tex_cache[ck] as Texture2D)
		_rail_applied_key[key] = ck


## Dress every rail quad from the texture cache, in this call -
## no awaits. A cache hit is the button's real rendered face,
## so the rail is fully dressed in the rebuild's own frame. A
## miss keeps whatever face the quad already wears (the
## standing rail never falls back to the placeholder again)
## until the async fill renders that label - once, ever.
func _apply_rail_textures() -> void:
	if _strip_mode():
		for k2: Variant in _rail_quads.keys():
			_apply_rail_texture_for(str(k2))
		return
	for k: Variant in _rail_quads.keys():
		var la: Array = _rail_label_accent(str(k))
		var ck: String = _rail_cache_key(str(la[0]), bool(la[1]))
		if _rail_tex_cache.has(ck):
			var quad: ClickableQuad = _rail_quads[k] as ClickableQuad
			if quad != null:
				quad.set_texture(_rail_tex_cache[ck] as Texture2D)


## The strip's laid-out slots, in the ONE order
## (LetterIndex.slot_keys): A-Z, then THE, then "#" at the
## row's right end when the library holds a non-letter
## title. Layout, walk, focusables and greying all read
## this list - see LetterIndex.slot_keys for the history.
func _strip_slot_keys() -> Array[String]:
	return LetterIndex.slot_keys(_strip_has_number)


## Build every slot once (the "#" slot included - _refresh_
## strip decides whether it is laid out). Creation order is
## not layout order; _refresh_strip positions the row.
func _build_strip(placeholder: Texture2D) -> void:
	var provisional: Vector3 = Vector3(0.0, STRIP_Y, STRIP_Z)
	for i: int in range(26):
		var letter: String = String.chr(65 + i)
		_strip_quads[letter] = _make_quad(_rail, "letter", letter, placeholder, _strip_letter_size(), provisional)
	_strip_quads["THE"] = _make_quad(_rail, "letter", "THE", placeholder, _strip_slot_size("THE"), provisional)
	_strip_quads["#"] = _make_quad(_rail, "letter", "#", placeholder, _strip_letter_size(), provisional)


## The strip's per-rebuild truth, from the two presence reads
## (see LetterIndex.presence_over): across the whole library,
## whether the "#" slot exists at all; across the current
## filter's collection, which slots light up. Laid-out slots
## are centered as one row under the rail; a slot that is not
## laid out is invisible and unpickable. Pick states land
## here too - a greyed slot is never a stop, for the pointer
## or for focus.
func _refresh_strip() -> void:
	var lib_presence: Dictionary = {}
	var presence: Dictionary = {}
	var colour_presence: Dictionary = {}
	if _scanner != null:
		lib_presence = LetterIndex.presence_over(_scanner.games)
		# NEXTROUND (item 1): presence over the CURRENT
		# filter's collection, taken fresh at every refresh
		# (every rebuild follows a filter press, a library
		# adoption, a favourite-driven rebuild or a net
		# change, so the strip's truth is the standing
		# filter's by construction). This read drives the
		# slots' PICK state and layout, always fresh.
		presence = LetterIndex.presence_over(_collect_filtered())
		# The COLOUR encoding's read is the same presence -
		# except under the PVLDS_STRIP_NC=stale seam, which
		# freezes the colour read at the first refresh after
		# the library landed (the pick state above never
		# freezes: the seam restores stale COLOURS, the
		# field symptom, not a broken strip).
		if debug_strip_nc == "stale" and _strip_frozen_valid:
			colour_presence = _strip_frozen_presence
		else:
			colour_presence = presence
			if debug_strip_nc == "stale":
				_strip_frozen_presence = colour_presence
				_strip_frozen_valid = true
	_strip_presence_now = colour_presence
	_strip_has_number = lib_presence.has("#")
	var keys: Array[String] = _strip_slot_keys()
	var total: float = 0.0
	for key: String in keys:
		total += _strip_slot_size(key).x + _strip_gap()
	total -= _strip_gap()
	# The row is positioned BY THE ONE LIST (keys): the x
	# cursor advances in slot_keys order, so the drawn
	# sequence is the list's sequence by construction - it
	# can never again drift from the walk's order the way
	# the build-order iteration let it (the strip-order
	# fix: _build_strip creates "#" last, and positioning
	# in creation order drew it last while slot_keys
	# claimed it led). A quad the list does not carry is
	# not laid out at all.
	var x: float = -total * 0.5
	for key: String in keys:
		var q: ClickableQuad = _strip_quads.get(key) as ClickableQuad
		if q == null:
			continue
		var w: float = _strip_slot_size(key).x
		q.visible = true
		q.position = Vector3(x + w * 0.5, STRIP_Y, STRIP_Z)
		# The row re-centers whenever the "#" slot joins or
		# leaves, so a slot's facing follows its laid-out
		# position, not the position it was built at.
		ClickableQuad.face_point(q, EYE)
		x += w + _strip_gap()
		q.pick_enabled = presence.has(key)
		q.set_content_alpha(1.0)
	for key: String in _strip_quads.keys():
		if not keys.has(key):
			var hq: ClickableQuad = _strip_quads[key] as ClickableQuad
			if hq != null:
				hq.visible = false
				hq.pick_enabled = false
	_apply_strip_textures(colour_presence)


func _strip_slot_size(key: String) -> Vector2:
	if key == "THE":
		return STRIP_THE_SIZE_WIDE if _console_wide() else STRIP_THE_SIZE
	return _strip_letter_size()


## The Console bar's live seam (GRADFIX5): the widebar NC
## restores the pre-Console furniture's measurements
## wholesale - rail widths, gaps, strip pads, status plate.
func _console_wide() -> bool:
	return OS.get_environment("PVLDS_GRADFIX5_NC") == "widebar"


func _strip_letter_size() -> Vector2:
	return STRIP_LETTER_SIZE_WIDE if _console_wide() else STRIP_LETTER_SIZE


func _strip_gap() -> float:
	return STRIP_GAP_WIDE if _console_wide() else STRIP_GAP


## A slot's [label, state] under the current view: the label
## is the key itself; the state is "dim" for a slot with no
## games in the filter's set, "accent" for the net slot whose
## view is standing, "plain" otherwise.
func _strip_label_state(key: String, presence: Dictionary) -> Array:
	var state: String = "plain"
	if not presence.has(key):
		state = "dim"
	elif key == _letter_net:
		state = "accent"
	return [key, state]


## Dress every laid-out slot from the texture cache, in this
## call (the rail's discipline): a hit is the slot's real
## face in the rebuild's own frame; a miss keeps the face it
## already wears until _fill_wall_textures renders that
## label+state once, ever.
func _apply_strip_textures(presence: Dictionary) -> void:
	for key: String in _strip_slot_keys():
		var quad: ClickableQuad = _strip_quads.get(key) as ClickableQuad
		if quad == null:
			continue
		var ls: Array = _strip_label_state(key, presence)
		var ck: String = str(ls[0]) + "|" + str(ls[1])
		if _strip_tex_cache.has(ck):
			var want_tex: Texture2D = _strip_tex_cache[ck] as Texture2D
			if quad.current_texture() != want_tex:
				# OPTIMIZE standing-cost cut: a slot already
				# wearing its face is not re-assigned it (the
				# dress ran on every rebuild, same texture).
				_sc_label_reassign += 1 ## OPTIMIZE standing-cost audit (observation only)
				quad.set_texture(want_tex)
			if quad.current_texture() == want_tex:
				_strip_worn_state[key] = str(ls[1]) ## NEXTROUND (item 1): the worn-state record (see _strip_worn_state) - recorded on the wear, not the assignment, so a slot already wearing its face still testifies


## A strip pick: the jump itself. An ordinary letter files
## the wall to title sort (quietly - the banner's sort line
## says NAME after) and lands on the letter's first page.
## A net slot (THE / #) raises the net view instead: page
## one of exactly its games. Picking a letter from inside a
## net exits the net at that letter - the games were never
## moved, only viewed. RECENTS drops to ALL on any pick: a
## recency list's order is its meaning, and a letter index
## over it would be a lie - the jump leaves the list for the
## library, the way picking a filter leaves a sort. Greyed
## slots are not pickable and never reach here; the
## no-such-letter landing below is defensive only.
##
## THE FOCUS LAW for letter picks (INTENT, Chris's ruling
## 2026-11-09, the player's word this round's brief carries):
## a letter pick is a deliberate commitment - "in this case
## you've clicked the letter with intent" - so after ANY pick
## from the letter row (A-Z, THE, #, and a net-exit pick made
## from the letter row) focus LANDS ON THE WALL, on the card
## the wall centres on for that pick. Go down to the letters,
## hit T, and you're standing on the T games - focus on the
## wall, card lit, no tap-tap-tap climb. Power follows focus,
## so the landed card powers on. This REVERSES the 2026-10-27
## law ("picks move the wall, never the focus", commit
## 0370411) for letter picks only. The old law is NARROWED,
## not deleted: it still governs browsing (the drum's centre
## and the focus stay independent while walking and paging
## the wall) and strip presses (the filter/sort/pager family
## keep focus on the pressed stop - the pager law stands
## untouched). Only the letter row's picks changed landing.
func _jump_to_letter(key: String) -> void:
	_failed_game_id = ""
	_status_note = ""
	_exit_tournament() ## a letter pick files the LIBRARY - it leaves the Tournament Room like any library view change
	if _filter == "recents":
		_filter = "all"
	_sort = "name"
	if key == "THE" or key == "#":
		_letter_net = key
		_page = 0
		_centre_index = 0
		_recompute_visible()
		_rebuild_wall()
		_persist_view()
		_land_after_letter_pick(key, _panels[_centre_index] if _centre_index >= 0 and _centre_index < _panels.size() else null)
		return
	_letter_net = ""
	_recompute_visible()
	var idx: int = -1
	for i: int in range(_visible_games.size()):
		if LetterIndex.letter_of(_visible_games[i].title) == key:
			idx = i
			break
	if idx < 0:
		_rebuild_wall()
		_persist_view()
		_land_after_letter_pick(key, null)
		return
	# The drum swings to the letter's first game (the letter
	# round's whole point: position the shelf at the letter);
	# focus lands on that card (the INTENT law above). The
	# rebuild stands because the pick forces the name sort -
	# if the standing sort was another, the shelf's order
	# itself changed and the cards must re-seat.
	_rebuild_wall()
	_set_centre(idx)
	_persist_view()
	_land_after_letter_pick(key, _panels[idx] if idx < _panels.size() else null)


## The letter pick's focus landing - the one place the
## INTENT law above is decided. Focus takes the WALL: the
## card the wall centres on for this pick, which the caller
## passes (an ordinary letter's first game; a net's centred
## first card - read AFTER the rebuild, so the empty-net
## fallback's list is what stands when the net came up
## empty). When no target stands (the defensive no-such-
## letter path), the landing falls back to the wall's
## standing centred card - focus never lands on nothing.
## The NC value "letterland" restores the 2026-10-27
## stay-on-the-pressed-slot landing (the narrowed old law,
## whole) for the harness, so the smoke's INTENT legs fail
## by name against it.
func _land_after_letter_pick(key: String, target_panel: ClickableQuad) -> void:
	if debug_focus_nc == "letterland":
		var sq_nc: ClickableQuad = _strip_quads.get(key) as ClickableQuad
		if sq_nc != null and _focusables.has(sq_nc):
			_set_focused(sq_nc)
		return
	if target_panel != null and _focusables.has(target_panel):
		_set_focused(target_panel)
		return
	_land_on_wall_card()


## The panel face cache's LRU read: a hit returns
## [Texture2D, art_aspect, art_path] and renews the entry's
## place. The art path rides along as the entry's provenance
## (which art file the texture was composed from; "" for a
## styled card) - the readers that only ever used [0]/[1]
## are untouched. Under the debug_opt_nc="nocache" seam the
## cache never serves: every issue re-renders, so the
## facecache smoke's swap and counters legs fail by name.
func _face_cache_get(key: String) -> Array:
	if debug_opt_nc == "nocache":
		return [] ## NC seam (PVLDS_OPT_NC=nocache): the cache is disabled
	if not _face_tex_cache.has(key):
		return []
	_face_cache_order.erase(key)
	_face_cache_order.push_back(key)
	return _face_tex_cache[key] as Array


## PHANTOMFIX Layer 1 - the provenance law: a cache entry
## serves a key only when the art path recorded at its put
## (entry[2]) IS the key's art path. A styled fallback put
## under an art key by a failed art attempt (a failed
## capture, a failed decode) carries "" there, so it can
## never serve the art key again - the fill falls through
## to a genuine render, and the heal's retry can cure the
## face instead of restamping the fallback forever. The
## NC seam restores provenance-blind serving.
func _face_cache_serves(entry: Array, art_path: String) -> bool:
	if debug_phantom_nc == "phantom":
		return true ## NC seam (PVLDS_PHANTOM_NC=phantom): pre-fix blind serving
	return entry.size() >= 3 and str(entry[2]) == art_path


## The panel face cache's LRU write: past FACE_CACHE_MAX
## the oldest faces are dropped (their games simply
## re-render on a later visit - a miss is a cost, never a
## wrong face, because the key carries the game's art path,
## favorite flag and PuP flag (GRADFIX6 item 5: a face
## rendered before the db match lands must not serve forever
## without its PuP badge), and a fresh library clears the
## cache). FACECACHE: this LRU cap drop is now the ONLY
## distance-blind eviction the cache knows - the OPTIMIZE
## round's settle-time margin pass (drop whatever stands
## outside the window +/- EVICT_MARGIN_COLS columns, and
## clear its panel's stamp with it) is deleted: leaving the
## window is not an eviction offence any more, so a face
## the player scrolls away from and back to is still here.
func _face_cache_put(key: String, tex: Texture2D, aspect: float, art_path: String = "") -> void:
	_face_tex_cache[key] = [tex, aspect, art_path]
	_face_cache_order.erase(key)
	_face_cache_order.push_back(key)
	var nb_guard: int = 0
	while _face_cache_order.size() > FACE_CACHE_MAX:
		var old: String = str(_face_cache_order[0])
		var old_ent: Array = _face_tex_cache.get(old, []) as Array
		var old_tex: Texture2D = (old_ent[0] as Texture2D) if not old_ent.is_empty() else null
		if old_tex != null and _nb_tex_bound_visible(old_tex):
			# NEVERBLANK (the fix): skip-and-mark - the LRU
			# entry's texture is bound to a visible panel,
			# so it rotates to the back of the line instead
			# of dropping; cap pressure is absorbed by
			# unbound entries only. If every over-cap entry
			# is bound, the cache rides over the cap until
			# one unbinds (the guard ends the rotation).
			_face_cache_order.pop_front()
			_face_cache_order.push_back(old)
			_nb_evict_deferred_count += 1
			_nb_sync_footer()
			_telemetry_record("evict_deferred", {
				"key": old, "via": "cap",
				"roll_dir": _roll_dir, "swing": _swing_active,
			})
			nb_guard += 1
			if nb_guard > _face_cache_order.size():
				break
			continue
		_face_cache_order.pop_front()
		if not old_ent.is_empty():
			_nb_note_evict(old, old_tex, "cap") ## NEVERBLANK instrument
		_face_tex_cache.erase(old)
		_evicted_total += 1 ## a cap drop is an eviction (the only kind left)
	_fc_sync_footer()


## Drop one cached face (the panel heal's art retry: the
## styled card cached under an art key must not re-serve
## itself when the heal asks for the art render again).
func _face_cache_evict(key: String) -> void:
	var fent: Array = _face_tex_cache.get(key, []) as Array
	if not fent.is_empty():
		var ftex: Texture2D = fent[0] as Texture2D
		if ftex != null and _nb_tex_bound_visible(ftex):
			# NEVERBLANK (the fix): the entry's texture is
			# bound to a visible panel, so the eviction is
			# DEFERRED - the entry stays. The heal's retry
			# render replaces it under this key when it
			# lands, and the deferred entry cannot re-serve
			# itself meanwhile (the fill's cache branch
			# refuses a stale-aspect art entry); cap
			# pressure reaches it once it is unbound.
			_nb_evict_deferred_count += 1
			_nb_sync_footer()
			_telemetry_record("evict_deferred", {
				"key": key, "via": "force",
				"roll_dir": _roll_dir, "swing": _swing_active,
			})
			return
		_nb_note_evict(key, ftex, "force") ## NEVERBLANK instrument
	_face_tex_cache.erase(key)
	_face_cache_order.erase(key)


## FACECACHE account: one composed render served for a
## game under a face key. A render whose game already
## rendered under the SAME key this session is an
## eviction-forced re-render (its entry was dropped under
## cap pressure, or the heal force-evicted the key for its
## retry) - counted apart, because that is the number the
## retention law exists to hold down.
func _fc_note_render(game_id: String, fkey: String) -> void:
	_fc_renders += 1
	_fc_renders_per_game[game_id] = int(_fc_renders_per_game.get(game_id, 0)) + 1
	if str(_fc_last_render_key.get(game_id, "")) == fkey:
		_fc_rerenders_eviction += 1
	_fc_last_render_key[game_id] = fkey
	_fc_sync_footer()


## FACECACHE account: one fill served from the cache.
func _fc_note_swap() -> void:
	_fc_swaps += 1
	_fc_sync_footer()


## The composed-face cache's session account, for the
## smokes and the telemetry footer: how many games ever
## rendered, how many renders and swaps were served, how
## many renders were eviction-forced re-renders, and the
## worst per-game render count (the field log's ~4x, the
## number this round exists to bring to ~1 per state).
func face_cache_stats() -> Dictionary:
	var worst: int = 0
	for gid: Variant in _fc_renders_per_game.keys():
		worst = maxi(worst, int(_fc_renders_per_game[gid]))
	return {
		"unique_games": _fc_renders_per_game.size(),
		"renders": _fc_renders,
		"swaps": _fc_swaps,
		"rerenders_after_eviction": _fc_rerenders_eviction,
		"max_renders_one_game": worst,
		"renders_per_game": _fc_renders_per_game.duplicate(),
	}


## The game ids whose composed faces are resident in the
## cache right now (the facecache smoke's pass-2 baseline:
## a resident game must never read missing mid-chain, and
## must never re-render - only cap-evicted games may).
func face_cache_resident_games() -> Array[String]:
	var out: Array[String] = []
	for key: String in _face_tex_cache.keys():
		var gid: String = key.split("|")[0]
		if not out.has(gid):
			out.append(gid)
	return out


## Push the cache account into the telemetry footer's
## extra fields (called on every counter change - a small
## dictionary write, never on a frame path of its own).
func _fc_sync_footer() -> void:
	if not _scroll_telemetry_started:
		return
	_scroll_telemetry.set_footer_extra({
		"facecache_unique_games": _fc_renders_per_game.size(),
		"facecache_renders": _fc_renders,
		"facecache_swaps": _fc_swaps,
		"facecache_rerenders_after_eviction": _fc_rerenders_eviction,
		"facecache_evicted_total": _evicted_total,
	})
	_nb_sync_footer()


## NEVERBLANK: the session's never-blank account, merged
## into the telemetry footer beside the face cache's (the
## proof reads the law's counters from the log's own
## footer: face_clear attempts must read 0).
func _nb_sync_footer() -> void:
	if not _scroll_telemetry_started:
		return
	_scroll_telemetry.set_footer_extra({
		"neverblank_face_clear_attempts": _nb_face_clear_count,
		"neverblank_evict_bound": _nb_evict_bound_count,
		"neverblank_evict_deferred": _nb_evict_deferred_count,
		"neverblank_enqueue_swaps": _nb_enqueue_swaps,
	})


## The assignment probe (installed on ClickableQuad in
## setup): fires on every set_texture in the room. Only
## one transition is the law's business - an EMPTY-LIKE
## incoming texture (null, or not a real face by the
## standing _tex_is_real measure: the 4x4 placeholder,
## clear and fallback solids) over a REAL standing face,
## on a CARD panel. Everything else returns in two size
## checks. Convictions count + record; the shipped law is
## that the count stays 0.
func _nb_on_texture_assign(quad: ClickableQuad, old_tex: Texture2D, new_tex: Texture2D) -> void:
	if quad == null or not _tex_is_real(old_tex) or _tex_is_real(new_tex):
		return
	# FIX140: the conviction is about THIS quad - the game's
	# card entry convicts only when the assigning quad is the
	# card panel itself (a double-duty game's board quad
	# shares the payload but is not the card).
	# FIX141: the entry is found BY that identity - a game
	# can hold a card entry per seat now, so no keyed fetch
	# names the assigning quad's own entry; the scan over
	# card entries for the one whose root IS this quad is
	# the conviction's exact shape.
	var entry: Dictionary = {}
	for key: Variant in _panel_pool.keys():
		var cand: Dictionary = _panel_pool[key] as Dictionary
		if str(cand.get("mode", "")) == "card" and (cand.get("root") as ClickableQuad) == quad:
			entry = cand
			break
	if entry.is_empty():
		return
	_nb_face_clear_count += 1
	_nb_sync_footer()
	var idx: int = _panels.find(quad)
	_telemetry_record("face_clear", {
		"game": quad.payload,
		"col": _grid_coord(idx).x if idx >= 0 else -1,
		"old_size": "%dx%d" % [old_tex.get_width(), old_tex.get_height()],
		"new_size": "null" if new_tex == null else "%dx%d" % [new_tex.get_width(), new_tex.get_height()],
		"roll_dir": _roll_dir, "swing": _swing_active,
	})


## Whether a composed face texture is bound to a panel
## the drawn window currently shows. A bound texture may
## not be dropped by the cache: the panel keeps wearing
## it, and dropping the cache's reference under it is
## exactly the eviction the instrument watches.
func _nb_tex_bound_visible(tex: Texture2D) -> bool:
	if tex == null:
		return false
	for qv: Variant in _panels:
		var q: ClickableQuad = qv as ClickableQuad
		if q != null and q.visible and q.current_texture() == tex:
			return true
	return false


## An eviction is about to drop a key: if its texture is
## bound to a visible panel, that is the instrument's
## second conviction - count it and put it in the log.
func _nb_note_evict(key: String, tex: Texture2D, via: String) -> void:
	if tex == null or not _nb_tex_bound_visible(tex):
		return
	_nb_evict_bound_count += 1
	_nb_sync_footer()
	_telemetry_record("evict_bound", {
		"key": key, "via": via,
		"roll_dir": _roll_dir, "swing": _swing_active,
	})


## The session's never-blank account for the smokes (the
## footer carries the same numbers for the field log).
func neverblank_counts() -> Dictionary:
	return {
		"face_clear": _nb_face_clear_count,
		"evict_bound": _nb_evict_bound_count,
		"evict_deferred": _nb_evict_deferred_count,
		"enqueue_swaps": _nb_enqueue_swaps,
	}


## NEVERBLANK: the one door every card-face bind walks
## through. Production binds the replacement directly -
## the panel's standing texture holds until this call, and
## this call replaces it in the same operation; there is
## no frame in which the panel wears nothing. The
## clearfirst NC restores the pre-law shape on the swap
## seam only: the dark placeholder binds first and the
## real face lands a few frames later (the pending list
## below, drained in _process), so the chain census's
## black-pane legs fail by name.
func _nb_bind_face(quad: ClickableQuad, tex: Texture2D, seam: String) -> void:
	if debug_nb_nc == "clearfirst" and seam == "swap":
		quad.set_texture(_placeholder_tex)
		_nb_nc_pending.append([quad, tex, 12])
		return
	quad.set_texture(tex)


## Bind one cache-hit face at ENQUEUE time - synchronously,
## in the centre change's own call stack, before the art
## pipeline's pass starts. Mirrors the fill tail's duties
## for a served face: the stamp, the nameplate law, the
## power-on debts, the plate re-derivation. (The Launch
## plinth is not dressed here: a cache hit implies a fill
## tail already ran for this game and dressed it.)
func _nb_apply_swap(idx: int, fkey: String, hit: Array) -> void:
	var game: GameEntry = _visible_games[idx]
	var quad: ClickableQuad = _panels[idx]
	var tex: Texture2D = hit[0] as Texture2D
	var aspect: float = float(hit[1]) if hit.size() >= 2 else 0.0
	var from_art: bool = aspect > 0.0
	_sc_face_assigns += 1 ## OPTIMIZE standing-cost audit (observation only)
	if quad.current_texture() == tex and debug_nb_nc != "clearfirst":
		_sc_noop_face_swaps += 1 ## the heal erased the stamp, not the dress: counted, skipped
	else:
		_nb_bind_face(quad, tex, "swap")
	_panel_face_key[game.game_id] = fkey
	_stamp_face_bound(idx, fkey) ## FIX141: this panel wears it now
	if idx < _panel_plates.size() and _panel_plates[idx] != null:
		_panel_plates[idx].visible = from_art
		_panel_labels[idx].visible = from_art
		if idx == _flip_idx and _flip_t >= 0.5:
			_apply_flip_side(idx, true)
	if quad == _power_missed:
		_power_missed = null
		if _power_candidate == quad:
			_power_candidate_t = POWER_SETTLE_SEC
	if quad == _power_panel:
		_restore_power("face_arrived")
	_panel_art_aspect[idx] = aspect
	_rederive_card_plate(idx, game)
	# FIX162: a cache-hit bind dresses the shader exactly as
	# a fresh fill does (badges + mark + rest) — the swap is
	# a uniform/texture bind, legal during travel.
	_bind_card_rest(idx, game, quad)
	_apply_card_face_state(idx, game)
	if _panel_pop[idx] > 0.0:
		_panel_pop_applied[idx] = -1.0
		_pop_awake = true
	_note_swap(_swing_active or page_slide_active())
	_fc_note_swap()
	_nb_enqueue_swaps += 1
	_nb_sync_footer()
	_art_event("apply", {
		"game": game.game_id, "path": _face_path_memoized(game), "col": _grid_coord(idx).x,
		"shot_origin": game.shot_origin() if game.is_shot_path(_face_path_memoized(game)) else "",
		"centre_col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1,
		"roll_dir": _roll_dir, "swing": _swing_active,
		"cost_ms": 0.0, "branch": "facecache", "load_ms": 0.0, "render_ms": 0.0,
		"cache": "hit", "via": "enqueue",
	})


## Whether the enqueue may serve this face from the cache
## right now - the fill's own gates, read through the
## pipeline memo: not a tournament state panel, not the
## blackface NC's target, a cache entry exists, and the
## entry is not a styled render cached under an art key
## (the poison the heal exists to retry).
func _nb_try_enqueue_swap(idx: int) -> bool:
	if idx < 0 or idx >= _visible_games.size() or idx >= _panels.size():
		return false
	if _tourn_board_panel_idx(idx):
		return false
	var game: GameEntry = _visible_games[idx]
	if _blackface_nc(game):
		return false
	var fkey: String = _face_key_for_memo(idx)
	var hit: Array = _face_cache_get(fkey)
	if hit.is_empty():
		return false
	# PHANTOMFIX Layer 1: the swap may bind only an entry
	# whose provenance is this key's art path - the old
	# aspect proxy (a memoized art path with a zero-aspect
	# entry) let a styled fallback cached under the art key
	# through whenever the memo had already been corrected.
	var key_parts: PackedStringArray = fkey.split("|")
	var key_art: String = str(key_parts[1]) if key_parts.size() >= 2 else ""
	if not _face_cache_serves(hit, key_art):
		return false
	_nb_apply_swap(idx, fkey, hit)
	return true


func _fill_wall_textures(gen: int) -> void:
	var bench_t0: int = Time.get_ticks_msec()
	var bench_renders: int = 0
	# The status line first: it carries the library summary.
	# It is a Label3D now - a text set, no factory render, so
	# it never touches the caches below.
	_refresh_banner()
	var bench_t_banner: int = Time.get_ticks_msec()
	# Rail buttons SECOND - they used to render last, after a
	# dozen panels and their Launch buttons, which is exactly
	# why the bar reassembled itself piece by piece on every
	# flip. Cache hits dress instantly; a label that has never
	# rendered (a first-ever page count) renders now, ahead of
	# the panels, and joins the cache for every later wall.
	for key: Variant in _rail_quads.keys():
		var k: String = str(key)
		var quad: ClickableQuad = _rail_quads[k]
		var la: Array = _rail_label_accent(k)
		var label: String = str(la[0])
		var accent: bool = bool(la[1])
		if _strip_mode():
			# GRADFIX14 (item 1): the section's strip faces -
			# rest and lifted variants, each rendered at the
			# section's own aspect, cached like every rail
			# face before them. The page readout never lifts.
			var variants: Array[bool] = [false, true]
			for lifted_v: bool in variants:
				if lifted_v and k == "page_label":
					continue
				var sck: String = _rail_strip_cache_key(label, accent, lifted_v)
				if _rail_tex_cache.has(sck):
					continue
				bench_renders += 1
				var spx: Vector2i = Vector2i(maxi(96, int(round(float(_rail_def_w.get(k, 0.2)) * RAIL_STRIP_PX_PER_M))), int(round(RAIL_TILE_H * RAIL_STRIP_PX_PER_M)))
				var stex: Texture2D = await _factory.render_texture(RoomSpecs.strip_section_spec(label, accent, lifted_v, k != _rail_last_key), spx)
				# FIX136: cache the completed capture BEFORE the
				# gen check. The texture is keyed by content
				# (label/accent/lift), not by gen - a rebuild
				# landing mid-capture used to throw the finished
				# render away, so the entry-time rebuild pile-up
				# re-rendered the same strip sections endlessly
				# through the one serial factory and the entry
				# frames paid for every duplicate. The gen still
				# guards the APPLY below (the standing wall may
				# have moved on); it no longer discards the work.
				if stex != null:
					_rail_tex_cache[sck] = stex
				if gen != _gen:
					return
			_apply_rail_texture_for(k)
			continue
		var ck: String = _rail_cache_key(label, accent)
		if _rail_tex_cache.has(ck):
			quad.set_texture(_rail_tex_cache[ck] as Texture2D)
			continue
		bench_renders += 1
		var btex: Texture2D = await _factory.render_texture(RoomSpecs.button_spec(label, accent), Vector2i(512, 150))
		# FIX136: cache before the gen check, as at the strip
		# sections above - the capture is content-keyed and
		# stays valid for every later wall.
		if btex != null:
			_rail_tex_cache[ck] = btex
		if gen != _gen:
			return
		quad.set_texture(btex)
	# Strip slots THIRD - same furniture family as the rail:
	# cache hits already dressed in _refresh_strip; a
	# label+state that has never rendered (a first-ever dim
	# letter, the accent of a net just raised) renders now,
	# ahead of the panels, and joins the cache.
	# NEXTROUND (item 1): the fill dresses from the SAME
	# presence read _refresh_strip just took (_strip_
	# presence_now), never a second read of its own - the
	# two dress sites can no longer disagree about which
	# filter's colours the strip wears.
	var strip_presence: Dictionary = _strip_presence_now if _scanner != null else {}
	for skey: String in _strip_slot_keys():
		var squad: ClickableQuad = _strip_quads.get(skey) as ClickableQuad
		if squad == null:
			continue
		var ls: Array = _strip_label_state(skey, strip_presence)
		var sck: String = str(ls[0]) + "|" + str(ls[1])
		if _strip_tex_cache.has(sck):
			squad.set_texture(_strip_tex_cache[sck] as Texture2D)
			_strip_worn_state[skey] = str(ls[1]) ## NEXTROUND (item 1): the worn-state record
			continue
		var spx: Vector2i = Vector2i(500, 250) if skey == "THE" else Vector2i(229, 250) ## the Console pads' own aspect (pass 2: 0.170/0.085 and 0.078/0.085), so the glyphs are not stretched (GRADFIX5's rule, GRADFIX6's numbers)
		bench_renders += 1
		var stex: Texture2D = await _factory.render_texture(RoomSpecs.letter_spec(str(ls[0]), str(ls[1])), spx)
		# FIX136: cache before the gen check, as at the rail
		# sites above - a discarded letter render is paid for
		# again by the next rebuild through the serial factory.
		if stex != null:
			_strip_tex_cache[sck] = stex
		if gen != _gen:
			return
		squad.set_texture(stex)
		_strip_worn_state[skey] = str(ls[1]) ## NEXTROUND (item 1): the worn-state record
	var bench_t_furniture: int = Time.get_ticks_msec()
	if _tournament:
		# The Tournament Room's challenge panels are cards and
		# dress through the standard window fill; the lone
		# state panel (when the view is a state row) wears its
		# board face here. GRADFIX6 (item 3): the window fill
		# is requested FIRST - the state face's render used to
		# head-of-line block the challenge faces in the serial
		# factory queue on first entry.
		_request_window_fill()
		await _fill_tournament_state_faces(gen)
		if gen != _gen:
			return
		if gen == _gen:
			wall_ready = true
		return
	# Cards: the window's faces stream in through the fill
	# worker (see _request_window_fill) - the rebuild only
	# asks; centre changes re-ask, and the worker coalesces.
	_request_window_fill()
	if debug_bench:
		print("BENCH: fill gen=%d page=%d banner=%dms furniture=%dms renders=%d" % [
			gen, _page, bench_t_banner - bench_t0, bench_t_furniture - bench_t_banner,
			bench_renders])


## The window fill worker: fills the standing window's faces,
## centre card first, then outward. One pass at a time - a
## centre change mid-pass marks the fill dirty and the pass
## re-runs for the new window when the current one ends, so a
## fast swing never stacks render queues. A face is a pure
## function of (game, its face file, favorite flag, PuP flag) inside
## one library adoption, cached like the furniture's faces
## (the pick-latency fix): pooled cards keep their faces
## across rebuilds, so a revisit usually costs nothing at all.
##
## GRADFIX16 (item 2) - THE STAGED PIPELINE. The conviction
## (Chris's scroll telemetry + the harness probe, same
## fixture before/after): during a held cruise each incoming
## column made the travel path itself pay, serially per face,
## a synchronous PNG decode (~7.5 ms) + Lanczos resize
## (~8 ms) in TextureFactory.load_art_texture and a GPU
## readback in TextureFactory.render_texture - per-column
## fill totals of 54-105 ms on the harness box, ~125 ms a
## hitch on the field rig, one hitch per column at cruise
## cadence. The fill now runs OFF the travel frame:
## _set_centre only ENQUEUES the window's faces (below) and
## returns; a deferred pipeline pass does the work on its
## own frames, one face per frame at most -
##   1. DECODE stages on a WorkerThreadPool thread
##      (TextureFactory.decode_art_image: load + resize, no
##      texture creation), dispatched for every queued face
##      up front, so decodes overlap travel instead of
##      punctuating it;
##   2. RENDER + APPLY run in the pipeline pass when the
##      decode has landed (or immediately, for cache hits
##      and styled faces), still through the factory's
##      serial capture queue - but the pass is a background
##      coroutine yielding a frame between faces, never a
##      call the travel path awaits.
## A picture may land late; the drum never waits for it.
##
## OPTIMIZE round: the GF18 stream-ahead shape is deleted -
## the pipeline is the GF17 shape above, whole: the drawn
## window only, the serial decode pump, applies capped at
## APPLY_CAP_PER_FRAME, and the GF17 settle guarantee
## dressing whatever travel left behind. The card a face
## belongs to keeps whatever honest texture it already
## wears (or the placeholder) until its staged face
## applies; the standing heal re-asks for anything the
## pipeline skipped, exactly as before. Under the NC
## PVLDS_GF16_NC=syncfill the pre-fix serial worker below
## runs instead and _set_centre's callers pay inline again,
## so the artstream smoke's travel legs fail by name.
## FIX161: the frozenmove travel test - the one travel
## predicate the telemetry and the GF17 landing logic use
## (a live swing; page_slide_active() is that same swing
## under its kept name). Inert unless the compose NC names
## frozenmove.
func _compose_frozenmove_travelling() -> bool:
	return debug_compose_nc == "frozenmove" \
		and (_swing_active or page_slide_active())


## FIX161: park the staged pass under frozenmove - its
## un-popped faces stay in the queue, its decode-deferred
## faces rejoin it, and the pending flag owes the fill a
## re-issue on the travel falling edge. Nothing is dropped.
func _art_pipe_park_frozen(deferred: Array[int]) -> void:
	for idx: int in deferred:
		if not _art_pipe_queue.has(idx):
			_art_pipe_queue.append(idx)
	_compose_frozen_pending = true
	_window_fill_dirty = false ## the pending re-issue rebuilds from the standing window - it discharges any dirty mark
	_art_pipe_busy = false
	_window_fill_busy = false


func _request_window_fill() -> void:
	if _compose_frozenmove_travelling():
		_compose_frozen_pending = true
		return ## FIX161: no composing while the drum travels; the falling edge re-issues this ask
	if debug_gf16_nc == "syncfill":
		if _window_fill_busy:
			_window_fill_dirty = true
			return
		_run_window_fill_sync()
		return
	if _art_pipe_busy:
		_window_fill_dirty = true
	_art_pipe_enqueue_window()
	if not _art_pipe_busy:
		_run_art_pipe()


## The pre-GRADFIX16 serial worker (the NC's restored shape,
## and nothing else's): a centre change's pass is awaited
## inline, face by face, decode + render on the caller's
## frames.
func _run_window_fill_sync() -> void:
	_window_fill_busy = true
	_window_fill_dirty = false
	var gen: int = _gen
	await _fill_window_faces_sync(gen)
	_window_fill_busy = false
	if _window_fill_dirty and gen == _gen:
		_run_window_fill_sync()


func _fill_window_faces_sync(gen: int) -> void:
	if _panel_window_lo < 0:
		return
	var order: Array[int] = _window_fill_order()
	for idx: int in order:
		if gen != _gen:
			return
		var cc: int = _grid_coord(idx).x
		if cc < _panel_window_lo or cc > _panel_window_hi:
			continue
		var gf16_probe_t: int = Time.get_ticks_usec() if TextureFactory.probe_enabled else 0
		_art_apply_branch = ""
		_art_apply_load_ms = 0.0
		_art_apply_render_ms = 0.0
		var tel_apply_t0: int = Time.get_ticks_usec()
		await _fill_one_face_sync(idx, gen)
		_art_event("apply", {
			"game": _visible_games[idx].game_id, "path": _face_path_memoized(_visible_games[idx]), "col": cc,
			"shot_origin": _visible_games[idx].shot_origin() if _visible_games[idx].is_shot_path(_face_path_memoized(_visible_games[idx])) else "",
			"centre_col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1,
			"gait": "stepped",
		"roll_dir": _roll_dir, "swing": _swing_active,
			"cost_ms": float(Time.get_ticks_usec() - tel_apply_t0) / 1000.0,
			"branch": _art_apply_branch, "load_ms": _art_apply_load_ms, "render_ms": _art_apply_render_ms,
			"cache": "hit" if _art_apply_branch == "facecache" else ("standing" if _art_apply_branch == "standing" else "render"), ## FACECACHE
			"via": "syncfill",
		})
		if TextureFactory.probe_enabled:
			var gf16_us: int = Time.get_ticks_usec() - gf16_probe_t
			TextureFactory.probe_note("fill_face_total", gf16_us)
			TextureFactory.probe_note("fill_col_%d" % cc, gf16_us)
	if gen == _gen:
		_on_window_fill_drained(gen)


## The window's face indices, centre column outward - the
## one fill order both workers walk.
func _window_fill_order() -> Array[int]:
	if _panel_window_lo < 0:
		return []
	return _fill_order_for(_panel_window_lo, _panel_window_hi)


## Face indices over an explicit column span, centre column
## outward (the window order's general shape).
func _fill_order_for(lo: int, hi: int) -> Array[int]:
	var order: Array[int] = []
	if lo < 0 or hi < lo or _centre_index < 0:
		return order
	var centre_col: int = _grid_coord(_centre_index).x
	var max_dist: int = maxi(centre_col - lo, hi - centre_col)
	for dist: int in range(0, max_dist + 1):
		for c: int in [centre_col - dist, centre_col + dist]:
			if dist == 0 and c != centre_col:
				continue
			if c < lo or c > hi:
				continue
			for row: int in range(3):
				var idx: int = _raw_index(c, row)
				if idx >= 0 and idx < _panels.size():
					order.append(idx)
	return order


## A fill pass resolved the standing window: the wall is
## ready, and Main's warmer is asked to bring the columns
## just outside the window forward (GRADFIX6's widened ask -
## on the staged path the extraction lookahead plus the
## pipeline's own queue are what stand between a fast sweep
## and a wall of title cards).
func _on_window_fill_drained(gen: int) -> void:
	if gen != _gen:
		return
	wall_ready = true
	var near: Array = []
	for c: int in [_panel_window_lo - 2, _panel_window_lo - 1, _panel_window_hi + 1, _panel_window_hi + 2]:
		if c < 0 or c >= _columns:
			continue
		for row: int in range(3):
			var idx: int = _raw_index(c, row)
			if idx >= 0 and idx < _visible_games.size():
				near.append(_visible_games[idx])
	if not near.is_empty():
		# The prefetch ask is a queue note: the signal runs
		# Main's handler and the warmer's prioritize
		# synchronously on this thread (the OPTIMIZE shape -
		# see ArtWarmer.prioritize), so emit_ms IS the ask's
		# main-thread cost, timed here beside the residency
		# the ask was made under.
		var tel_drain_t0: int = Time.get_ticks_usec()
		art_prefetch_requested.emit(near)
		var tel_rec: Dictionary = {
			"col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1,
			"roll_dir": _roll_dir, "games": near.size(),
			"first": (near[0] as GameEntry).game_id,
			"emit_ms": float(Time.get_ticks_usec() - tel_drain_t0) / 1000.0,
			"ask_ms": float(ArtWarmer.last_ask.get("ask_ms", -1.0)),
			"ask_mode": str(ArtWarmer.last_ask.get("mode", "")),
		}
		var gauge: Dictionary = residency_stats()
		for gkey: Variant in gauge.keys():
			tel_rec[gkey] = gauge[gkey]
		_art_event("prefetch", tel_rec)


## The face key a panel's fill would compute right now
## (game, its ready art file, favorite flag, PuP flag) -
## the one stamp the fill and the heal both judge by.
func _face_key_for(idx: int) -> String:
	if idx < 0 or idx >= _visible_games.size():
		return ""
	var game: GameEntry = _visible_games[idx]
	var art_file: String = _face_path_for(game)
	var fav: bool = _store != null and _store.is_favorite(game.game_id)
	var pup: bool = game.is_pup_tagged()
	return game.game_id + "|" + art_file + "|" + ("fav" if fav else "") + "|" + ("pup" if pup else "") + _pmh_segment(game)


## FIX141: the face key the panel AT idx was last bound
## under - its own pool entry's stamp, as opposed to
## _panel_face_key's per-game content stamp. "" when the
## panel has no entry or never wore a fill.
func _panel_face_bound_key(idx: int) -> String:
	if idx < 0 or idx >= _visible_games.size():
		return ""
	var nodes: Dictionary = pool_nodes(_visible_games[idx].game_id,
		"board" if _tourn_board_panel_idx(idx) else "card", pool_seat_for_idx(idx))
	if nodes.is_empty():
		return ""
	return str(nodes.get("face_key", ""))


## FIX141: record that the panel AT idx now wears fkey -
## the bound half of the standing test, written at the two
## bind tails beside the _panel_face_key stamp (the full
## fill and the enqueue swap).
func _stamp_face_bound(idx: int, fkey: String) -> void:
	if idx < 0 or idx >= _visible_games.size():
		return
	var nodes: Dictionary = pool_nodes(_visible_games[idx].game_id,
		"board" if _tourn_board_panel_idx(idx) else "card", pool_seat_for_idx(idx))
	if not nodes.is_empty():
		nodes["face_key"] = fkey


## Whether a panel's standing face is honestly the face its
## key asks for (the fill's own already-wearing test, asked
## without rendering anything). FIX141: the game's stamp
## vouches for the CONTENT, the panel's bound key for the
## PANEL - both must name the key, or a second panel of one
## game (two challenge rows) reads standing off its twin's
## fill while wearing the placeholder.
func _face_is_standing(idx: int) -> bool:
	if idx < 0 or idx >= _visible_games.size():
		return true
	var game: GameEntry = _visible_games[idx]
	return str(_panel_face_key.get(game.game_id, "")) == _face_key_for(idx) \
		and _panel_face_bound_key(idx) == _face_key_for(idx)


## The pipeline filter's key: _face_key_for with the art
## path read through the memo (see _face_path_memo). Only
## the enqueue filter and the pass's dispatch/landed checks
## use it - never the heal, never a fill.
func _face_key_for_memo(idx: int) -> String:
	if idx < 0 or idx >= _visible_games.size():
		return ""
	var game: GameEntry = _visible_games[idx]
	var art_file: String = _face_path_memoized(game)
	var fav: bool = _store != null and _store.is_favorite(game.game_id)
	var pup: bool = game.is_pup_tagged()
	return game.game_id + "|" + art_file + "|" + ("fav" if fav else "") + "|" + ("pup" if pup else "") + _pmh_segment(game)


func _face_path_memoized(game: GameEntry) -> String:
	if _face_path_memo.has(game.game_id):
		return str(_face_path_memo[game.game_id])
	var p: String = _face_path_for(game)
	_face_path_memo[game.game_id] = p
	return p


## The filter's standing test (memoized path): a face whose
## memo key matches its stamp needs no pipeline work.
## FIX141: and whose PANEL bound that key (see
## _face_is_standing) - the memo key is the same content
## key, so the bound test compares against it unchanged.
func _face_is_standing_memo(idx: int) -> bool:
	if idx < 0 or idx >= _visible_games.size():
		return true
	var game: GameEntry = _visible_games[idx]
	return str(_panel_face_key.get(game.game_id, "")) == _face_key_for_memo(idx) \
		and _panel_face_bound_key(idx) == _face_key_for_memo(idx)


## Enqueue the standing window's faces for the staged
## pipeline (centre-out). Called on every centre change:
## the queue is REBUILT from the standing window each time,
## holding ONLY the faces that are not honestly standing -
## a stamped face costs the rebuild one key comparison, so
## the pipeline's one-face-per-frame budget is spent on
## real work, never on re-walking the dressed window. A
## face the window left is dropped before it can spend a
## render. Background decodes for the first few queued
## faces dispatch here; the rest dispatch as the pass pops
## them (see _art_pipe_pass), so this call itself stays
## cheap on the travel path that calls it.
func _art_pipe_enqueue_window() -> void:
	var tel_t0: int = Time.get_ticks_usec() ## GRADFIX17 telemetry: the enqueue's own cost, measured unconditionally
	var probe_t: int = Time.get_ticks_usec() if TextureFactory.probe_enabled else 0
	# COMPOSE-AHEAD: the direction witness. This enqueue runs
	# on every centre change, so the centre column's delta
	# across calls IS the travel direction (last nonzero wins).
	if _centre_index >= 0:
		var ca_col: int = _grid_coord(_centre_index).x
		if _ca_last_centre_col >= 0 and ca_col != _ca_last_centre_col:
			_travel_dir = 1 if ca_col > _ca_last_centre_col else -1
		_ca_last_centre_col = ca_col
	# OPTIMIZE: the queue is built over the DRAWN window only -
	# the GF17 shape. (GF18's stream window reached ahead of
	# the drum; stream-ahead is deleted with the SMOOTH gait.)
	var order: Array[int] = _window_fill_order()
	var tel_order_done: int = Time.get_ticks_usec()
	var needy: Array[int] = []
	var tel_filter_ms: float = 0.0
	var tel_filter_max_ms: float = 0.0
	var tel_filter_max_game: String = ""
	var tel_memo_miss: int = 0
	for idx: int in order:
		var tel_face_t0: int = Time.get_ticks_usec()
		var fgame: GameEntry = _visible_games[idx]
		if not _face_path_memo.has(fgame.game_id):
			tel_memo_miss += 1
		if not _face_is_standing_memo(idx):
			needy.append(idx)
		var tel_face_ms: float = float(Time.get_ticks_usec() - tel_face_t0) / 1000.0
		tel_filter_ms += tel_face_ms
		if tel_face_ms > tel_filter_max_ms:
			tel_filter_max_ms = tel_face_ms
			tel_filter_max_game = fgame.game_id
	_art_pipe_queue = needy
	# NEVERBLANK (the fix): cache-hit faces bind NOW, in
	# this call - the centre change's own stack, before the
	# pipeline's pass starts and before the next frame can
	# draw. A served face used to wait for the pass to
	# reach it, and while a composed render was in flight
	# the pass was suspended: a warm card entering the
	# window stood on the dark placeholder for the wait,
	# the field blink. Renders stay queued and capped
	# exactly as before; only the pointer swaps move up.
	var nb_swapped: int = 0
	if not needy.is_empty():
		var nb_rest: Array[int] = []
		for nidx: int in needy:
			if _nb_try_enqueue_swap(nidx):
				nb_swapped += 1
			else:
				nb_rest.append(nidx)
		needy = nb_rest
		_art_pipe_queue = needy
	if debug_nb_nc == "clearfirst":
		# NC (clearfirst): every cache-served face in the
		# window re-binds through the clear-first door on
		# every enqueue - the pre-law world where a served
		# face passes through the placeholder - so the
		# census's black-pane legs fail by name.
		for widx: int in order:
			_nb_try_enqueue_swap(widx)
	var tel_filter_done: int = Time.get_ticks_usec()
	# GRADFIX17 telemetry: the enqueue's own account - which
	# faces it found needy (identity = game + art file), on
	# which column, under which travel state, with the
	# sub-step costs and the residency gauge.
	var tel_faces: Array = []
	for nidx: int in needy:
		var ngame: GameEntry = _visible_games[nidx]
		tel_faces.append({"g": ngame.game_id, "p": _face_path_memoized(ngame)})
	var tel_faces_ms: float = float(Time.get_ticks_usec() - tel_filter_done) / 1000.0
	var tel_rec: Dictionary = {
		"col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1,
		"roll_dir": _roll_dir,
		"swing": _swing_active,
		"needy": needy.size(),
		"enqueue_swaps": nb_swapped, ## NEVERBLANK: faces bound synchronously at this enqueue
		"faces": tel_faces,
		"cost_ms": float(Time.get_ticks_usec() - tel_t0) / 1000.0,
		"order_ms": float(tel_order_done - tel_t0) / 1000.0,
		"filter_ms": tel_filter_ms,
		"filter_max_ms": tel_filter_max_ms,
		"filter_max_game": tel_filter_max_game,
		"memo_miss": tel_memo_miss,
		"faces_ms": tel_faces_ms,
	}
	var gauge: Dictionary = residency_stats()
	for gkey: Variant in gauge.keys():
		tel_rec[gkey] = gauge[gkey]
	_art_event("enqueue", tel_rec)
	var pre: Array[int] = []
	for i: int in range(mini(6, needy.size())):
		pre.append(needy[i])
	_art_pipe_dispatch_decodes(pre)
	if TextureFactory.probe_enabled:
		TextureFactory.probe_note("pipe_enqueue_window", Time.get_ticks_usec() - probe_t)


func _art_pipe_dispatch_decodes(idxs: Array[int]) -> void:
	for idx: int in idxs:
		if idx < 0 or idx >= _visible_games.size():
			continue
		var path: String = _face_path_memoized(_visible_games[idx])
		if path == "":
			continue
		if TextureFactory.art_decode_is_cached(path):
			continue
		_art_pipe_dispatch_one(path)


## Queue one art path for the background decode pump
## (deduplicated against queued / in-flight / landed /
## failed decodes, and against the standing decode cache's
## own hits at stage time). Starts the pump when it is idle.
func _art_pipe_dispatch_one(path: String) -> void:
	_art_decode_mutex.lock()
	var known: bool = _art_decode_pending.has(path) or _art_decoded_ready.has(path) or _art_decoded_failed.has(path)
	var start_pump: bool = false
	if not known:
		_art_decode_pending[path] = true
		_art_decode_queue.append(path)
		if _art_decode_workers < ART_DECODE_WORKERS:
			_art_decode_workers += 1
			_art_decode_pump_active = true
			start_pump = true
	_art_decode_mutex.unlock()
	if not known:
		_art_event("decode_queue", {"path": path, "col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1, "roll_dir": _roll_dir})
	if start_pump:
		WorkerThreadPool.add_task(Callable(self, "_art_decode_pump"))


## The background decode pump (ONE worker task,
## ART_DECODE_WORKERS = 1 - GF16's serial law, restored by
## the OPTIMIZE round): drains the decode queue - load +
## downscale into Images, handed back through the
## mutex-guarded dictionaries. No texture creation, no cache
## writes, no node access: everything a pump task touches is
## either its own local Image or the guarded dictionaries.
## (A task per face - the unbounded swarm - stays banned.)
func _art_decode_pump() -> void:
	while true:
		if _art_stopping:
			_art_decode_mutex.lock()
			_art_decode_workers -= 1
			_art_decode_pump_active = _art_decode_workers > 0
			_art_decode_mutex.unlock()
			return
		_art_decode_mutex.lock()
		if _art_decode_queue.is_empty():
			_art_decode_workers -= 1
			_art_decode_pump_active = _art_decode_workers > 0
			_art_decode_mutex.unlock()
			return
		var path: String = _art_decode_queue.pop_front()
		_art_decode_mutex.unlock()
		_art_event("decode_start", {"path": path, "thread": OS.get_thread_caller_id(), "wall_ms": Time.get_ticks_msec()})
		var tel_t0: int = Time.get_ticks_usec()
		var img: Image = TextureFactory.decode_art_image(path)
		# FIX162: the face preparation rides the same worker —
		# cover-crop + resize to the face's pixel size + mips
		# (TextureFactory.prepare_face_image), so the main
		# thread's remaining work per art face is one texture
		# upload. _panel_face_px is a plain value set at wall
		# reset, before any pump runs; reading it here is safe.
		var face_img: Image = null
		if img != null:
			face_img = TextureFactory.prepare_face_image(img, _panel_face_px)
		_art_event("decode_end", {"path": path, "thread": OS.get_thread_caller_id(), "wall_ms": Time.get_ticks_msec(), "cost_ms": float(Time.get_ticks_usec() - tel_t0) / 1000.0, "ok": img != null})
		_art_decode_mutex.lock()
		_art_decode_pending.erase(path)
		if img != null:
			_art_decoded_ready[path] = img
			if face_img != null:
				_art_face_ready[path] = face_img
		else:
			_art_decoded_failed[path] = true
		_art_decode_mutex.unlock()


## FIX162: the prepared face texture for one art path — the
## shader face's raw material, uploaded ONCE per path and
## shared by every consumer (the fill under any badge-variant
## key, the rest bind, compose-ahead, the power-on). Tiers:
## the by-path cache; the pump's face-prepared image (one
## upload); a caller-supplied source texture's image, prepared
## here on the main thread; the decode cache's texture,
## prepared the same way. Null when the path's art has not
## decoded anywhere yet — callers dispatch the pump and retry
## on its landing, exactly as the staged fill always has.
## Main thread only (texture creation).
func _prepared_face_texture(path: String, src_tex: Texture2D = null) -> Texture2D:
	if path == "":
		return null
	var hit: Texture2D = _art_face_tex_by_path.get(path, null) as Texture2D
	if hit != null:
		return hit
	var tex: Texture2D = null
	_art_decode_mutex.lock()
	var fimg: Image = _art_face_ready.get(path, null) as Image
	if fimg != null:
		_art_face_ready.erase(path)
	_art_decode_mutex.unlock()
	if fimg != null:
		tex = TextureFactory.art_texture_from_image(fimg)
	if tex == null:
		var src_img: Image = null
		if src_tex != null and src_tex is ImageTexture:
			src_img = (src_tex as ImageTexture).get_image()
		elif TextureFactory.art_decode_is_cached(path):
			var dt: Texture2D = TextureFactory.load_art_texture(path)
			if dt != null and dt is ImageTexture:
				src_img = (dt as ImageTexture).get_image()
		if src_img != null and not src_img.is_empty():
			var pimg: Image = TextureFactory.prepare_face_image(src_img, _panel_face_px)
			if pimg != null:
				tex = TextureFactory.art_texture_from_image(pimg)
	if tex != null and tex.get_width() == _panel_face_px.x and tex.get_height() == _panel_face_px.y:
		_art_face_tex_by_path[path] = tex
		_art_face_tex_order.erase(path)
		_art_face_tex_order.push_back(path)
		while _art_face_tex_order.size() > ART_FACE_TEX_CACHE_MAX:
			_art_face_tex_by_path.erase(_art_face_tex_order.pop_front())
		return tex
	return null


## FIX162: one card's shader face state from the live truths
## (the same values the face key encodes): the favourite flag,
## the PuP flag, the PINemHi mark register, and the register's
## RESOLVED colour — RoomSpecs owns the palette rules (the band
## colour; pinemhi_struck_color for the struck register), the
## shader only draws. mark_disc carries the MARKWORD NC's
## medallion (hash1 + SOLID), mirroring CardFace's own seam.
func _card_face_state(game: GameEntry, fav: bool, pup: bool, mark: int) -> Dictionary:
	var band: Color = RoomSpecs.manufacturer_color(game.manufacturer)
	var col: Color = band
	if mark == RoomSpecs.PINEMHI_MARK_STRUCK:
		col = RoomSpecs.pinemhi_struck_color(band)
	return {
		"fav": fav, "pup": pup, "mark": mark, "mark_color": col,
		"mark_disc": RoomSpecs.markword_nc == "hash1" and mark == RoomSpecs.PINEMHI_MARK_SOLID,
	}


## FIX162: apply the standing face state to one panel's shader
## (badges + mark uniforms) and sync its mark word label. Called
## from every bind door's tail (the fill, the enqueue swap) once
## the panel's art aspect stands, so the label's law can read it.
func _apply_card_face_state(idx: int, game: GameEntry) -> void:
	if idx < 0 or idx >= _panels.size():
		return
	var quad: ClickableQuad = _panels[idx]
	if quad == null or not quad.is_shader_faced():
		return
	var fav: bool = _store != null and _store.is_favorite(game.game_id)
	quad.apply_face_state(_card_face_state(game, fav, game.is_pup_tagged(), _pinemhi_mark(game)))
	_sync_mark_label(idx, game)


## FIX162: whether one card's PINemHi mark word label stands:
## the wordmark badge is an ART-face citizen (CardFace draws it
## on art faces only — a title face carries the mark as a chip
## in its composed texture instead), so the label stands
## exactly when the panel is dressed from art, a mark register
## is live, and the card's front is the showing side.
func _mark_label_should_show(idx: int) -> bool:
	if idx < 0 or idx >= _visible_games.size() or idx >= _panels.size():
		return false
	if idx == _flip_idx and _flip_t >= 0.5:
		return false
	var quad: ClickableQuad = _panels[idx]
	if quad == null or not quad.face_is_dressed():
		return false
	if idx >= _panel_art_aspect.size() or _panel_art_aspect[idx] <= 0.0:
		return false
	return _pinemhi_mark(_visible_games[idx]) != RoomSpecs.PINEMHI_MARK_NONE


## FIX162: sync one card's mark word Label3D with its standing
## mark (text, register colour, seat). mark_override serves the
## harness census, which forces registers through the bind
## door and reads the label back.
func _sync_mark_label(idx: int, game: GameEntry, mark_override: int = -1) -> void:
	var nodes: Dictionary = pool_nodes(game.game_id, "card", pool_seat_for_idx(idx))
	if nodes.is_empty():
		return
	var ml: Label3D = nodes.get("mark_label") as Label3D
	if ml == null:
		return
	var mark: int = _pinemhi_mark(game) if mark_override < 0 else mark_override
	var show: bool = _mark_label_should_show(idx) if mark_override < 0 else (
		mark != RoomSpecs.PINEMHI_MARK_NONE and idx < _panel_art_aspect.size()
		and _panel_art_aspect[idx] > 0.0 and _panels[idx] != null
		and _panels[idx].face_is_dressed() and not (idx == _flip_idx and _flip_t >= 0.5))
	ml.visible = show
	if not show:
		return
	var disc: bool = RoomSpecs.markword_nc == "hash1" and mark == RoomSpecs.PINEMHI_MARK_SOLID
	ml.text = "#1" if disc else "PINemHi"
	ml.font_size = 25 if disc else 30
	ml.modulate = Color(0.70, 0.70, 0.74) if mark == RoomSpecs.PINEMHI_MARK_STRUCK else Color(0.98, 0.98, 1.0)
	var rect: Vector4 = ClickableQuad.MARK_DISC_RECT if disc else ClickableQuad.MARK_RECT
	ml.position = Vector3(
		(rect.x + rect.z * 0.5 - 0.5) * CARD_SIZE.x,
		(0.5 - (rect.y + rect.w * 0.5)) * CARD_SIZE.y, 0.006)
	ml.width = rect.z * float(CARD_FACE_PX.x)


## FIX162: bind one card's rest texture (its backglass, §4.4's
## placeholder -> backglass -> dressed progression) when the
## prepared texture is available; a cold backglass dispatches
## the decode pump and binds on a later fill — the rest is an
## undressed state's dress, never a wait.
func _bind_card_rest(idx: int, game: GameEntry, quad: ClickableQuad) -> void:
	if quad == null or not quad.is_shader_faced():
		return
	var bg_path: String = game.backglass_face_path_ready()
	if bg_path == "":
		return
	var tex: Texture2D = _prepared_face_texture(bg_path)
	if tex != null:
		quad.bind_rest(tex)
	else:
		_art_pipe_dispatch_one(bg_path)


## FIX162 harness census: one panel's standing face uniforms
## (the ClickableQuad snapshot, merged with its mark label's
## standing state) — the shaderface smoke's function check.
func face_uniform_snapshot(idx: int) -> Dictionary:
	if idx < 0 or idx >= _panels.size() or idx >= _visible_games.size():
		return {}
	var snap: Dictionary = _panels[idx].face_uniform_snapshot()
	var nodes: Dictionary = pool_nodes(_visible_games[idx].game_id, "card", pool_seat_for_idx(idx))
	var ml: Label3D = nodes.get("mark_label") as Label3D if not nodes.is_empty() else null
	snap["mark_label_visible"] = ml != null and ml.visible
	snap["mark_label_text"] = ml.text if ml != null else ""
	return snap


## FIX162 harness census: force one panel's face state through
## the production bind door (the same _card_face_state the fill
## applies, with forced register values), so the census can
## stand every mark register on one card and read it back.
func debug_apply_face_state(idx: int, fav: bool, pup: bool, mark: int) -> void:
	if idx < 0 or idx >= _panels.size() or idx >= _visible_games.size():
		return
	var game: GameEntry = _visible_games[idx]
	_panels[idx].apply_face_state(_card_face_state(game, fav, pup, mark))
	_sync_mark_label(idx, game, mark)


## The staged pipeline pass: a deferred coroutine (started
## via call_deferred from _run_art_pipe, so it never runs
## inside a _set_centre call). It walks the queue one full
## face per frame at most (APPLY_CAP_PER_FRAME), applied by
## the same _fill_one_face_sync the serial worker uses, with
## _art_pipe_in_stage set so its decode branch consumes the
## staged result instead of paying a synchronous decode.
## This is the GF17 shape the OPTIMIZE round restores: no
## stream path, no travel budget apparatus - during travel
## the rate halves (one face per two frames) exactly as
## GF17 shipped, and the GF17 settle audit dresses whatever
## travel left behind. A face whose decode is still in
## flight is SKIPPED this pass - never waited on - and
## re-queued behind the rest; the pass ends only when the
## queue holds nothing but in-flight decodes, and even then
## it polls on its own frames until they land or the
## generation changes. The ONE exception is the
## debug_opt_nc="streamahead" seam: on travel frames it
## skips the yield entirely, draining applies inline as
## GF18 did, so the apply-cap leg fails by name.
func _run_art_pipe() -> void:
	if _compose_frozenmove_travelling():
		_compose_frozen_pending = true
		return ## FIX161: the pass starts when the wall rests, not while it travels
	_art_pipe_busy = true
	_window_fill_busy = true
	call_deferred("_art_pipe_pass")


## True when no pipeline pass is running and the decode
## pump has drained (quiescence - the smokes wait for this
## before quitting, and it is the honest test that staged
## work has fully landed or been dropped).
func art_pipeline_idle() -> bool:
	_art_decode_mutex.lock()
	var pump_active: bool = _art_decode_pump_active
	_art_decode_mutex.unlock()
	return not _art_pipe_busy and not pump_active


func _art_pipe_pass() -> void:
	if _compose_frozenmove_travelling():
		_art_pipe_park_frozen([])
		return ## FIX161: travel began before this deferred pass ran - it starts at rest instead
	var gen: int = _gen
	var deferred: Array[int] = []
	var swap_run: int = 0 ## FACECACHE: consecutive swap-applies served without a yield (bounded - see the yield below)
	while gen == _gen:
		while not _art_pipe_queue.is_empty():
			if gen != _gen:
				break
			if _compose_frozenmove_travelling():
				_art_pipe_park_frozen(deferred)
				return ## FIX161: travel began mid-pass - the un-popped queue and the deferred faces wait for rest
			var idx: int = _art_pipe_queue.pop_front()
			if idx < 0 or idx >= _panels.size() or idx >= _visible_games.size():
				continue
			var cc: int = _grid_coord(idx).x
			if cc < _panel_window_lo or cc > _panel_window_hi:
				continue # the drawn window left this card behind mid-pass
			var path: String = _face_path_memoized(_visible_games[idx])
			if path != "" and not TextureFactory.art_decode_is_cached(path):
				_art_decode_mutex.lock()
				var decode_landed: bool = _art_decoded_ready.has(path) or _art_decoded_failed.has(path)
				_art_decode_mutex.unlock()
				if not decode_landed:
					_art_pipe_dispatch_one(path)
					deferred.append(idx)
					continue
			var gf16_probe_t: int = Time.get_ticks_usec() if TextureFactory.probe_enabled else 0
			_art_pipe_in_stage = true
			_art_apply_branch = ""
			_art_apply_load_ms = 0.0
			_art_apply_render_ms = 0.0
			var tel_apply_t0: int = Time.get_ticks_usec()
			var travelling_now: bool = _swing_active or page_slide_active()
			await _fill_one_face_sync(idx, gen)
			_art_pipe_in_stage = false
			var was_swap: bool = _art_apply_branch == "facecache"
			if was_swap:
				_note_swap(travelling_now) ## FACECACHE: swaps ride their own account, never the render cap's
			else:
				_note_apply(travelling_now) ## OPTIMIZE: the apply-cap account
			_art_event("apply", {
				"game": _visible_games[idx].game_id, "path": path, "col": cc,
				"shot_origin": _visible_games[idx].shot_origin() if _visible_games[idx].is_shot_path(path) else "",
				"centre_col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1,
				"roll_dir": _roll_dir, "swing": _swing_active,
				"cost_ms": float(Time.get_ticks_usec() - tel_apply_t0) / 1000.0,
				"branch": _art_apply_branch, "load_ms": _art_apply_load_ms, "render_ms": _art_apply_render_ms,
				"cache": "hit" if was_swap else ("standing" if _art_apply_branch == "standing" else "render"), ## FACECACHE: hit = swap, render = a composed render, standing = already wearing it
				"via": "pipe",
			})
			if TextureFactory.probe_enabled:
				var gf16_us: int = Time.get_ticks_usec() - gf16_probe_t
				TextureFactory.probe_note("fill_face_total", gf16_us)
				TextureFactory.probe_note("fill_col_%d" % cc, gf16_us)
			if gen != _gen:
				break
			if debug_opt_nc == "streamahead" and travelling_now:
				continue ## NC seam: no yield on travel frames - applies drain inline, past the cap
			if was_swap:
				# FACECACHE: a swap is a pointer assignment
				# (~0.34 ms measured in GF18), not a render -
				# it does not spend the render cap's frame, so
				# a cached face lands inside the very step that
				# brought its card into the window. The run is
				# bounded so a queue of nothing but swaps still
				# yields once in a while.
				swap_run += 1
				if swap_run < 18:
					continue
			swap_run = 0
			await get_tree().process_frame # the cap: at most APPLY_CAP_PER_FRAME staged faces per frame, ever
			if travelling_now:
				# Travelling: halve the application rate -
				# one face per two frames (the GF17 shape).
				await get_tree().process_frame
		if gen != _gen:
			break
		if _compose_frozenmove_travelling():
			_art_pipe_park_frozen(deferred)
			return ## FIX161: travel began while only in-flight decodes remained - they stay queued for rest
		if deferred.is_empty():
			break
		# Only in-flight decodes remain: poll on the
		# pipeline's own frames until they land.
		_art_pipe_queue = deferred
		deferred = []
		await get_tree().process_frame
	_art_pipe_busy = false
	_window_fill_busy = false
	if gen == _gen:
		_on_window_fill_drained(gen)
		if _window_fill_dirty:
			# A centre change landed while this pass ran:
			# one more pass for the window as it now stands.
			_window_fill_dirty = false
			_art_pipe_enqueue_window()
			_run_art_pipe()
		if not _art_pipe_busy:
			# COMPOSE-AHEAD: the window stands dressed and
			# the pipe is idle - spend the idle frames on
			# the columns the player is heading toward.
			_compose_ahead_kick()


## ------------------------------------------------------------
## COMPOSE-AHEAD (this round): the first-visit dress latency's
## cure. The profile (field telemetry-9 + the bench probe
## split) convicted the shape of the cost: a composed render
## is ~35 ms on the field rig and ~93% of it is two serialized
## frame waits through the factory's ONE shared viewport -
## the CPU phases are ~2 ms. A render cannot be made much
## cheaper; it can only be moved off the arrival moment. So:
## when the pipe drains and the wall is idle, compose the
## faces of the columns just outside the drawn window -
## COMPOSE_AHEAD_COLS beyond the edge in the travel direction,
## COMPOSE_BEHIND_COLS beyond the other edge - into the same
## composed-face cache, under the same key and the PHANTOMFIX
## provenance law. An arrival in that span is then a cache
## swap (~0.04 ms) instead of a render. The laws:
## - Window work owns the machine: the ahead pass checks for
##   pipe work before EVERY composition and stops; the next
##   drain re-kicks it with fresh geometry. Drum motion and
##   input never wait on it (the yield discipline is the
##   pipe's own: one render per frame, one per two while
##   travelling).
## - It never binds a panel and never stamps a face key: it
##   only puts composed textures in the cache. The settle
##   guarantee and the never-blank law are untouched - they
##   judge what stands, and ahead work changes only what the
##   cache holds before a face is ever asked for.
## - A failed capture puts NOTHING (the fill's own fallback
##   discipline, minus the panel): arrival then composes
##   exactly as it did before this round.
## - The composer keeps its timings in locals - never the
##   shared _art_apply_* wrap whose corruption minted the
##   phantom faces.
## The honest ceiling: a nonstop end-to-end tour outruns any
## finite margin; the win is normal travel - bursts, stops,
## reversals - arriving dressed.

## Kick the ahead pass if the room is in a state to spend
## idle frames (called from the pipe pass's drained tail).
func _compose_ahead_kick() -> void:
	if debug_compose_nc == "noahead":
		return ## NC seam (PVLDS_COMPOSE_NC=noahead): ahead composition never runs
	if _compose_frozenmove_travelling():
		return ## FIX161: no ahead composing while the drum travels; the next drained fill re-kicks at rest
	if _art_ahead_busy or _tournament:
		return
	if _panel_window_lo < 0 or _centre_index < 0:
		return
	_art_ahead_busy = true
	call_deferred("_art_ahead_pass")


## The ahead span's panel indices, nearest column first: the
## lead span (travel direction) in full, then the trail span.
func _compose_ahead_targets() -> Array[int]:
	var out: Array[int] = []
	if _panel_window_lo < 0 or _centre_index < 0:
		return out
	var dir: int = _travel_dir if _travel_dir != 0 else 1
	var cols: Array = []
	if dir > 0:
		for i: int in range(COMPOSE_AHEAD_COLS):
			cols.append(_panel_window_hi + 1 + i)
		for i: int in range(COMPOSE_BEHIND_COLS):
			cols.append(_panel_window_lo - 1 - i)
	else:
		for i: int in range(COMPOSE_AHEAD_COLS):
			cols.append(_panel_window_lo - 1 - i)
		for i: int in range(COMPOSE_BEHIND_COLS):
			cols.append(_panel_window_hi + 1 + i)
	for cv: Variant in cols:
		var c: int = int(cv)
		if c < 0 or c >= _columns:
			continue
		for row: int in range(3):
			var idx: int = _raw_index(c, row)
			if idx >= 0 and idx < _visible_games.size():
				out.append(idx)
	return out


## The ahead pass: compose the span, one face per iteration,
## strictly below window work in priority.
func _art_ahead_pass() -> void:
	var gen: int = _gen
	var centre_col0: int = _grid_coord(_centre_index).x if _centre_index >= 0 else -1
	var queue: Array[int] = _compose_ahead_targets()
	var deferred: Array[int] = []
	var pre: Array[int] = []
	for i: int in range(mini(6, queue.size())):
		pre.append(queue[i])
	_art_pipe_dispatch_decodes(pre)
	while gen == _gen:
		if _compose_frozenmove_travelling():
			break # FIX161: no ahead composing while the drum travels; the next drain re-kicks at rest
		if _art_pipe_busy or not _art_pipe_queue.is_empty() or _window_fill_dirty:
			break # window work owns the machine; the next drain re-kicks
		if _centre_index < 0 or _grid_coord(_centre_index).x != centre_col0:
			break # geometry moved; the next drain re-kicks with a fresh span
		var idx: int = -1
		if not queue.is_empty():
			idx = queue.pop_front()
		elif not deferred.is_empty():
			queue = deferred
			deferred = []
			await get_tree().process_frame
			continue
		else:
			break
		if idx >= 0 and idx < _panels.size():
			# Revalidate at pop time, the pipe's own discipline
			# mirrored: the span was computed at kick time, and
			# a face the window has since claimed belongs to
			# the window's fill, not to idle work.
			var acc: int = _grid_coord(idx).x
			if acc >= _panel_window_lo and acc <= _panel_window_hi:
				continue
		var spent: int = await _compose_ahead_one(idx, gen, centre_col0)
		if spent < 0:
			deferred.append(idx) # its decode is still in flight - retry behind the rest
			continue
		if spent > 0:
			await get_tree().process_frame # the yield law: at most one ahead render per frame
			if _swing_active or page_slide_active():
				await get_tree().process_frame # travelling: one per two frames, the pipe's own rate
	_art_ahead_busy = false


## Compose ONE span face into the cache. Returns 1 when a
## render was spent, 0 when there was nothing to compose (or
## the art decode had failed - nothing is put either way),
## -1 when the face's decode is still in flight.
func _compose_ahead_one(idx: int, gen: int, centre_col0: int) -> int:
	if idx < 0 or idx >= _panels.size() or idx >= _visible_games.size():
		return 0
	if _tourn_board_panel_idx(idx):
		return 0
	var game: GameEntry = _visible_games[idx]
	var art_file: String = _face_path_for(game)
	_face_path_memo[game.game_id] = art_file # a fresh probe, like every fill writes
	var fav: bool = _store != null and _store.is_favorite(game.game_id)
	var pup: bool = game.is_pup_tagged()
	var fkey: String = game.game_id + "|" + art_file + "|" + ("fav" if fav else "") + "|" + ("pup" if pup else "") + _pmh_segment(game)
	var existing: Array = _face_cache_get(fkey)
	if not existing.is_empty() and _face_cache_serves(existing, art_file):
		return 0 # already composed under this key, provenance honest
	var tex: Texture2D = null
	var art_aspect: float = 0.0
	var branch: String = ""
	var load_ms: float = 0.0
	var render_ms: float = 0.0
	if art_file != "":
		var art_tex: Texture2D = null
		var tel_load_t0: int = Time.get_ticks_usec()
		_art_decode_mutex.lock()
		var staged_img: Image = _art_decoded_ready.get(art_file, null) as Image
		var staged_failed: bool = _art_decoded_failed.has(art_file)
		if staged_img != null:
			_art_decoded_ready.erase(art_file)
		if staged_failed:
			_art_decoded_failed.erase(art_file)
		_art_decode_mutex.unlock()
		if staged_img != null:
			branch = "staged"
			art_tex = TextureFactory.art_texture_from_decoded(art_file, staged_img)
		elif staged_failed:
			_ca_decode_failed += 1
			return 0 # nothing put: arrival composes exactly as it did before this round
		elif TextureFactory.art_decode_is_cached(art_file):
			branch = "decodecache"
			art_tex = TextureFactory.load_art_texture(art_file)
		else:
			_art_pipe_dispatch_one(art_file)
			return -1 # decode in flight - the pass retries behind the rest
		load_ms = float(Time.get_ticks_usec() - tel_load_t0) / 1000.0
		if art_tex == null:
			_ca_decode_failed += 1
			return 0
		art_aspect = float(art_tex.get_width()) / float(art_tex.get_height())
		var tel_render_t0: int = Time.get_ticks_usec()
		# FIX162: no render — the ahead product is the prepared
		# art texture itself, put under the key exactly as the
		# composed face was. The reality gate's new shape: a
		# failed preparation puts nothing (never a styled
		# fallback under the art key — that species is the
		# phantom's).
		tex = _prepared_face_texture(art_file, art_tex)
		render_ms = float(Time.get_ticks_usec() - tel_render_t0) / 1000.0
		if gen != _gen:
			return 1 # work was spent; its result belongs to a dead generation
		if tex == null or not _tex_is_real(tex):
			_ca_gate_dropped += 1
			return 1
	else:
		branch = "styled"
		# FIX162 (§4.6): title composition is idle-gated like
		# the fill's — while the drum travels the ahead pass
		# spends nothing on a title face; the next kick at
		# rest retries the span.
		if _swing_active or page_slide_active():
			return 0
		var tel_styled_t0: int = Time.get_ticks_usec()
		tex = await _factory.render_texture(RoomSpecs.panel_spec(game, _store, _pinemhi_mark(game)), _panel_face_px)
		render_ms = float(Time.get_ticks_usec() - tel_styled_t0) / 1000.0
		if gen != _gen:
			return 1
		if tex == null or not _tex_is_real(tex):
			_ca_gate_dropped += 1
			return 1
	# The render spanned real time, and the boot churn races
	# it both ways: a window fill for this face may have put
	# first (the cache serves - discard), or may still be in
	# flight while the seating moved the window over this
	# face or the centre moved on (the window owns the face
	# now, and its fill's put must be the one that stands -
	# discard). Either way the duplicate dies unnoted, so
	# the account never counts two renders for one face.
	var raced: Array = _face_cache_get(fkey)
	var face_col: int = _grid_coord(idx).x
	var claimed: bool = _panel_window_lo >= 0 and face_col >= _panel_window_lo and face_col <= _panel_window_hi
	var moved: bool = _centre_index < 0 or _grid_coord(_centre_index).x != centre_col0
	if claimed or moved or (not raced.is_empty() and _face_cache_serves(raced, art_file)):
		_ca_raced += 1
		return 1
	_fc_note_render(game.game_id, fkey)
	_face_cache_put(fkey, tex, art_aspect, art_file)
	_ca_composed += 1
	_art_event("apply", {
		"game": game.game_id, "path": art_file, "col": _grid_coord(idx).x,
		"shot_origin": game.shot_origin() if game.is_shot_path(art_file) else "",
		"centre_col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1,
		"branch": branch, "load_ms": load_ms, "render_ms": render_ms,
		"cache": "render", "via": "ahead",
	})
	return 1


## The ahead account for the smokes and the field: how much
## was composed ahead, how the standing span reads right now.
func compose_ahead_stats() -> Dictionary:
	var span: Array[int] = _compose_ahead_targets()
	var ready: int = 0
	for idx: int in span:
		var game: GameEntry = _visible_games[idx]
		var art_file: String = _face_path_memoized(game)
		var fav: bool = _store != null and _store.is_favorite(game.game_id)
		var pup: bool = game.is_pup_tagged()
		var fkey: String = game.game_id + "|" + art_file + "|" + ("fav" if fav else "") + "|" + ("pup" if pup else "") + _pmh_segment(game)
		var ent: Array = _face_cache_get(fkey)
		if not ent.is_empty() and _face_cache_serves(ent, art_file):
			ready += 1
	return {
		"composed_total": _ca_composed,
		"gate_dropped": _ca_gate_dropped,
		"decode_failed": _ca_decode_failed,
		"raced": _ca_raced,
		"span_faces": span.size(),
		"span_ready": ready,
		"travel_dir": _travel_dir,
		"cap_faces": FACE_CACHE_MAX,
	}


## True when no ahead pass is running (the smokes' rest
## witness; the span's readiness is compose_ahead_stats').
func compose_ahead_idle() -> bool:
	return not _art_ahead_busy


## The fill path's face read (GRADFIX6 items 2+3): the
## READY probe - art that already sits on disk - never the
## paying read. A cold card dresses in its styled title
## card immediately and upgrades when the warmer lands the
## real thing (the panel heal watches for the key change);
## the old read extracted synchronously on this path, which
## is the convicted mechanism behind both the tournie
## first-entry freeze and the serial stall a fast sweep
## outruns. PVLDS_TOURN_NC=coldfill restores the paying
## read so the tournament smoke's first-entry legs can
## fail against it by name.
func _face_path_for(game: GameEntry) -> String:
	if OS.get_environment("PVLDS_TOURN_NC") == "coldfill":
		return game.face_path()
	return game.face_path_ready()


## The blank-face negative control's predicate (see
## _fill_one_face): PVLDS_GRADFIX6_NC=blackface with the
## target game in PVLDS_GF6_NC_TARGET restores the pre-fix
## accept-cache-stamp bookkeeping for that one game.
func _blackface_nc(game: GameEntry) -> bool:
	return OS.get_environment("PVLDS_GRADFIX6_NC") == "blackface" \
		and game.game_id == OS.get_environment("PVLDS_GF6_NC_TARGET")


## Re-derive one card's nameplate + Launch seat from its
## label's live AABB, with the seat's art aspect already
## standing (GRADFIX7 item 1): the plate law's top seat is
## gated on the face kind, and the standing derivation in
## _refresh_card_plate skips a card whose label AABB did not
## change - but the FACE under an unchanging label can change
## kind (a styled card upgrading to art), and a rebuild can
## reset the aspect under an unchanged face. Both paths that
## settle a face's kind - the full fill and the already-
## wearing early return - re-derive through here.
func _rederive_card_plate(idx: int, game: GameEntry) -> void:
	if idx < 0 or idx >= _panel_labels.size() or _panel_labels[idx] == null:
		return
	var fnodes: Dictionary = pool_nodes(game.game_id, "card", pool_seat_for_idx(idx))
	if fnodes.is_empty():
		return
	var fla: AABB = _panel_labels[idx].get_aabb()
	if fla.size.y <= 0.0:
		return
	fnodes["plate_basis_h"] = fla.size.y
	_apply_card_plate(fnodes, fla)


## One card's face: the author shot first (GameEntry's
## ranking), then the shipped fallback chain - rendered
## WITHOUT the art's baked name strip: the nameplate's plate
## + label is the card's name now (the DOME5 geometry put the
## title there), and a second name painted into the art would
## fight it. The favorite star stays inside the rendered
## face, exactly as the shipped art_spec draws it.
## The one-face fill entry every direct caller uses
## (refresh_shot_faces, the X-press re-render, the heal via
## the window worker). GRADFIX16: on the staged path a
## direct ask never pays inline either - the face joins the
## pipeline's queue (at the front: it was asked for by name)
## and lands when the pipeline reaches it, a frame or two
## later. The NC's syncfill path, and the pipeline's own
## stage step, call _fill_one_face_sync directly.
func _fill_one_face(idx: int, gen: int) -> void:
	# PHANTOMFIX Layer 3: a direct ask ALWAYS queues - the
	# old in-stage shortcut ran the fill re-entrantly inside
	# the pipe's own stage step, where its bookkeeping (the
	# shared apply-branch string, the unwrapped cache put)
	# corrupted the stage fill it interrupted. The phantom
	# NC restores the shortcut verbatim.
	if debug_gf16_nc == "syncfill" or (_art_pipe_in_stage and debug_phantom_nc == "phantom"):
		await _fill_one_face_sync(idx, gen)
		return
	# GRADFIX17 telemetry: a direct ask (shot landing, X-press
	# re-render, the heal's window worker) joins the queue.
	if idx >= 0 and idx < _visible_games.size():
		_art_event("fill_direct", {
			"game": _visible_games[idx].game_id, "col": _grid_coord(idx).x,
			"gait": "stepped",
		"roll_dir": _roll_dir, "swing": _swing_active,
		})
	if idx < 0 or idx >= _panels.size():
		return
	if not _art_pipe_queue.has(idx):
		_art_pipe_queue.push_front(idx)
		_art_pipe_dispatch_decodes([idx])
	if not _art_pipe_busy:
		_run_art_pipe()


func _fill_one_face_sync(idx: int, gen: int) -> void:
	if idx < 0 or idx >= _panels.size() or idx >= _visible_games.size():
		return
	if _tourn_board_panel_idx(idx):
		return # the state panel wears its board face (see _fill_tournament_state_faces), never a card face
	var game: GameEntry = _visible_games[idx]
	var quad: ClickableQuad = _panels[idx]
	var art_file: String = _face_path_for(game)
	_face_path_memo[game.game_id] = art_file # every fill refreshes the pipeline filter's memo from its own fresh probe
	var fav: bool = _store != null and _store.is_favorite(game.game_id)
	var pup: bool = game.is_pup_tagged()
	var fkey: String = game.game_id + "|" + art_file + "|" + ("fav" if fav else "") + "|" + ("pup" if pup else "") + _pmh_segment(game)
	if str(_panel_face_key.get(game.game_id, "")) == fkey and _panel_face_bound_key(idx) == fkey:
		# PHANTOMFIX Layer 1: the stamp alone no longer
		# vouches for the face - a styled fallback cached
		# under the art key stamps exactly this key. The
		# standing return stands only when the cache holds
		# no entry for the key (the panel still wears the
		# texture the stamp names; the entry was evicted)
		# or the entry's provenance is this key's art path.
		# An entry that does not serve means the stamp is
		# lying: fall through to a full fill.
		# FIX141: the bound key rides the same gate - the
		# stamp names the game's content, but a SECOND
		# panel of the game (its other challenge row) has
		# bound nothing yet: it falls through to the fill
		# below, whose cache serve binds the standing
		# texture onto THIS quad.
		var standing_face: Array = _face_cache_get(fkey)
		if standing_face.is_empty() or _face_cache_serves(standing_face, art_file):
			_art_apply_branch = "standing" ## GRADFIX17 telemetry (read by the caller's apply wrap)
			# Already wearing exactly this face - but a rebuild
			# since the fill reset this seat's art aspect to 0
			# and re-derived its plate under the styled law, so
			# an art card can be standing with the wrong Launch
			# seat (and a lying aspect) under an honest face.
			# Restore the aspect from the face cache's own record
			# and re-derive the plate before returning.
			if not standing_face.is_empty():
				_panel_art_aspect[idx] = float(standing_face[1])
			_rederive_card_plate(idx, game)
			return
	var tex: Texture2D = null
	var art_aspect: float = 0.0
	var from_art: bool = false
	var cached_face: Array = _face_cache_get(fkey)
	if not cached_face.is_empty() and not _face_cache_serves(cached_face, art_file):
		# PHANTOMFIX Layer 1: the entry's provenance is not
		# this key's art (a styled fallback cached under the
		# art key by a failed art attempt) - it must not
		# serve. Drop it when its texture is unbound; when
		# bound the eviction defers and the genuine render
		# below replaces the entry with its own put.
		_face_cache_evict(fkey)
		cached_face = []
	if not cached_face.is_empty():
		tex = cached_face[0] as Texture2D
		art_aspect = float(cached_face[1])
		from_art = art_aspect > 0.0
		_art_apply_branch = "facecache" ## GRADFIX17 telemetry
		_fc_note_swap() ## FACECACHE: the cache served this face - a pointer swap, no render, no decode
	else:
		if art_file != "":
			var art_tex: Texture2D = null
			var tel_load_t0: int = Time.get_ticks_usec() ## GRADFIX17 telemetry
			if _art_pipe_in_stage:
				# GRADFIX16 staged decode: consume the
				# background decode's Image (texture
				# creation only - the ~2 ms tail), or the
				# decode cache's standing texture. A decode
				# that failed in the background falls
				# through with art_tex null, exactly as a
				# synchronous load failure did.
				_art_decode_mutex.lock()
				var staged_img: Image = _art_decoded_ready.get(art_file, null) as Image
				var staged_failed: bool = _art_decoded_failed.has(art_file)
				if staged_img != null:
					_art_decoded_ready.erase(art_file)
				if staged_failed:
					_art_decoded_failed.erase(art_file)
				_art_decode_mutex.unlock()
				if staged_img != null:
					_art_apply_branch = "staged" ## GRADFIX17 telemetry
					art_tex = TextureFactory.art_texture_from_decoded(art_file, staged_img)
				elif not staged_failed and TextureFactory.art_decode_is_cached(art_file):
					_art_apply_branch = "decodecache" ## GRADFIX17 telemetry
					art_tex = TextureFactory.load_art_texture(art_file)
			else:
				_art_apply_branch = "syncload" ## GRADFIX17 telemetry
				art_tex = TextureFactory.load_art_texture(art_file)
			_art_apply_load_ms = float(Time.get_ticks_usec() - tel_load_t0) / 1000.0 ## GRADFIX17 telemetry
			if art_tex != null:
				art_aspect = float(art_tex.get_width()) / float(art_tex.get_height())
				# FIX162: NO RENDER on the art path — the face
				# is the prepared art texture itself, bound
				# through the card's shader at the tail (the
				# badges are uniforms, applied there). The
				# WART reality gate's new shape: a preparation
				# that yields no texture puts nothing and
				# falls through to the styled card, and the
				# heal retries — a failed capture's dark solid
				# can no longer be cached as a face here,
				# because there is no capture.
				var face_tex: Texture2D = _prepared_face_texture(art_file, art_tex)
				if face_tex != null:
					tex = face_tex
					from_art = true
					if _blackface_nc(game):
						# NC (PVLDS_GRADFIX6_NC=blackface, target in
						# PVLDS_GF6_NC_TARGET): the pre-GRADFIX6
						# bookkeeping restored for one named game -
						# the dark solid accepted as its face,
						# cached and stamped below, so the sweep
						# smoke's dwell leg fails by name.
						tex = TextureFactory.make_solid(Color(0.08, 0.08, 0.12))
		if tex == null:
			# FIX162 (§4.6): the title-kind render door is
			# IDLE-GATED — a composed title render may only
			# START while the drum is at rest (the travel
			# predicate FIX161's frozenmove used). While
			# travelling the face defers unstamped and
			# uncached; the settle guarantee re-issues it at
			# rest. Art faces never reach this door.
			if _swing_active or page_slide_active():
				_fill_deferred_styled = true
				_art_apply_branch = "deferred"
				return
			_art_apply_branch = "styled" if _art_apply_branch == "" else _art_apply_branch + "+styled" ## GRADFIX17 telemetry
			var tel_styled_t0: int = Time.get_ticks_usec() ## GRADFIX17 telemetry
			tex = await _factory.render_texture(RoomSpecs.panel_spec(game, _store, _pinemhi_mark(game)), _panel_face_px)
			_art_apply_render_ms += float(Time.get_ticks_usec() - tel_styled_t0) / 1000.0 ## GRADFIX17 telemetry
			from_art = false
		if gen != _gen:
			return
		if tex != null and (_tex_is_real(tex) or _blackface_nc(game)):
			_fc_note_render(game.game_id, fkey) ## FACECACHE: a composed render served - the count the retention law judges
			_face_cache_put(fkey, tex, art_aspect if from_art else 0.0, art_file if from_art else "")
		elif tex != null:
			# The styled card's own capture failed too: stamp
			# nothing, cache nothing - the placeholder stands
			# and the heal retries (bounded per face key).
			tex = null
	if tex == null:
		return
	_sc_face_assigns += 1 ## OPTIMIZE standing-cost audit (observation only)
	if quad.current_texture() == tex:
		# OPTIMIZE standing-cost cut: a no-op face swap (the
		# new texture IS the standing one) is counted and
		# SKIPPED - the assignment and its renderer write
		# never happen.
		_sc_noop_face_swaps += 1
	else:
		_nb_bind_face(quad, tex, "swap" if _art_apply_branch == "facecache" else "render") ## NEVERBLANK: the one bind door
	_panel_face_key[game.game_id] = fkey
	_stamp_face_bound(idx, fkey) ## FIX141: this panel wears it now (a no-op swap above still counts - the quad wears the texture)
	# The nameplate shows only over an art face: a generated
	# title card carries its own title, and a title under a
	# title would double it.
	if idx < _panel_plates.size() and _panel_plates[idx] != null:
		_panel_plates[idx].visible = from_art
		_panel_labels[idx].visible = from_art
		if OS.get_environment("PVLDS_GRAD_NC") == "noplate":
			# NC seam (graduation smoke): the nameplate
			# removed - the nameplate legs must convict it.
			_panel_plates[idx].visible = false
		if idx == _flip_idx and _flip_t >= 0.5:
			# A face landing under a standing back: the
			# derivation above speaks for the FRONT - the
			# flip's side swap re-asserts the back's claim.
			_apply_flip_side(idx, true)
	# The face has landed. Two power-on debts settle here
	# (the boot fault's halves): a performance that skipped
	# this card for wearing the placeholder retries now - its
	# missed mark clears and its settle clock primes, so the
	# cascade starts on the real face with no input; and a
	# performance already standing on this card bound the
	# face it wore then, so it restarts on the face the card
	# wears now (the candidate logic re-picks the same card -
	# focus never moved).
	if quad == _power_missed:
		_power_missed = null
		if _power_candidate == quad:
			_power_candidate_t = POWER_SETTLE_SEC
	if quad == _power_panel:
		_restore_power("face_arrived")
	_panel_art_aspect[idx] = art_aspect if from_art else 0.0
	_rederive_card_plate(idx, game)
	# FIX162: the face stands — dress the shader (badges +
	# mark from the live truths the key encodes) and bind
	# the card's rest (its backglass) for the undressed
	# state and the power-on's subject discipline.
	_bind_card_rest(idx, game, quad)
	_apply_card_face_state(idx, game)
	if _panel_pop[idx] > 0.0:
		# The card is already popped (focus rested while its
		# face streamed in): force the pop transform to
		# re-apply next frame.
		_panel_pop_applied[idx] = -1.0
		_pop_awake = true ## OPTIMIZE standing-cost cut: a face landing under a popped card wakes the pop loop
	# GRADFIX13 (item 2): this tail used to dress the card's
	# Launch plinth (LAUNCH, or FAILED for the last failed
	# game - the two cached button faces). The plinth is
	# stripped; under the plinth NC the minted button is
	# dressed exactly as before, tournament visibility law
	# included (a challenge card he does not own carries no
	# Launch: there is nothing on it to press - the
	# pick-side of the same law lives in _refresh_window
	# via _tournament_launchable).
	if idx < _panel_launches.size() and _panel_launches[idx] != null:
		var failed: bool = game.game_id == _failed_game_id
		var blabel: String = "FAILED" if failed else "LAUNCH"
		var baccent: bool = not failed
		var bkey: String = blabel + "|" + ("a" if baccent else "p")
		var ltex: Texture2D = _btn_tex_cache.get(bkey) as Texture2D
		if ltex == null:
			ltex = await _factory.render_texture(
				RoomSpecs.button_spec(blabel, baccent), Vector2i(512, 164))
			if gen != _gen:
				return
			if ltex != null:
				_btn_tex_cache[bkey] = ltex
		_panel_launches[idx].set_texture(ltex)
		if _tournament:
			var launchable: bool = _tournament_launchable(idx)
			_panel_launches[idx].visible = launchable
			_panel_launches[idx].pick_enabled = launchable and _mode == "wall"
	# The power-on's subject warms through the warmer now,
	# not here (GRADFIX6 items 2+3): this tail used to call
	# backglass_face_path() - a synchronous extraction on
	# the fill path, one of the convicted first-entry
	# blocks. _prepare_power_subject reads the ready probe
	# and asks the warmer forward when it is cold.


## A shot landed for a game (Main's ShotFetcher): if its card
## stands in the standing view and inside the window, its
## face re-fills - the face key changed under it, so the card
## swaps the fallback it wore for the author shot.
func refresh_shot_faces(game: GameEntry) -> void:
	if game == null:
		return
	_face_path_memo.erase(game.game_id) # the shot changed this game's art path; the fill below re-memoizes it fresh
	var idx: int = _visible_games.find(game)
	if idx < 0 or idx >= _panels.size():
		return
	if _panel_window_lo < 0:
		return
	var c: int = _grid_coord(idx).x
	if c < _panel_window_lo or c > _panel_window_hi:
		return
	# FIX132: a weekly board panel wears its face from
	# the state-face fill, never the card-face pipeline -
	# a contest shot landing heals it through that door.
	if _tourn_board_panel_idx(idx):
		_fill_tournament_state_faces(_gen)
		return
	_fill_one_face(idx, _gen)


## FIX135: a landed CONTEST shot re-fills the weekly board
## faces on the standing wall. Main calls this when a shot
## arrival's URL is one of the standing contests' own: the
## arrival rides a fetch-only entry that stands in no view,
## so refresh_shot_faces (keyed on the visible game) can
## never find it - the board fill is the only door.
func refresh_pinemhi_board_faces() -> void:
	if _tournament:
		_fill_tournament_state_faces(_gen)


## The panel-face heal (GRADFIX6 item 2 - the GRADFIX4
## companions' heal discipline, extended to the cards
## themselves, which the original heal left out): once per
## BOARD_TEX_RETRY_MS, walk the standing window's panels
## and re-issue the fill for any face that is not honestly
## standing:
##   - the face key the ready probe computes differs from
##     the stamped key (the warmer landed the extraction,
##     or the shot arrived without a refresh hook) - refill
##     (an upgrade, never charged against the retry budget);
##   - the standing texture is unreal (the placeholder, or
##     a fallback solid that got applied before the reality
##     gate existed in a render race) - restamp and refill,
##     bounded per face key;
##   - the card wears its styled card over art that was
##     ready all along but whose RENDER captured empty -
##     evict the cached styled face and retry the art
##     render, bounded per face key (BOARD_TEX_MAX_RETRIES)
##     so a persistently failing capture settles on the
##     styled card instead of spinning.
## The heal NEVER renders itself: the factory is a serial
## resource driven by the window-fill worker, and a second
## concurrent fill source can starve the worker's pass (the
## first grad run of this round wedged exactly there -
## three faces never filled). The heal only clears the
## bookkeeping that stands in the worker's way and asks
## for a pass; the worker's key checks make the pass cheap
## for every honest face.
func _heal_panel_faces() -> void:
	if _compose_frozenmove_travelling():
		return ## FIX161: the heal parks while the drum travels - no retries spent, no pass asked; it sweeps again at rest
	if _panel_window_lo < 0 or _panels.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	if now - _face_heal_msec < BOARD_TEX_RETRY_MS:
		return
	_face_heal_msec = now
	var tel_heal_t0: int = Time.get_ticks_usec() ## GRADFIX17 telemetry: the sweep's own cost + findings
	var tel_mismatch: Array = []
	var tel_unreal: Array = []
	var needs_pass: bool = false
	for idx: int in range(_panels.size()):
		if idx >= _visible_games.size():
			continue
		var cc: int = _grid_coord(idx).x
		if cc < _panel_window_lo or cc > _panel_window_hi:
			continue
		if _tourn_board_panel_idx(idx):
			continue # state panels wear board faces, not card faces
		var game: GameEntry = _visible_games[idx]
		var quad: ClickableQuad = _panels[idx]
		var tex: Texture2D = quad.current_texture()
		var stamped: String = str(_panel_face_key.get(game.game_id, ""))
		var art_file: String = _face_path_for(game)
		var fav: bool = _store != null and _store.is_favorite(game.game_id)
		var pup: bool = game.is_pup_tagged()
		var want_key: String = game.game_id + "|" + art_file + "|" + ("fav" if fav else "") + "|" + ("pup" if pup else "") + _pmh_segment(game)
		if stamped != want_key:
			# GRADFIX17 (item 1): correct the pipeline
			# filter's memo from this fresh probe before
			# asking for the pass. The memo is only ever
			# rewritten by a fill, and the enqueue filter
			# spends the pass budget by the memo - so a
			# face whose art landed after its memo was
			# written (the extraction chain, a pair's On
			# half, a landed shot the refresh hook missed)
			# was judged "standing" by the filter forever:
			# the heal asked, the pipeline refused, and
			# the card stood dark for good. With the memo
			# corrected, the pass the heal asks for below
			# can finally spend itself on this face.
			if debug_gf17_nc != "noguarantee":
				_face_path_memo[game.game_id] = art_file
			needs_pass = true # an upgrade is ready (or the face never landed); never budget-charged
			tel_mismatch.append(game.game_id) ## GRADFIX17 telemetry
		elif tex == null or tex == _placeholder_tex or not _tex_is_real(tex):
			tel_unreal.append(game.game_id) ## GRADFIX17 telemetry
			# Stamped as this face, yet not honestly standing
			# (a rebuild re-dressed the pooled panel, a race):
			# clear the stamp so the worker re-renders it,
			# bounded per face key.
			var rkey: String = game.game_id + "|" + want_key
			var spent: int = int(_face_heal_retries.get(rkey, 0))
			if spent < BOARD_TEX_MAX_RETRIES:
				_face_heal_retries[rkey] = spent + 1
				_panel_face_key.erase(game.game_id)
				needs_pass = true
		elif art_file != "" and _panel_art_aspect[idx] <= 0.0:
			# The styled card stands over ready art: its art
			# render captured empty at fill time. Evict the
			# cached styled face and retry the art render,
			# bounded; then the styled card stands for good.
			var rkey: String = game.game_id + "|" + art_file
			var spent: int = int(_face_heal_retries.get(rkey, 0))
			if spent < BOARD_TEX_MAX_RETRIES:
				_face_heal_retries[rkey] = spent + 1
				_face_cache_evict(stamped)
				_panel_face_key.erase(game.game_id)
				needs_pass = true
	# GRADFIX17 telemetry: every sweep that asks for a pass,
	# and any sweep whose own probe walk costs real time -
	# the heal reads fresh filesystem probes for all 63
	# window faces, so its cost belongs in the log by name.
	var tel_heal_ms: float = float(Time.get_ticks_usec() - tel_heal_t0) / 1000.0
	if needs_pass or tel_heal_ms >= 8.0:
		_art_event("heal", {
			"col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1,
			"gait": "stepped",
		"roll_dir": _roll_dir, "swing": _swing_active,
			"needs_pass": needs_pass, "cost_ms": tel_heal_ms,
			"mismatch": tel_mismatch, "unreal": tel_unreal,
		})
	if needs_pass:
		_request_window_fill()


## The landing guarantee's settle audit (GRADFIX17 item 1):
## armed the frame travel ends (see _update_pop), it sweeps
## the standing window on the heal's cadence and re-issues
## every face that is not honestly standing, until a fresh
## census reads zero missing or the heal's own bounds say
## the face has had its retries. Per face it applies the
## heal's three tests with ONE addition - the memo
## correction that is this round's conviction: the pipeline
## filter judges by _face_path_memo, which a fill alone
## rewrites, so any face whose ready path changed after its
## memo was written (extraction landed, pair On appeared,
## shot arrived off-window) was permanently filtered out of
## every pass the heal requested. The audit (and the heal's
## first branch, above) rewrites the memo from the fresh
## probe, so the requested pass can reach the face. Bounds,
## consonant with the heal laws: key-changed re-issues are
## never budget-charged (an upgrade, not a retry); unreal
## stamps and styled-over-art retries spend the same
## per-key BOARD_TEX_MAX_RETRIES budget the heal spends;
## the audit itself disarms after GF17_AUDIT_MAX_RUNS sweeps
## on one settle, so a persistently failing capture settles
## on its styled card instead of spinning. The fallback
## solid is never stamped as a real face (the fill's
## reality gate is untouched), and nothing here runs while
## the drum travels - the GF16 travel law stands.
const GF17_AUDIT_MAX_RUNS: int = 40

func _guarantee_audit() -> void:
	if _compose_frozenmove_travelling():
		return ## FIX161: the settle audit parks while the drum travels (it stays armed; travel's falling edge is its home ground anyway)
	if debug_gf17_nc == "noguarantee":
		_gf17_audit_armed = false
		return
	if _panel_window_lo < 0 or _panels.is_empty():
		_gf17_audit_armed = false
		return
	var now: int = Time.get_ticks_msec()
	if now - _gf17_audit_msec < BOARD_TEX_RETRY_MS:
		return
	_gf17_audit_msec = now
	_gf17_audit_runs += 1
	var missing: int = 0
	var actionable: bool = false
	var needs_pass: bool = false
	for idx: int in range(_panels.size()):
		if idx >= _visible_games.size():
			continue
		var cc: int = _grid_coord(idx).x
		if cc < _panel_window_lo or cc > _panel_window_hi:
			continue
		if _tourn_board_panel_idx(idx):
			continue # state panels wear board faces, not card faces
		var game: GameEntry = _visible_games[idx]
		var quad: ClickableQuad = _panels[idx]
		var tex: Texture2D = quad.current_texture()
		var stamped: String = str(_panel_face_key.get(game.game_id, ""))
		var art_file: String = _face_path_for(game)
		var fav: bool = _store != null and _store.is_favorite(game.game_id)
		var pup: bool = game.is_pup_tagged()
		var want_key: String = game.game_id + "|" + art_file + "|" + ("fav" if fav else "") + "|" + ("pup" if pup else "") + _pmh_segment(game)
		if stamped != want_key:
			missing += 1
			actionable = true
			_face_path_memo[game.game_id] = art_file # the correction (see above)
			needs_pass = true # an upgrade is ready; never budget-charged
		elif tex == null or tex == _placeholder_tex or not _tex_is_real(tex):
			missing += 1
			var rkey: String = game.game_id + "|" + want_key
			var spent: int = int(_face_heal_retries.get(rkey, 0))
			if spent < BOARD_TEX_MAX_RETRIES:
				actionable = true
				_face_heal_retries[rkey] = spent + 1
				_panel_face_key.erase(game.game_id)
				_face_path_memo[game.game_id] = art_file
				needs_pass = true
		elif art_file != "" and _panel_art_aspect[idx] <= 0.0:
			missing += 1
			var rkey: String = game.game_id + "|" + art_file
			var spent: int = int(_face_heal_retries.get(rkey, 0))
			if spent < BOARD_TEX_MAX_RETRIES:
				actionable = true
				_face_heal_retries[rkey] = spent + 1
				_face_cache_evict(stamped)
				_panel_face_key.erase(game.game_id)
				_face_path_memo[game.game_id] = art_file
				needs_pass = true
	if needs_pass:
		_request_window_fill()
	if missing == 0 or not actionable or _gf17_audit_runs >= GF17_AUDIT_MAX_RUNS:
		_gf17_audit_armed = false
		_gf17_audit_runs = 0
		_on_settle_audit_complete(missing)


## OPTIMIZE round: a settle audit completed (census zero, or
## its budget spent). Two things land here, in order: the
## settle_audit telemetry record - dress_ms is the audit's
## own dress latency, travel end -> census zero (the measure
## GF19 kept as costume_dress; -1 when the budget spent with
## faces still missing) - carrying the residency the settle
## landed under; and, on a clean census only, the eviction
## account. FACECACHE: the account no longer evicts by
## distance (see _evict_after_settle); under the
## debug_opt_nc="evictvis" seam it instead eats the
## window's faces, so the landing census that follows in
## the same settle reads them missing.
func _on_settle_audit_complete(missing: int) -> void:
	var dress_ms: float = -1.0
	if missing == 0 and _settle_travel_end_msec > 0:
		dress_ms = float(Time.get_ticks_msec() - _settle_travel_end_msec)
	var gauge: Dictionary = residency_stats()
	var fields: Dictionary = _telemetry_context()
	fields["event"] = "settle_audit"
	fields["dress_ms"] = dress_ms
	fields["missing"] = missing
	fields["resident_faces"] = int(gauge["resident_faces"])
	fields["resident_bytes"] = int(gauge["resident_bytes"])
	_telemetry_record("settle_audit", fields)
	_settle_travel_end_msec = 0
	if missing == 0 or debug_opt_nc == "evictvis":
		_evict_after_settle()


## FACECACHE round: the eviction pass, reunited. The
## OPTIMIZE round's pass dropped every resident face
## outside the drawn window +/- EVICT_MARGIN_COLS columns
## and cleared those panels' stamps and textures with it -
## distance eviction, and the convicted half of the field
## log's re-render churn (the OPTIMIZE field session
## evicted ~480 faces across 31 settles while residency
## never once reached the 108 cap, so every scroll away
## and back was a fresh ~33 ms composed render and the
## cache branch never fired once in 1,297 applies). That
## law is DELETED. A card leaving the window now drops
## nothing: not its composed texture, not its panel's
## dress, not its stamp, not its decoded image. The only
## evictions left in the building are cap pressure (the
## LRU inside _face_cache_put) and the heal's single-key
## force-evict on its art retry (whose retry render then
## replaces the entry - the cache lives BELOW the GF17
## guarantee, never above it). What remains here is the
## settle-time ACCOUNT: the evict telemetry record still
## lands on a clean census, reporting the cap drops since
## the last record and the residency the settle landed
## under, so the log keeps the shape its readers know.
## The debug_opt_nc="evictvis" seam keeps its meaning by
## restoring the offence against the standing window
## itself: window faces are dropped from the cache and
## their panels cleared, so the landing census that
## follows in the same settle reads them missing and the
## leg fails by name.
func _evict_after_settle() -> void:
	var evicted: int = 0
	if debug_opt_nc == "evictvis":
		if _panel_window_lo < 0:
			return
		for idx: int in range(_panels.size()):
			if idx >= _visible_games.size():
				continue
			var cc: int = _grid_coord(idx).x
			if cc < _panel_window_lo or cc > _panel_window_hi:
				continue
			if _tourn_board_panel_idx(idx):
				continue # state panels wear board faces, not card faces
			var game: GameEntry = _visible_games[idx]
			var stamped: String = str(_panel_face_key.get(game.game_id, ""))
			if stamped == "":
				continue
			_face_cache_evict(stamped)
			_panel_face_key.erase(game.game_id)
			_face_path_memo.erase(game.game_id)
			evicted += 1
			if _panels[idx].current_texture() != _placeholder_tex:
				_panels[idx].set_texture(_placeholder_tex)
			if idx < _panel_art_aspect.size():
				_panel_art_aspect[idx] = 0.0
		_evicted_total += evicted
		_fc_evict_reported = _evicted_total
	else:
		evicted = _evicted_total - _fc_evict_reported
		_fc_evict_reported = _evicted_total
	_fc_sync_footer()
	var gauge2: Dictionary = residency_stats()
	var fields: Dictionary = _telemetry_context()
	fields["event"] = "evict"
	fields["evicted_faces"] = evicted
	fields["resident_faces"] = int(gauge2["resident_faces"])
	fields["resident_bytes"] = int(gauge2["resident_bytes"])
	_telemetry_record("evict", fields)


## Per-panel face state for the smokes (the sweep driver's
## instrumentation): for every panel in the standing
## window, what its face honestly is right now.
func face_state() -> Array:
	var out: Array = []
	if _panel_window_lo < 0:
		return out
	for idx: int in range(_panels.size()):
		if idx >= _visible_games.size():
			continue
		var cc: int = _grid_coord(idx).x
		if cc < _panel_window_lo or cc > _panel_window_hi:
			continue
		var quad: ClickableQuad = _panels[idx]
		var tex: Texture2D = quad.current_texture()
		out.append({
			"idx": idx,
			"game_id": _visible_games[idx].game_id,
			"title": _visible_games[idx].title,
			"col": cc,
			"key_stamped": _panel_face_key.has(_visible_games[idx].game_id),
			"nc_blanked": _nc_costume_saved.has(idx), ## debug_opt_nc="costume" seam only: this face currently wears the blank swap
			"tex_w": tex.get_width() if tex != null else 0,
			"is_placeholder": tex != null and tex == _placeholder_tex,
			"is_unreal": tex == null or tex == _placeholder_tex or not _tex_is_real(tex),
			"from_art": _panel_art_aspect[idx] > 0.0 if idx < _panel_art_aspect.size() else false,
		})
	return out


## GRADFIX17 (item 1) harness census: for every panel in the
## standing window, whether its face is honestly landed, judged
## by a FRESH probe (the heal's read - never the pipeline's
## memo): a face counts missing when its texture is not real,
## when the fresh face key differs from the stamped key (art
## became ready after the stamp - an upgrade owed), or when
## ready art exists but the standing face is the styled card
## (its art render never landed). A game with no ready art
## whose styled card stands honestly is NOT missing. Returns
## {"total": int, "missing": Array[String] of titles}.
func landing_census() -> Dictionary:
	var missing: Array[String] = []
	var total: int = 0
	var streamed: int = 0 ## OPTIMIZE: stream-ahead is deleted; the key stands at 0 for census readers
	if _panel_window_lo < 0:
		return {"total": 0, "missing": missing, "streamed": 0}
	for idx: int in range(_panels.size()):
		if idx >= _visible_games.size():
			continue
		var cc: int = _grid_coord(idx).x
		if cc < _panel_window_lo or cc > _panel_window_hi:
			continue
		if _tourn_board_panel_idx(idx):
			continue # state panels wear board faces, not card faces
		total += 1
		var game: GameEntry = _visible_games[idx]
		var quad: ClickableQuad = _panels[idx]
		var tex: Texture2D = quad.current_texture()
		var fresh_key: String = _face_key_for(idx)
		var stamped: String = str(_panel_face_key.get(game.game_id, ""))
		var art_ready: bool = fresh_key.split("|").size() > 1 and fresh_key.split("|")[1] != ""
		var from_art: bool = idx < _panel_art_aspect.size() and _panel_art_aspect[idx] > 0.0
		if tex == null or tex == _placeholder_tex or not _tex_is_real(tex):
			missing.append(game.title)
		elif stamped != fresh_key:
			missing.append(game.title)
		elif art_ready and not from_art:
			missing.append(game.title)
	return {"total": total, "missing": missing, "streamed": streamed}


## The state row's fill (the Tournament redesign): when the
## view is a single state panel - no key, a failed fetch, no
## live challenges - that panel wears the state face at the
## board's size. Challenge panels are cards now and dress
## through _fill_one_face; a challenge's scoreboard stands
## on its card's back (the flip - see _render_card_back).
func _fill_tournament_state_faces(gen: int) -> void:
	# FIX136: coalesced like the board fill. Every rebuild
	# used to start its own parallel pass, and the passes
	# stacked duplicate captures of the same few faces in
	# the serial factory queue - worst exactly at entry,
	# where the pushes rebuild several times in seconds. A
	# request landing mid-pass now marks dirty and returns;
	# the pass's end re-runs once at the standing gen if it
	# was dirtied. A caller that awaits this still awaits
	# the pass it started (or returns promptly when its
	# request was coalesced into the dirty re-run).
	if _state_fill_busy:
		_state_fill_dirty = true
		return
	_state_fill_busy = true
	await _run_state_face_pass(gen)
	_state_fill_busy = false
	if _state_fill_dirty:
		_state_fill_dirty = false
		_fill_tournament_state_faces(_gen)


func _run_state_face_pass(gen: int) -> void:
	for i: int in range(_panels.size()):
		var row: Dictionary = _tournament_rows[i]
		var kind: String = str(row.get("kind", ""))
		if kind != "state" and kind != "pinemhi" and kind != "pinemhi_sep":
			continue
		var quad: ClickableQuad = _panels[i]
		# PINEMHI2: a weekly row renders its contest's board
		# face (or the PINemHi failure face when its contest
		# is empty); the state row's face is unchanged.
		# FIX132: the separator row renders its own face
		# through the same door (pinemhi_board_spec_for).
		var spec: Dictionary = {}
		if kind == "pinemhi" or kind == "pinemhi_sep":
			spec = pinemhi_board_spec_for(i)
		else:
			spec = RoomSpecs.tournament_state_spec(row.get("lines", []))
		var tex: Texture2D = await _factory.render_texture(spec, RoomSpecs.board_face_px())
		if gen != _gen:
			return
		# GRADFIX15 (item 1): the state face is a board face -
		# only a real capture stamps; a fallback landing leaves
		# the panel's clear texture standing (invisible).
		if _tex_is_real(tex):
			quad.set_texture(tex)
		_panel_art_aspect[i] = 0.0
		if i < _panel_launches.size() and _panel_launches[i] != null:
			var lq: ClickableQuad = _panel_launches[i]
			var owned: bool = str(row.get("kind", "")) == "challenge" and bool(row.get("owned", false))
			lq.visible = owned
			lq.pick_enabled = owned and _mode == "wall"
			if owned:
				var ltex: Texture2D = _btn_tex_cache.get("LAUNCH|a") as Texture2D
				if ltex == null:
					ltex = await _factory.render_texture(
						RoomSpecs.button_spec("LAUNCH", true), Vector2i(512, 164))
					if gen != _gen:
						return
					if ltex != null:
						_btn_tex_cache["LAUNCH|a"] = ltex
				lq.set_texture(ltex)


## Smoke support (the tournament layout legs): render one
## board spec fresh and report its layout in both spaces -
## the face's own row/footer rects (face pixels, from
## CardFace's measured controls) and the same rects converted
## into panel space, alongside the Launch button's panel-
## space rect, so a leg can assert the button and the text
## never share ground. Panel space: metres, origin at the
## panel centre, +x right, +y up, Rect2 position = min corner.
func board_layout_probe(spec: Dictionary) -> Dictionary:
	var tex: Texture2D = await _factory.render_texture(spec, RoomSpecs.board_face_px())
	var m: Dictionary = _factory.face_board_metrics()
	var psize: Vector2 = RoomSpecs.board_panel_size()
	var face_size: Vector2 = m.get("face_size", Vector2(RoomSpecs.board_face_px()))
	var rows_out: Array = []
	for rv: Variant in (m.get("rows", []) as Array):
		var rd: Dictionary = (rv as Dictionary).duplicate()
		rd["panel_rect"] = _face_rect_to_panel(rd["rect"], face_size, psize)
		if rd.has("score_rect"):
			rd["score_panel_rect"] = _face_rect_to_panel(rd["score_rect"], face_size, psize)
		rows_out.append(rd)
	var out: Dictionary = {"texture": tex, "rows": rows_out, "panel_size": psize}
	if m.has("footer"):
		out["footer_panel_rect"] = _face_rect_to_panel(m["footer"], face_size, psize)
		out["footer_face_rect"] = m["footer"] ## GRADFIX10: the plinth in face space too - the ink legs exclude it from the content ink (it is furniture, not content)
	var ly: float = RoomSpecs.board_launch_y()
	out["launch_rect"] = Rect2(
		Vector2(-PANEL_LAUNCH_SIZE.x * 0.5, ly - PANEL_LAUNCH_SIZE.y * 0.5), PANEL_LAUNCH_SIZE)
	return out


## One face-space rect (pixels, origin top-left, +y down)
## in panel space (metres, origin centre, +y up, min-corner
## position) - the two spaces the layout legs compare in.

## ------------------------------------------------------ standing boards (GRADFIX7 item 2)

## A challenge's standing-board content key: the key the
## retired tournie flip back used - content identity plus
## the boards' fetch stamp and the player, so a boards
## refresh re-renders the board under its new key.
func _tournament_board_key(idx: int) -> String:
	if idx < 0 or idx >= _tournament_rows.size():
		return ""
	var row: Dictionary = _tournament_rows[idx] as Dictionary
	if str(row.get("kind", "")) != "challenge":
		return ""
	var ch: WovpChallenge = row["challenge"] as WovpChallenge
	if ch == null:
		return ""
	var pair_state: String = "none"
	if bool(row.get("owned", false)):
		pair_state = "owned" if bool(row.get("build_owned", false)) else "diff"
	# NEXTROUND (item 4): the board's PINemHi best line is
	# part of its content, so the best's identity rides the
	# key - a changed best re-renders the board.
	var pb: Dictionary = _pinemhi_bests.get(PinemhiScores.challenge_key(ch.table_name), {}) as Dictionary
	var pb_state: String = "" if pb.is_empty() else str(pb.get("score_text", ""))
	return "board|" + ch.challenge_id + "|" + str(_wovp_fetched_at) + "|" + _wovp_user_id \
		+ "|" + pair_state + ("|pb:" + pb_state if pb_state != "" else "")


## Seat the standing boards for the standing Tournament
## view: one pooled node per challenge, in its pair's outer
## slot at the board's own size, flush (seat_y 0 - no tilt,
## no radial offset, no companion shift), wearing the
## placeholder until its texture lands asynchronously.
func _seat_tournament_boards() -> void:
	for idx: int in range(_visible_games.size()):
		if _tourn_board_panel_idx(idx):
			_board_nodes.append(null) # state and PINemHi weekly rows wear the board on their own panel - no companion quad
			_board_base_pos.append(Vector3.ZERO)
			_board_pop_dir.append(Vector3.ZERO)
			continue
		var row: Dictionary = _tournament_rows[idx] as Dictionary
		var ch: WovpChallenge = row["challenge"] as WovpChallenge
		if ch == null:
			_board_nodes.append(null)
			_board_base_pos.append(Vector3.ZERO)
			_board_pop_dir.append(Vector3.ZERO)
			continue
		var cid: String = ch.challenge_id
		var entry: Dictionary = _board_pool.get(cid, {}) as Dictionary
		var root: MeshInstance3D = entry.get("root") as MeshInstance3D
		var mat: StandardMaterial3D = entry.get("mat") as StandardMaterial3D
		if root == null or mat == null:
			root = MeshInstance3D.new()
			root.name = "TournBoard"
			var qm: QuadMesh = QuadMesh.new()
			qm.size = RoomSpecs.board_panel_size()
			root.mesh = qm
			mat = StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_texture = clear_tex() ## GRADFIX15: not yet rendered = invisible, never a dark slab
			root.material_override = mat
			entry = {"root": root, "mat": mat}
			_board_pool[cid] = entry
		if root.get_parent() != _wall:
			_wall.add_child(root)
		var bc: Vector2i = _board_coord(idx)
		root.transform = _card_transform_at(bc.x, bc.y)
		_board_base_pos.append(root.transform.origin)
		_board_pop_dir.append(root.transform.basis.z.normalized())
		root.visible = true
		var key: String = _tournament_board_key(idx)
		var book: Dictionary = _board_book.get(cid, {}) as Dictionary
		if book.is_empty():
			book = {"key": "", "tex_key": "", "tex_real": false, "render_key": "",
				"retry_key": "", "retries": 0, "retry_msec": 0}
			_board_book[cid] = book
		if str(book.get("key", "")) != key:
			book["key"] = key
			book["render_key"] = ""
			book["retry_key"] = ""
			book["retries"] = 0
			book["retry_msec"] = 0
			if _board_tex_cache.has(key):
				mat.albedo_texture = _board_tex_cache[key] as Texture2D
				book["tex_key"] = key
				book["tex_real"] = true
			else:
				mat.albedo_texture = clear_tex() ## GRADFIX15: no face yet - the board stands invisible
				book["tex_key"] = ""
				book["tex_real"] = false
		elif bool(book.get("tex_real", false)) and _board_tex_cache.has(key):
			mat.albedo_texture = _board_tex_cache[key] as Texture2D
		_board_nodes.append(root)


## Ask for a board fill pass (coalesced, like the window
## fill): the pass renders each standing board whose texture
## is not already honestly standing, through the serial
## TextureFactory. Never awaited by the seat/rebuild path.
func _request_tournament_board_fill() -> void:
	if not _tournament:
		return
	if _board_fill_busy:
		_board_fill_dirty = true
		return
	_run_tournament_board_fill()


func _run_tournament_board_fill() -> void:
	_board_fill_busy = true
	_board_fill_dirty = false
	var gen: int = _gen
	for idx: int in range(_visible_games.size()):
		if gen != _gen:
			break
		await _render_tournament_board(idx)
	_board_fill_busy = false
	# FIX136: the re-run no longer requires the pass's gen to
	# still stand. A request that landed mid-pass came from
	# the NEWER rebuild - dropping its re-run because the gen
	# moved (the very thing the request announced) left the
	# newer wall's boards unrendered with no request pending
	# anywhere. The re-run reads the standing gen at its own
	# start, like every other coalesced fill.
	if _board_fill_dirty and _tournament:
		_run_tournament_board_fill()


## Render ONE standing board (the standing-board render
## function): its spec is RoomSpecs.tournament_board_spec,
## rendered at RoomSpecs.board_face_px() - the seam-
## respecting size, NOT the flip path's BOARD_FACE_PX
## constant - with the spine side toward its card ("right"
## for a board standing on the left, "left" for one on the
## right; "" is NOT "no spine" - CardFace treats every
## non-"left" spine as right, so the explicit value is the
## law). The solidboard NC's bite lives HERE now (it lived
## in _render_card_back, which no longer serves the
## Tournament Room): a solidboard render lands the factory's
## fallback solid and counts it as the board, so the
## blank-board legs fail by name.
func _render_tournament_board(idx: int) -> void:
	if not _tournament or idx < 0 or idx >= _tournament_rows.size() or idx >= _board_nodes.size():
		return
	if _tourn_board_panel_idx(idx):
		return # state and PINemHi weekly rows carry no companion board - their faces live on their own panels
	var row: Dictionary = _tournament_rows[idx] as Dictionary
	var ch: WovpChallenge = row["challenge"] as WovpChallenge
	if ch == null:
		return
	var cid: String = ch.challenge_id
	var key: String = _tournament_board_key(idx)
	if key == "":
		return
	var book: Dictionary = _board_book.get(cid, {}) as Dictionary
	if book.is_empty():
		return
	if str(book.get("tex_key", "")) == key and bool(book.get("tex_real", false)):
		return
	if str(book.get("render_key", "")) == key:
		return
	if _board_tex_cache.has(key):
		var cached: Texture2D = _board_tex_cache[key] as Texture2D
		var cnode: MeshInstance3D = _board_nodes[idx] as MeshInstance3D
		if cnode != null:
			var cmat: StandardMaterial3D = cnode.material_override as StandardMaterial3D
			if cmat != null:
				cmat.albedo_texture = cached
		book["tex_key"] = key
		book["tex_real"] = true
		return
	book["render_key"] = key
	book["attempt_key"] = key ## FIX136: a render was attempted under this key (the heal's budget reads it)
	var spec: Dictionary = RoomSpecs.tournament_board_spec(
		ch, bool(row.get("owned", false)), _wovp_user_id, int(Time.get_unix_time_from_system()),
		bool(row.get("build_owned", false)),
		_pinemhi_bests.get(PinemhiScores.challenge_key(ch.table_name), {}) as Dictionary) ## READOUT: the board no longer names the submit command - the hint's one home is the tournie plate's controls line
	var bc: Vector2i = _board_coord(idx)
	var cc: Vector2i = _grid_coord(idx)
	spec["spine_side"] = "right" if bc.x < cc.x else "left"
	var tex: Texture2D = await _factory.render_texture(spec, RoomSpecs.board_face_px())
	if str(book.get("render_key", "")) == key:
		book["render_key"] = ""
	if not _tournament or idx >= _tournament_rows.size() or idx >= _board_nodes.size() or _tourn_state_idx(idx):
		return
	var row2: Dictionary = _tournament_rows[idx] as Dictionary
	var ch2: WovpChallenge = row2["challenge"] as WovpChallenge
	if ch2 == null or ch2.challenge_id != cid or _tournament_board_key(idx) != key:
		return
	if tex == null:
		return
	var real: bool = _tex_is_real(tex)
	if debug_gf4_nc == "solidboard" and real:
		tex = TextureFactory.make_solid(Color(0.055, 0.055, 0.095))
		real = true
	if real:
		_board_tex_cache[key] = tex
	# GRADFIX15 (item 1): only a REAL capture is ever stamped
	# on a board. A render that lands the factory's fallback
	# solid leaves the board standing on its clear texture
	# (invisible) and the book's tex_real false, so the heal
	# re-issues it (bounded) - the fallback never stands as a
	# dark slab dressed as a board.
	var node: MeshInstance3D = _board_nodes[idx] as MeshInstance3D
	if node != null:
		var mat: StandardMaterial3D = node.material_override as StandardMaterial3D
		if mat != null and real:
			mat.albedo_texture = tex
	book["key"] = key
	book["tex_key"] = key
	book["tex_real"] = real


## The standing-board heal (GRADFIX6 discipline, N slots):
## once per BOARD_TEX_RETRY_MS, sweep the standing boards
## and re-issue renders for any whose texture is missing or
## unreal - bounded at BOARD_TEX_MAX_RETRIES per key, per
## board. A key change under a standing board (set_wovp_data
## landing while the Tournament Room stands) resets that
## board to the placeholder and re-renders under the new key.
func _heal_tournament_boards() -> void:
	if not _tournament or _board_nodes.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	if now - _board_heal_msec < BOARD_TEX_RETRY_MS:
		return
	_board_heal_msec = now
	var needs_pass: bool = false
	for idx: int in range(_board_nodes.size()):
		if idx >= _tournament_rows.size() or _tourn_board_panel_idx(idx):
			continue
		var row: Dictionary = _tournament_rows[idx] as Dictionary
		var ch: WovpChallenge = row["challenge"] as WovpChallenge
		if ch == null:
			continue
		var book: Dictionary = _board_book.get(ch.challenge_id, {}) as Dictionary
		if book.is_empty():
			continue
		var key: String = _tournament_board_key(idx)
		if str(book.get("key", "")) != key:
			book["key"] = key
			book["tex_key"] = ""
			book["tex_real"] = false
			book["render_key"] = ""
			book["attempt_key"] = ""
			book["retry_key"] = ""
			book["retries"] = 0
			book["retry_msec"] = 0
			var hnode: MeshInstance3D = _board_nodes[idx] as MeshInstance3D
			if hnode != null:
				var hmat: StandardMaterial3D = hnode.material_override as StandardMaterial3D
				if hmat != null:
					hmat.albedo_texture = clear_tex() ## GRADFIX15: a re-keyed board stands invisible until its face lands
			needs_pass = true
			continue
		if str(book.get("tex_key", "")) == key and bool(book.get("tex_real", false)):
			continue
		if str(book.get("render_key", "")) != "":
			continue
		if str(book.get("attempt_key", "")) != key:
			# FIX136: no render has been attempted under this
			# key yet - the board is not failed, it is QUEUED
			# behind the one serial factory. Ask for a pass
			# WITHOUT spending the retry budget: the budget
			# bounds re-renders of captures that were attempted
			# and still left the board unreal. On a slow GPU
			# the queue alone used to burn all five retries
			# (one per heal sweep) while the first board's
			# capture crawled, abandoning the rest for good.
			needs_pass = true
			continue
		if str(book.get("retry_key", "")) != key:
			book["retry_key"] = key
			book["retries"] = 0
		if int(book.get("retries", 0)) >= BOARD_TEX_MAX_RETRIES:
			continue
		if now - int(book.get("retry_msec", 0)) < BOARD_TEX_RETRY_MS:
			continue
		book["retry_msec"] = now
		book["retries"] = int(book.get("retries", 0)) + 1
		needs_pass = true
	if needs_pass:
		_request_tournament_board_fill()


## Smoke support: the standing boards' state (flip_state()'s
## analogue for GRADFIX7 item 2) - per row, its card's coord,
## its board's coord and side, whether the board stands
## visible, its size and seat, and its texture bookkeeping.
func board_state() -> Array:
	var out: Array = []
	for idx: int in range(_visible_games.size()):
		var cc: Vector2i = _grid_coord(idx)
		if not _tournament or _tourn_board_panel_idx(idx):
			out.append({
				"idx": idx, "challenge_id": "", "card_coord": cc,
				"board_coord": Vector2i(-1, -1), "side": "",
				"board_visible": false, "board_size": RoomSpecs.board_panel_size(),
				"seat_y": 0.0, "texture": null, "texture_real": false,
				"standing_key": "", "texture_key": "",
			})
			continue
		var row: Dictionary = _tournament_rows[idx] as Dictionary
		var ch: WovpChallenge = row["challenge"] as WovpChallenge
		var cid: String = ch.challenge_id if ch != null else ""
		var bc: Vector2i = _board_coord(idx)
		var node: MeshInstance3D = _board_nodes[idx] as MeshInstance3D if idx < _board_nodes.size() else null
		var standing_size: Vector2 = RoomSpecs.board_panel_size()
		if node != null and node.mesh is QuadMesh:
			standing_size = (node.mesh as QuadMesh).size
		var tex: Texture2D = null
		if node != null:
			var mat: StandardMaterial3D = node.material_override as StandardMaterial3D
			if mat != null:
				tex = mat.albedo_texture
		var book: Dictionary = _board_book.get(cid, {}) as Dictionary
		out.append({
			"idx": idx, "challenge_id": cid, "card_coord": cc,
			"board_coord": bc, "side": "left" if bc.x < cc.x else "right",
			"board_visible": node != null and node.visible,
			"board_size": standing_size,
			"seat_y": 0.0, "texture": tex,
			"texture_real": bool(book.get("tex_real", false)),
			"standing_key": str(book.get("key", "")),
			"texture_key": str(book.get("tex_key", "")),
		})
	return out


func _face_rect_to_panel(r: Rect2, face_size: Vector2, panel_size: Vector2) -> Rect2:
	var sx: float = panel_size.x / face_size.x
	var sy: float = panel_size.y / face_size.y
	var x0: float = (r.position.x - face_size.x * 0.5) * sx
	var y_top: float = (face_size.y * 0.5 - r.position.y) * sy
	return Rect2(Vector2(x0, y_top - r.size.y * sy), Vector2(r.size.x * sx, r.size.y * sy))


# ------------------------------------------------------------ interaction

func _refresh_focusables() -> void:
	_focusables.clear()
	if _launching_game_id != "":
		# The load wait is deaf (see begin_launch): the focusable
		# set is EMPTY, so focus navigation has nowhere to land
		# and there is no focused quad for a stray press to fire.
		pass
	elif _placard_up:
		# The placard owns the room: BACK is the only focus stop.
		if _placard_back != null:
			_focusables.append(_placard_back)
	elif _decl_up:
		# The declaration owns the room the same way: BACK is
		# the only focus stop.
		if _decl_back != null:
			_focusables.append(_decl_back)
	elif _setup_panel_up:
		# The SETUP panel owns the room: its eight buttons are
		# the only focus stops (see show_setup_panel).
		if _setup_panel_scan_btn != null:
			_focusables.append(_setup_panel_scan_btn)
		if _setup_panel_dl_btn != null:
			_focusables.append(_setup_panel_dl_btn)
		if _setup_panel_wovp_paste_btn != null:
			_focusables.append(_setup_panel_wovp_paste_btn)
		if _setup_panel_wovp_test_btn != null:
			_focusables.append(_setup_panel_wovp_test_btn)
		if _setup_panel_stars_btn != null:
			_focusables.append(_setup_panel_stars_btn)
		if _setup_panel_motion_btn != null:
			_focusables.append(_setup_panel_motion_btn)
		if _setup_panel_ipdb_btn != null:
			_focusables.append(_setup_panel_ipdb_btn)
		if _setup_panel_watcher_btn != null:
			_focusables.append(_setup_panel_watcher_btn)
		if _setup_panel_arrows_btn != null:
			_focusables.append(_setup_panel_arrows_btn)
		if _setup_panel_vrsticks_btn != null:
			_focusables.append(_setup_panel_vrsticks_btn)
		if _setup_panel_hold_btn != null:
			_focusables.append(_setup_panel_hold_btn)
		if _setup_panel_back_btn != null:
			_focusables.append(_setup_panel_back_btn)
	elif _submit_panel_up:
		# ROOMSUBMIT: the submit panel owns the room while
		# it stands - its stops are the shot thumbs (newest
		# first), then SEND, then BACK. The big photo quad
		# is a display surface, never a stop: focus moving
		# across the thumbs is what changes it.
		for tq: ClickableQuad in _submit_thumb_quads:
			if tq != null:
				_focusables.append(tq)
		if _submit_send_btn != null:
			_focusables.append(_submit_send_btn)
		if _submit_back_btn != null:
			_focusables.append(_submit_back_btn)
	elif _submissions_panel_up:
		# CHECKLIST: the submissions panel owns the room
		# while it stands - its one stop is BACK.
		if _submissions_back_btn != null:
			_focusables.append(_submissions_back_btn)
	elif _mode == "detail" and _detail != null:
		_focusables = _detail.get_clickables()
	else:
		# Cards only (Chris's ruling, 2026-10-24): the per-card
		# Launch buttons are NOT focus stops. When they were, a
		# column descent cost two presses per row - card, button,
		# card, button - because the button sits directly below
		# its card in the focus walk. Focus now visits cards and
		# rail stops only: DOWN travels row to row, RIGHT card to
		# card, and the pad starts the focused card with A
		# (see _a_press). The button remains the pointer's
		# target and the card's state label.
		for i: int in range(_panels.size()):
			_focusables.append(_panels[i])
		for k: Variant in _rail_quads.keys():
			var q: ClickableQuad = _rail_quads[k]
			if q.pick_enabled:
				_focusables.append(q)
		# The strip's lit slots are stops too, after the rail's
		# (their row rides under it). Greyed slots are not
		# pickable, so they are not stops - the same rule the
		# rail's page_label follows.
		for skey: String in _strip_slot_keys():
			var sq: ClickableQuad = _strip_quads.get(skey) as ClickableQuad
			if sq != null and sq.visible and sq.pick_enabled:
				_focusables.append(sq)
	if _focused != null and not _focusables.has(_focused):
		_set_focused(null)
	_refresh_quad_states()


func _set_focused(q: ClickableQuad) -> void:
	_focused = q
	# FIX164: the SETUP ladder's remembered side rides this
	# one door - every landing on a pair button (stick step,
	# cycle, pointer click) records its side, so UP out of
	# the full-width rows can return to the column the
	# player descended from (see _setup_move_focus).
	if q != null:
		if q == _setup_panel_scan_btn or q == _setup_panel_wovp_paste_btn \
				or q == _setup_panel_stars_btn or q == _setup_panel_ipdb_btn \
				or q == _setup_panel_vrsticks_btn:
			_setup_last_side = 0
		elif q == _setup_panel_dl_btn or q == _setup_panel_wovp_test_btn \
				or q == _setup_panel_motion_btn or q == _setup_panel_back_btn \
				or q == _setup_panel_hold_btn:
			_setup_last_side = 1
	_refresh_quad_states()
	# ROOMSUBMIT: on the submit panel, focus IS the verify
	# step - the focused thumb's shot stands large. This is
	# the one door every focus move passes through (stick
	# walk, cycle, landings), so the big photo can never
	# disagree with the frame the player sees.
	if _submit_panel_up and q != null and _submit_thumb_quads.has(q):
		_submit_show_shot(q.payload)
	# ENDGAME (Part B): on the SETUP panel, focus is dressed,
	# not framed - the focused button wears the lifted
	# gradient and stands a step toward the eye; every other
	# button rests. Same one-door discipline as the submit
	# panel's shot above: every focus move passes through
	# here, so the dress can never disagree with the focus.
	if _setup_panel_up:
		_apply_setup_panel_button_dress()
	# CHECKLIST: the submissions panel's button is dressed
	# the same way, through the same one door.
	if _submissions_panel_up:
		_apply_submissions_button_dress()


## ENDGAME (Part B): swap the panel buttons' dresses to
## match the standing focus - lifted texture + physical
## lift for the focused button, resting texture + home
## seat for the rest. Textures for both dresses were
## rendered at fill time (see _fill_setup_button), so a
## focus move costs two swaps and two seat writes, never
## a render. A button whose fill has not landed yet keeps
## whatever it wears; the fill applies the focus-correct
## dress when it lands.
func _apply_setup_panel_button_dress() -> void:
	for bq: ClickableQuad in [_setup_panel_scan_btn, _setup_panel_dl_btn,
			_setup_panel_wovp_paste_btn, _setup_panel_wovp_test_btn,
			_setup_panel_stars_btn, _setup_panel_motion_btn,
			_setup_panel_ipdb_btn, _setup_panel_back_btn, _setup_panel_watcher_btn,
			_setup_panel_arrows_btn, _setup_panel_vrsticks_btn, _setup_panel_hold_btn]:
		if bq == null:
			continue
		var lifted: bool = bq == _focused
		var pair: Array = _setup_btn_tex.get(bq, []) as Array
		if pair.size() == 2:
			var want: Texture2D = pair[1] if lifted else pair[0]
			if want != null and bq.current_texture() != want:
				bq.set_texture(want)
		if _setup_btn_home.has(bq):
			var home: Vector3 = _setup_btn_home[bq] as Vector3
			var seat: Vector3 = home + Vector3(0.0, 0.0, SETUP_BTN_LIFT if lifted else 0.0)
			if bq.position != seat:
				bq.position = seat


func _refresh_quad_states() -> void:
	var tel_q_t0: int = Time.get_ticks_usec() ## GRADFIX17 telemetry: the focus-change sweep's cost, timed below
	_refresh_card_frames()
	var hovered: ClickableQuad = _rig.hovered if _rig != null else null
	var all: Array[ClickableQuad] = []
	all.append_array(_panels)
	for lq2: ClickableQuad in _panel_launches:
		if lq2 != null:
			all.append(lq2)
	for blq: ClickableQuad in _panel_back_launches:
		if blq != null:
			all.append(blq)
	for k: Variant in _rail_quads.keys():
		all.append(_rail_quads[k])
	# The strip's slots are focus stops too, so they take
	# visual state like every other stop. The letter-jump
	# round forgot them here: focus could LAND on a letter
	# (the walk, the focusables, the country law all knew
	# the strip) but set_visual_state never reached it, so
	# the letter's frame never lit and the rail's frame went
	# dark in the same step - the highlight "disappeared"
	# exactly at the strip (Chris, 2026-10-27). The NC value
	# "visual" restores that omission for the harness.
	if debug_focus_nc != "visual":
		for sk: Variant in _strip_quads.keys():
			var sq: ClickableQuad = _strip_quads[sk] as ClickableQuad
			if sq != null:
				all.append(sq)
	if _detail != null:
		all.append_array(_detail.get_clickables())
	if _placard_face != null:
		all.append(_placard_face)
	if _placard_back != null:
		all.append(_placard_back)
	if _setup_panel_face != null:
		all.append(_setup_panel_face)
	if _setup_panel_scan_btn != null:
		all.append(_setup_panel_scan_btn)
	if _setup_panel_dl_btn != null:
		all.append(_setup_panel_dl_btn)
	if _setup_panel_wovp_paste_btn != null:
		all.append(_setup_panel_wovp_paste_btn)
	if _setup_panel_wovp_test_btn != null:
		all.append(_setup_panel_wovp_test_btn)
	if _setup_panel_stars_btn != null:
		all.append(_setup_panel_stars_btn)
	if _setup_panel_motion_btn != null:
		all.append(_setup_panel_motion_btn)
	if _setup_panel_ipdb_btn != null:
		all.append(_setup_panel_ipdb_btn)
	if _setup_panel_watcher_btn != null:
		all.append(_setup_panel_watcher_btn)
	if _setup_panel_arrows_btn != null:
		all.append(_setup_panel_arrows_btn)
	if _setup_panel_vrsticks_btn != null:
		all.append(_setup_panel_vrsticks_btn)
	if _setup_panel_hold_btn != null:
		all.append(_setup_panel_hold_btn)
	if _setup_panel_back_btn != null:
		all.append(_setup_panel_back_btn)
	# ROOMSUBMIT: the submit panel's stops take visual
	# state like every other stop (the letter-strip lesson:
	# a stop set_visual_state never reaches shows no frame,
	# and focus reads as vanished exactly there).
	if _submit_panel_face != null:
		all.append(_submit_panel_face)
	for stq: ClickableQuad in _submit_thumb_quads:
		if stq != null:
			all.append(stq)
	if _submit_send_btn != null:
		all.append(_submit_send_btn)
	if _submit_back_btn != null:
		all.append(_submit_back_btn)
	# CHECKLIST: the submissions panel's stops, same rule.
	if _submissions_face != null:
		all.append(_submissions_face)
	if _submissions_back_btn != null:
		all.append(_submissions_back_btn)
	for q: ClickableQuad in all:
		q.set_visual_state(q == hovered, q == _focused)
	# GRADFIX17 telemetry: this sweep walks every quad in
	# the room on every focus change (once per cruise
	# column) - a slow one names itself.
	var tel_q_ms: float = float(Time.get_ticks_usec() - tel_q_t0) / 1000.0
	if tel_q_ms >= 4.0:
		_art_event("seg", {"seg": "quad_states", "cost_ms": tel_q_ms, "quads": all.size(), "col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1, "roll_dir": _roll_dir})


func _on_hover_changed(_quad: ClickableQuad) -> void:
	_refresh_quad_states()


## The panel a focus-ish quad belongs to: the quad itself when it
## is a card, or the card whose Launch button it is. Anything else
## (rail, detail, banner) owns no card.
func _panel_for(q: ClickableQuad) -> ClickableQuad:
	if q == null:
		return null
	if _panels.has(q):
		return q
	var lidx: int = _panel_launches.find(q)
	if lidx >= 0 and lidx < _panels.size():
		return _panels[lidx]
	var bidx: int = _panel_back_launches.find(q)
	if bidx >= 0 and bidx < _panels.size():
		return _panels[bidx]
	return null


## Hover owns the card's highlight and pop independently of wall
## scrolling. With no hovered card, retain the centred card's
## visual selection for keyboard/gamepad navigation.
func _pop_target_panel() -> ClickableQuad:
	if _mode != "wall" or _placard_up or _decl_up or _setup_panel_up or _submit_panel_up or _launching_game_id != "":
		return null
	var hovered: ClickableQuad = _panel_for(_rig.hovered) if _rig != null else null
	if hovered != null and hovered.pick_enabled and hovered.is_visible_in_tree():
		return hovered
	if _centre_index < 0 or _centre_index >= _panels.size():
		return null
	return _panels[_centre_index]


## Pointer navigation uses fixed view edges, independently of card
## hover. Holding an edge advances one column at a time while more
## games exist that way. Explicit navigation focus remains immediate.
func _follow_centre(delta: float = 0.0) -> void:
	if not _edge_scroll_enabled():
		_pointer_edge_scroll.reset()
		_pointer_follow_focus = _focused
		_edge_hold_dir = 0
		_edge_hold_count = 0
		return
	if _roll_dir != 0:
		# FIX163: while the production roll stands, its own
		# drive owns the centre and the focus (both ride the
		# drum's yaw - see _roll_follow). The follow keeps two
		# duties here: feed the edge observer, so an
		# edge-armed roll sees its release the frame it
		# happens, and keep the follow sync honest, so the
		# frame the roll ends is a no-op. (The retired seam
		# froze this sync while its roll stood, and the
		# deferred focus-change below re-seated the drum on
		# the arm-time focus - the FIX163 step-0 conviction:
		# the snap-back, and the loop at the shelf's end.)
		var roll_left: int = _edge_scroll_target(-1)
		var roll_right: int = _edge_scroll_target(1)
		_pointer_edge_scroll.observe(_edge_pointer_samples(), roll_left >= 0, roll_right >= 0, delta, true)
		_pointer_follow_focus = _focused
		if _roll_source == 2 and _pointer_edge_scroll.held_direction() != _roll_dir:
			_end_roll() ## the edge hold that armed this roll has left its direction
		return
	if _focused != _pointer_follow_focus:
		_pointer_follow_focus = _focused
		_pointer_edge_scroll.reset()
		_edge_hold_dir = 0
		_edge_hold_count = 0
		var focused_panel: ClickableQuad = _panel_for(_focused)
		if focused_panel != null:
			var focused_index: int = _panels.find(focused_panel)
			if focused_index >= 0 and focused_index != _centre_index:
				_telemetry_record("focus_turn", {"from_index": _centre_index, "to_index": focused_index})
				_set_centre(focused_index)
		return
	var left: int = _edge_scroll_target(-1)
	var right: int = _edge_scroll_target(1)
	var direction: int = _pointer_edge_scroll.observe(_edge_pointer_samples(), left >= 0, right >= 0, delta,
		_swing_active or page_slide_active() or _step_rest_timer > 0.0)
	# FIX163: the edge hold's bookkeeping - the observer's
	# held direction lapsing ends the hold; an emission in a
	# new direction restarts its count.
	if _pointer_edge_scroll.held_direction() == 0:
		_edge_hold_dir = 0
		_edge_hold_count = 0
	if direction != 0:
		var target: int = left if direction < 0 else right
		_telemetry_record("pointer_edge_step", {"from_index": _centre_index, "to_index": target, "direction": direction})
		if direction == _edge_hold_dir:
			_edge_hold_count += 1
		else:
			_edge_hold_dir = direction
			_edge_hold_count = 1
		_set_centre(target)
		if _wall_motion_mode == "smooth" and _edge_hold_count >= 2 and not _tournament \
				and _roll_context_stands():
			# FIX163: the edge hold's second emitted step arms
			# the roll (the stick poll's arming shape) - the
			# step just taken is the arm step, the roll owns
			# the travel from here, and the roll branch above
			# watches the hold's direction for its release.
			# (_set_centre cleared the roll var at its door;
			# the arm lands after it.)
			_roll_dir = direction
			_roll_source = 2


func _edge_scroll_enabled() -> bool:
	return is_visible_in_tree() and _mode == "wall" and not _placard_up and not _decl_up and not _setup_panel_up \
		and not _submit_panel_up and not _submissions_panel_up and _launching_game_id == ""


func _update_scroll_arrows() -> void:
	if _scroll_arrows != null:
		# FIX122: the chevrons are a toggle, OFF by default - the
		# gate stands here, the one choke point, so off means no
		# chevron anywhere, in either room, in any state. Edge
		# scrolling itself never consults this flag.
		var enabled: bool = _edge_arrows and _edge_scroll_enabled() and _roll_dir == 0
		_scroll_arrows.set_available(enabled and _edge_scroll_target(-1) >= 0, enabled and _edge_scroll_target(1) >= 0)


func _edge_pointer_samples() -> Array[Dictionary]:
	return _rig.edge_scroll_samples(_active_camera(), WALL_RADIUS) if _rig != null else []


func _edge_scroll_target(step: int) -> int:
	if _centre_index < 0 or _centre_index >= _visible_games.size() or _panels.is_empty():
		return -1
	if _library_fits_one_page():
		return -1
	if _tournament:
		var next: int = _tourn_side_step(_centre_index, step)
		return next if next != _centre_index else -1
	var coord: Vector2i = _grid_coord(_centre_index)
	var column: int = coord.x + step
	if column < 0 or column >= _columns:
		return -1
	return _panel_in_column(column, coord.y) if debug_grid_nc == "rowmajor" else _index_at(column, coord.y)


## Per-frame pop animation, driven from _process.
##
## GRADFIX10 item 2 - the jitter conviction and the fix.
## Chris: "when you highlight a board and it pops up a bit,
## it feels like 2 or 3 frames, kinda jittery. I'd like that
## motion butter smooth." Convicted from the code plus a
## dense trace on the shipped build: the pop was a FIXED
## 0.15 s wall-clock LINEAR ramp - move_toward(amount, want,
## delta / POP_OUT_SEC) - so its visible frame count was
## never a property of the motion, only of the frame pacing
## during those 150 ms: 0.15 x fps-at-that-moment. And the
## pacing during exactly that window is the worst the room
## ever runs, because the same centre change that starts
## the pop also starts the window fill (the new column's
## faces render through the serial factory, one GPU
## readback apiece), the board heal's renders in the
## Tournament view, and the swing. The harness-box trace of
## the shipped pop (motion smoke, base build): frames of
## 106-186 ms inside the pop window, the amount landing in
## TWO steps - [1 ms 0.000] [112 ms 0.652] [298 ms 1.000].
## At a locked 90 Hz the same ramp spans ~13 frames; at any
## hitch it collapses to the 2-3 Chris counted. A linear
## ramp also starts and stops at full speed, so every one
## of those few steps reads as a jump, not a glide.
##
## The fix: the amount now rides a critically damped spring
## (the swing's own smooth-damp form) with velocity carried
## across retargets - a pop interrupted mid-travel bends
## back instead of reversing at full speed - and lands by
## exact snap inside a hair of its target. Its step is
## also CLAMPED (POP_MAX_STEP_SEC): a spring that
## integrates a hitch frame's whole delta faithfully
## fast-forwards through its middle poses (measured: one
## 71 ms fill frame carried the amount to 0.639), so the
## pop integrates at most 1/30 s per frame - under a hitch
## it slows down instead of skipping. The spring's
## core is as quick as the old ramp (90% home in ~POP_OUT_
## SEC) but its ease-in/ease-out tail means a sparse frame
## still lands BETWEEN poses instead of ON the next step:
## no frame ever carries a coarse quantum of the travel.
## The NC seam (PVLDS_GRADFIX10_NC=steppop) restores the
## convicted shape - the applied amount quantised to
## thirds - so the motion smoke's pop-smoothness leg fails
## against it by name.
##
## The Tournament pair (same item): a challenge's standing
## board now rides its card's pop - same amount, same
## spring, offset along the board's own wall normal without
## scaling (the board's text must not grow) - so the pair
## the player highlighted travels as one object instead of
## the card lunging off its board. Boards took no pop at
## all before this round (see the standing-boards section);
## the library has no boards and is untouched by that half.
##
## The transform is written only while the amount is
## actually moving - a resting panel is never touched, so a
## Launch button's activation pulse (a scale tween) never
## fights this. The pop is UNIFORM (DOME5): scale
## POP_OUT_SCALE and a POP_OUT_DISTANCE pull along the
## card's own normal - the true-aspect grow the flat wall
## used is retired (the dome's clearance proof was measured
## on the uniform pop). The Launch button rides its panel
## (it is a child), so it stays glued to the card face and
## clickable while popped.
func _update_pop(delta: float) -> void:
	var tel_pop_t0: int = Time.get_ticks_usec() ## GRADFIX17 telemetry: the pop block's cost, timed below
	_follow_centre(delta)
	if _panels.is_empty():
		return
	var target: ClickableQuad = _pop_target_panel()
	# The step clamp: the spring integrates at most
	# POP_MAX_STEP_SEC per frame, so a hitch frame (the fill
	# work a centre change starts - the convicted window)
	# stretches the pop's wall time instead of teleporting
	# it past its middle poses.
	var pdelta: float = minf(delta, POP_MAX_STEP_SEC)
	var omega: float = 2.0 / POP_SPRING_TAU
	var x: float = omega * pdelta
	var ex: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	while _panel_pop_vel.size() < _panels.size():
		_panel_pop_vel.append(0.0)
	# OPTIMIZE standing-cost cut: the spring loop SLEEPs at
	# rest. Pre-cut measurement (scratch bench, same driver
	# both times): the loop visited every panel every frame
	# at rest - 700 visits over a 6 s rest window on a
	# 10-card wall, ~116/s, scaling with wall size - doing
	# spring math whose writes its own applied-guard then
	# suppressed. The loop now runs only while awake: a pop
	# target change wakes it, a face landing under a popped
	# card wakes it (see _fill_one_face_sync), a rebuild
	# wakes it, and it puts itself back to sleep the frame
	# every panel stands settled at its target. The flip,
	# the follow and the heals below run regardless - they
	# are not the pop loop.
	if target != _pop_last_target:
		_pop_awake = true
	var sc_at_rest: bool = not _swing_active and _power_phase != 1 and not _art_pipe_busy ## OPTIMIZE standing-cost audit
	var sc_all_settled: bool = true
	for i: int in range(_panels.size() if _pop_awake else 0):
		if sc_at_rest:
			_sc_pop_visits_rest += 1 ## OPTIMIZE standing-cost audit (observation only)
		var want: float = 1.0 if _panels[i] == target else 0.0
		if absf(_panel_pop[i] - want) >= 0.004 or absf(_panel_pop_vel[i]) >= 0.08:
			sc_all_settled = false
		var change: float = _panel_pop[i] - want
		var temp: float = (_panel_pop_vel[i] + omega * change) * pdelta
		_panel_pop_vel[i] = (_panel_pop_vel[i] - omega * temp) * ex
		var amt: float = want + (change + temp) * ex
		if absf(amt - want) < 0.004 and absf(_panel_pop_vel[i]) < 0.08:
			amt = want
			_panel_pop_vel[i] = 0.0
		_panel_pop[i] = amt
		var applied: float = amt
		if debug_gf10_nc == "steppop":
			# NC: the convicted stepping, restored - the
			# applied amount quantised to coarse thirds, so
			# the rendered pop advances in 2-3 jumps.
			applied = clampf(roundf(amt * 3.0) / 3.0, 0.0, 1.0)
		if absf(applied - _panel_pop_applied[i]) < 0.001:
			continue
		_panel_pop_applied[i] = applied
		var q: ClickableQuad = _panels[i]
		q.position = _panel_base_pos[i] + _panel_pop_dir[i] * (POP_OUT_DISTANCE * applied)
		var s: float = lerpf(1.0, POP_OUT_SCALE, applied)
		q.scale = Vector3(s, s, s)
		# The pair ride: this card's standing board (the
		# Tournament view) takes the same offset along its
		# own normal, at the same applied amount.
		if i < _board_nodes.size():
			var bnode: MeshInstance3D = _board_nodes[i] as MeshInstance3D
			if bnode != null and i < _board_base_pos.size():
				bnode.position = (_board_base_pos[i] as Vector3) \
					+ (_board_pop_dir[i] as Vector3) * (POP_OUT_DISTANCE * applied)
	if _pop_awake and sc_all_settled:
		_pop_awake = false
		_pop_last_target = target
	_update_flip(delta)
	# GRADFIX17 (item 1): the landing guarantee's arming - a
	# travel's falling edge (swing or page slide stood last
	# frame, stands no longer) owes the standing window a
	# settle audit. The audit runs BEFORE the heal so its
	# memo corrections ride the heal's own pass request too.
	var gf17_travelling: bool = _swing_active or page_slide_active()
	if gf17_travelling:
		_gf17_was_travelling = true
	elif _gf17_was_travelling:
		_gf17_was_travelling = false
		_gf17_audit_armed = true
		_gf17_audit_runs = 0
		if _compose_frozen_pending:
			_compose_frozen_pending = false
			_request_window_fill() ## FIX161: the frozenmove-deferred fill lands now the wall rests (the audit below judges its work)
		if _settle_travel_end_msec == 0:
			_settle_travel_end_msec = Time.get_ticks_msec() ## OPTIMIZE: the settle audit's dress_ms zero
	# The NC costume seam's beat (debug only; a no-op in
	# production): it engages and releases on the same travel
	# edges the guarantee arms on, and it runs BEFORE the
	# audit below so a falling edge hands the blanked faces
	# back first and the audit then runs on dressed faces.
	_nc_costume_tick()
	if _gf17_audit_armed:
		_guarantee_audit()
	_heal_panel_faces()
	_heal_tournament_boards()
	# GRADFIX17 telemetry: the pop block runs every frame
	# and carries the follow, the flip and both heals - a
	# slow one names itself (its parts have their own
	# segments where they are separately convicted).
	var tel_pop_ms: float = float(Time.get_ticks_usec() - tel_pop_t0) / 1000.0
	if tel_pop_ms >= 8.0:
		_art_event("seg", {"seg": "update_pop", "cost_ms": tel_pop_ms, "col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1, "roll_dir": _roll_dir})


## The machined strip's lift (GRADFIX14 item 1), driven
## from _process beside the pop: exactly ONE section - the
## focused rail stop - rises toward the viewer, and sinks
## back flush as focus moves on. The motion is the pop's
## own discipline, verbatim in miniature (GRADFIX10 item
## 2): a critically damped spring (POP_SPRING_TAU) with
## velocity carried across retargets, its step clamped to
## POP_MAX_STEP_SEC so a hitch frame slows the lift instead
## of skipping its poses, landing by exact snap inside a
## hair of its target. No linear ramp, no second system.
## The lifted GRADIENT swaps at the lift's half-rise (and
## back at its half-fall), so the material change rides the
## motion - the section reads as the bar's own graphite
## rising on a bevel, never as a separate box appearing.
## The page readout is not a stop and never lifts; a card
## or strip focus lifts nothing. Unfocused sections stay
## flush and still: the transform is written only while a
## section's amount is actually moving.
func _update_rail_lift(delta: float) -> void:
	if not _strip_mode() or _rail_quads.is_empty():
		return
	var pdelta: float = minf(delta, POP_MAX_STEP_SEC)
	var omega: float = 2.0 / POP_SPRING_TAU
	var x: float = omega * pdelta
	var ex: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	for k: Variant in _rail_quads.keys():
		var key: String = str(k)
		var quad: ClickableQuad = _rail_quads[k] as ClickableQuad
		if quad == null or not _rail_pop.has(key):
			continue
		var want: float = 1.0 if quad == _focused and key != "page_label" else 0.0
		var cur: float = float(_rail_pop[key])
		var vel: float = float(_rail_pop_vel[key])
		var change: float = cur - want
		var temp: float = (vel + omega * change) * pdelta
		vel = (vel - omega * temp) * ex
		var amt: float = want + (change + temp) * ex
		if absf(amt - want) < 0.004 and absf(vel) < 0.08:
			amt = want
			vel = 0.0
		_rail_pop[key] = amt
		_rail_pop_vel[key] = vel
		var lifted_tex: bool = amt > 0.5
		if lifted_tex != bool(_rail_tex_lifted.get(key, false)):
			_rail_tex_lifted[key] = lifted_tex
			_apply_rail_texture_for(key)
		var applied: float = float(_rail_pop_applied[key])
		if absf(amt - applied) < 0.001:
			continue
		_rail_pop_applied[key] = amt
		quad.position = (_rail_base_pos[key] as Vector3) + (_rail_pop_dir[key] as Vector3) * (RAIL_STRIP_LIFT * amt)


## Strip lift queries (the strip shot hook reads the room
## the way the pop shot reads its subject): a section's
## current lift amount and how far it sits off its flush
## seat.
func rail_lift_amount(key: String) -> float:
	return float(_rail_pop.get(key, 0.0))


func rail_lift_offset(key: String) -> Vector3:
	var quad: ClickableQuad = _rail_quads.get(key) as ClickableQuad
	if quad == null or not _rail_base_pos.has(key):
		return Vector3.ZERO
	return quad.position - (_rail_base_pos[key] as Vector3)


## ------------------------------------------------------ the card flip
##
## The flip (GRADFIX6 item 1 - Chris's design, the original
## concept restored): Y turns the focused card over IN ITS
## SEAT. The front is the art face as always; the back is
## the info the wing and the book used to carry beside the
## card - in the library, RoomSpecs.wing_spec (the table's
## data, and the live board too when the table stands in a
## challenge). (The Tournament Room has NO flip since
## GRADFIX7 item 2: its boards stand open beside their
## cards - see the standing boards section.) What
## the flip replaces, it deletes: no companion panel, no
## borrowed slot, no hinge - the GRADFIX5 field verdict on
## the book was "still off-center, still butting into table
## art's business", and a card's back can be neither.
##
## Mechanics: the turn rides the quad's flip pivot (see
## ClickableQuad) about the card's own vertical centre
## axis. _flip_t walks 0 (front) to 1 (back) at FLIP_SEC
## for the half-turn on a cubic in-out ease; at the
## midpoint the showing side swaps - front furniture hides,
## the back assembly shows - so no mirrored face or label
## ever reads through the turn. The card never leaves its
## seat: the pop's position/scale are the root's, the turn
## is the pivot's, and at mid-flip the card is edge-on
## inside its own slot, so its swept volume stays home
## (the grad census charges exactly that, per centre).
## Input is never gated: a press mid-turn lands on the
## standing state, and the turn itself is one variable
## walking toward its target.
##
## One card wears the turn at a time. The turn closes -
## target back to front - when the centre moves to another
## card, when the view leaves the wall (detail, placard,
## SETUP panel, the load wait), or when the wall rebuilds;
## a snap shut (no animation) happens only on rebuild,
## where the wall itself snaps.

## The flip's NC seam: under PVLDS_GRADFIX6_NC=noflip the
## Y press is inert (the pre-fix world, where Y opened the
## detail view instead) - the flip legs fail by name.
func _flip_disabled() -> bool:
	return OS.get_environment("PVLDS_GRADFIX6_NC") == "noflip"


## Y's new job (see _info_focused_card): turn the focused
## card over, or back. Only a card-mode panel in the plain
## wall flips; the state row has no back, and a board-mode
## panel never reaches here. Starting a turn on a card
## snaps any other card's turn shut first - one back shows
## at a time, and the snap is instant so the new turn owns
## the stage.
func _toggle_flip(idx: int, via_board_door: bool = false) -> void:
	if _tournament and not via_board_door:
		return ## GRADFIX7 item 2, as amended by FIX187: no flip in the Tournament Room from any caller but the board door (cycle_card_board) - the refusal every other caller meets is unchanged
	if idx < 0 or idx >= _panels.size():
		return
	var q: ClickableQuad = _panels[idx]
	if q == null or q.flip_pivot() == null:
		return
	if _flip_nodes(idx).is_empty():
		return ## no back to turn to (the Tournament state row wears a board face already)
	if _flip_idx == idx:
		if _tournament and _flip_open and _flip_stage == 1 and debug_fix188_nc == "threestop":
			# FIX187 (Part B), behind the FIX188 NC only: the
			# three-stop cycle's advance - the turn walks home
			# and reopens on the FULL board (the landing
			# branch of _update_flip performs the reopen under
			# the new stage's key).
			_flip_stage = 2
			_flip_advance = true
			_flip_open = false
			return
		_flip_advance = false
		_flip_open = not _flip_open
	else:
		if _flip_idx >= 0:
			_snap_flip_shut()
		_flip_idx = idx
		_flip_open = true
		# FIX188: a tournament flip opens on the FULL board
		# (stage 2) - the condensed board already stands
		# beside the card, so it is no longer a stop. The
		# library's one back is stage 1, as always; the
		# threestop NC restores the tournament stage-1 open.
		_flip_stage = 2 if (_tournament and debug_fix188_nc != "threestop") else 1
		_flip_advance = false
		_flip_key = _card_back_key(idx)
		_flip_tex_key = ""
		_flip_tex_real = false
		_flip_render_key = ""
		_flip_retry_key = ""
		_flip_retries = 0
		# The power-on performs on the FRONT: a performance
		# standing on this card restores before it turns.
		if _power_panel == q or _power_candidate == q:
			_restore_power("flip")
	_refresh_card_back()


## Close the turn (animated): the target returns to the
## front; _update_flip walks it home and clears the state
## when it lands.
func _close_flip() -> void:
	_flip_open = false


## Snap the turn shut with no animation (a wall rebuild:
## the wall itself snaps, so the card does too).
func _snap_flip_shut() -> void:
	if _flip_idx >= 0 and _flip_idx < _panels.size():
		var q: ClickableQuad = _panels[_flip_idx]
		if q != null:
			q.set_flip_angle(0.0)
			_apply_flip_side(_flip_idx, false)
	_flip_idx = -1
	_flip_t = 0.0
	_flip_open = false
	_flip_stage = 0
	_flip_advance = false
	_flip_key = ""
	_flip_tex_key = ""
	_flip_tex_real = false
	_flip_render_key = ""


## The standing back's content key for a panel: the same
## discipline the companions used - content identity plus
## the boards' fetch stamp and the player, so a boards
## refresh re-renders the back under its standing key.
func _card_back_key(idx: int) -> String:
	if _tournament:
		# FIX187 (Part B): a tournament challenge card's back
		# is its board - the key is the standing board's own
		# key (content + fetch stamp + player + pairing), so
		# a boards refresh re-renders a standing back like it
		# re-renders the board beside the card, plus the
		# flip's stage: the condensed and full faces are
		# different content and never share a key. (FIX188:
		# the standing stage is 2; stage 1 keys occur only
		# under the threestop NC.)
		var bkey: String = _tournament_board_key(idx)
		if bkey == "":
			return ""
		return bkey + "|flip" + str(_flip_stage)
	var game: GameEntry = _visible_games[idx]
	var ch2: WovpChallenge = null
	for cv: Variant in _wovp_challenges:
		var cand: WovpChallenge = cv as WovpChallenge
		if cand != null and cand.table_external_id == game.game_id:
			ch2 = cand
			break
	return "wing|" + game.game_id + "|" + (ch2.challenge_id if ch2 != null else "") \
		+ "|" + str(_wovp_fetched_at) + "|" + _wovp_user_id + "|pmh" + str(_pinemhi_stamp)


## The spec a panel's back renders: in the Tournament Room,
## a challenge card's board - the condensed set at flip
## stage 1, the FULL board at stage 2 (FIX187 restored the
## tournament flip through the board door; FIX188 made
## stage 2 the standing stop, stage 1 the threestop NC's;
## through GRADFIX7..FIX186 this function was never called in the
## Tournament Room and the sentence below described only
## the library). In the library, PINEMHI1's PINemHi back
## (RoomSpecs.pinemhi_back_spec - the game's Personal
## scores, or the honest empty state) - the Spec Sheet
## wing survives only behind the oldgrid NC seam. With
## the book's dressing retired: the spine key goes (a
## card's back joins nothing). Through GRADFIX12 the
## footer plinth the wing waived was restored here, because
## the back carried its own Launch button where the board's
## always sat - and the composition centred over the area
## ABOVE that 140 px reservation, so on the standing card
## it rode 70 px high with the button squatting at its base
## (the Buck Rogers back in Chris's capture 20261101-124532:
## extent centre -65 px against the card). GRADFIX13
## (items 1+2): the plinth is stripped, the reservation
## dies with it, the freed height goes to the composition,
## and the back takes the factory's extent correction like
## a standing board (ink_centre) - it centres on the card's
## full extent. Only the plinth NC restores the footer.
func _card_back_spec(idx: int) -> Dictionary:
	if _tournament and idx >= 0 and idx < _tournament_rows.size():
		# FIX187 (Part B): the tournament challenge card's
		# back is its board, dressed by the same call the
		# standing board beside the card is rendered from -
		# the condensed spec at stage 1 (the threestop NC's
		# first stop), the full-board spec at stage 2 (the
		# standing stop since FIX188) - then seated as a
		# card back (no spine, the flip's own footer/ink
		# law, as the library back below).
		var trow: Dictionary = _tournament_rows[idx] as Dictionary
		var tch: WovpChallenge = trow.get("challenge") as WovpChallenge
		if tch != null and str(trow.get("kind", "")) == "challenge":
			var tnow: int = int(Time.get_unix_time_from_system())
			var tbest: Dictionary = _pinemhi_bests.get(PinemhiScores.challenge_key(tch.table_name), {}) as Dictionary
			var tspec: Dictionary
			if _flip_stage >= 2:
				tspec = RoomSpecs.tournament_full_board_spec(
					tch, bool(trow.get("owned", false)), _wovp_user_id, tnow,
					bool(trow.get("build_owned", false)), tbest)
			else:
				tspec = RoomSpecs.tournament_board_spec(
					tch, bool(trow.get("owned", false)), _wovp_user_id, tnow,
					bool(trow.get("build_owned", false)), tbest)
			tspec["spine_side"] = ""
			tspec["footer_px"] = RoomSpecs.BOARD_FOOTER_PX if _plinth_nc() else 0
			tspec["ink_centre"] = not _plinth_nc()
			return tspec
	var game: GameEntry = _visible_games[idx]
	var now_unix: int = int(Time.get_unix_time_from_system())
	var ch2: WovpChallenge = null
	for cv: Variant in _wovp_challenges:
		var cand: WovpChallenge = cv as WovpChallenge
		if cand != null and cand.table_external_id == game.game_id:
			ch2 = cand
			break
	# PINEMHI1: the back's tenant is the game's PINemHi
	# record. FIX137: the maps are keyed by the game's own
	# id and Main resolved them by the game's ROMs (the
	# title join that dressed the Dark Knight in the 1991
	# game's board is gone). The retired Spec Sheet wing
	# stands only under the oldgrid NC.
	var spec: Dictionary
	if RoomSpecs.pinemhi1_nc == "oldgrid":
		spec = RoomSpecs.wing_spec(game, ch2, _wovp_user_id, now_unix,
			_ipdb_facts.get(game.game_id, {}) as Dictionary)
	else:
		var record: Dictionary = _pinemhi_rows.get(game.game_id, {}) as Dictionary
		var best_record: Dictionary = _pinemhi_best_rows.get(game.game_id, {}) as Dictionary
		if RoomSpecs.backfine_nc == "ghostbest" and best_record.is_empty():
			# BACKFINE NC seam: a Best section stands for a
			# game whose install holds NO Best file, so the
			# no-file-no-section legs fail by name.
			best_record = {"title": game.title, "rows": [{
				"rank": 1, "score": 999999999, "score_text": "999.999.999",
				"player": "GHOST", "when": ""}]}
		spec = RoomSpecs.pinemhi_back_spec(game, record, best_record)
	spec["spine_side"] = ""
	spec["footer_px"] = RoomSpecs.BOARD_FOOTER_PX if _plinth_nc() else 0
	spec["ink_centre"] = not _plinth_nc()
	return spec


## The flipped card's nodes ({} when the panel has no back
## - a board-mode panel, or an index off the wall).
func _flip_nodes(idx: int) -> Dictionary:
	if idx < 0 or idx >= _panels.size():
		return {}
	var game: GameEntry = _visible_games[idx]
	# FIX140: the flip belongs to the CARD panel - fetch its
	# own entry (a board-mode entry for the same game is a
	# different panel and has no back to turn).
	# FIX141: at this seat - in the library the seat is ""
	# and the one card per game is the only fetch there is.
	var nodes: Dictionary = pool_nodes(game.game_id, "card", pool_seat_for_idx(idx))
	if nodes.is_empty():
		return {}
	return nodes


## A real capture is never the factory's fallback: the
## fallback solid is 4x4, every real face renders at its
## spec size (hundreds of pixels). The blank-face heal
## (GRADFIX4 item 6, carried into the flip) keys on this.
func _tex_is_real(tex: Texture2D) -> bool:
	return tex != null and tex.get_width() > 16 and tex.get_height() > 16


## (Re)render the flipped card's back for its standing key:
## a no-op when the applied texture already serves the key
## with a real capture, or when that render is in flight.
## The render is the factory's ordinary async path - it
## never blocks a frame, and the turn never waits for it:
## a back whose face is still landing shows nothing (the
## clear texture - GRADFIX15's frameless law), then the
## content swaps in (the heal below keeps retrying a
## fallback landing, bounded).
func _refresh_card_back() -> void:
	if _flip_idx < 0:
		return
	var nodes: Dictionary = _flip_nodes(_flip_idx)
	if nodes.is_empty():
		return
	if _flip_key == "":
		_flip_key = _card_back_key(_flip_idx)
	if _flip_tex_key == _flip_key and _flip_tex_real:
		return
	if _flip_render_key == _flip_key:
		return
	_flip_render_key = _flip_key
	_render_card_back(_flip_idx, _flip_key)


func _render_card_back(idx: int, key: String) -> void:
	var nodes: Dictionary = _flip_nodes(idx)
	if nodes.is_empty():
		if _flip_render_key == key:
			_flip_render_key = ""
		return
	var spec: Dictionary = _card_back_spec(idx)
	# The back is a CARD face: it renders at the card's own
	# face size (the BACK_FACE_PX constant - the card's
	# aspect, decoupled from the standing board's size by
	# GRADFIX8's widening), never through the state-panel
	# seams (oldlayout/shortpage resize the board-mode
	# state panels, not a card).
	var tex: Texture2D = await _factory.render_texture(spec, RoomSpecs.BACK_FACE_PX)
	if tex == null or idx != _flip_idx or key != _flip_key:
		if _flip_render_key == key:
			_flip_render_key = ""
		return
	_flip_render_key = ""
	var real: bool = _tex_is_real(tex)
	if debug_gf4_nc == "solidboard" and real:
		# NC (PVLDS_GRADFIX4_NC=solidboard): the field's
		# fault, restored on the flip's back - the render
		# lands the factory's fallback solid and the
		# pre-GRADFIX4 bookkeeping counts it as the face, so
		# the heal never re-renders it and the blank-board
		# leg fails by name. Every render lands the solid
		# under the NC (the single-slot bookkeeping reason
		# is in the retired board render's history).
		tex = TextureFactory.make_solid(Color(0.055, 0.055, 0.095))
		real = true
	var bmat: StandardMaterial3D = nodes["back_mat"] as StandardMaterial3D
	# GRADFIX15 (item 1): only a real capture stamps the back
	# (the solidboard NC's counterfeit counts itself real
	# above, as its seam requires). A fallback landing leaves
	# the clear texture standing and tex_real false, so the
	# blank-back heal re-issues the render, bounded - a
	# frameless back never stands as a dark slab.
	if bmat != null and real:
		bmat.albedo_texture = tex
	nodes["back_key"] = key
	nodes["back_tex_real"] = real
	_flip_tex_key = key
	_flip_tex_real = real
	# GRADFIX13 (item 2): no back Launch exists to dress -
	# this tail runs only under the plinth NC, where the
	# minted button wears the same two faces as the front's
	# (the shared button cache), seated on the spec's
	# plinth; in the Tournament Room it stands only for a
	# challenge he owns - the board spec's own law, the
	# pick-side of which _apply_flip_side enforces.
	var blq: ClickableQuad = nodes["back_launch"] as ClickableQuad
	if blq != null:
		var failed: bool = _visible_games[idx].game_id == _failed_game_id
		var blabel: String = "FAILED" if failed else "LAUNCH"
		var bkey: String = blabel + "|" + ("a" if not failed else "p")
		var ltex: Texture2D = _btn_tex_cache.get(bkey) as Texture2D
		if ltex == null:
			ltex = await _factory.render_texture(
				RoomSpecs.button_spec(blabel, not failed), Vector2i(512, 164))
			if ltex != null:
				_btn_tex_cache[bkey] = ltex
		if ltex != null and idx == _flip_idx and key == _flip_key:
			blq.set_texture(ltex)


## The blank-back heal (the GRADFIX4 companions' heal, on
## the flipped card): while a back stands open, if its
## standing key's applied face is missing or a fallback
## solid, re-issue the render - throttled, and bounded per
## key so a truly broken renderer costs five renders, not
## a spin.
func _heal_card_back() -> void:
	if _flip_idx < 0 or not _flip_open or _flip_key == "" or _flip_render_key != "":
		return
	if _flip_tex_key == _flip_key and _flip_tex_real:
		return
	if _flip_retry_key != _flip_key:
		_flip_retry_key = _flip_key
		_flip_retries = 0
	if _flip_retries >= BOARD_TEX_MAX_RETRIES:
		return
	var now: int = Time.get_ticks_msec()
	if now - _flip_retry_msec < BOARD_TEX_RETRY_MS:
		return
	_flip_retry_msec = now
	_flip_retries += 1
	_refresh_card_back()


## The showing side of a panel, applied: past the turn's
## midpoint the BACK stands (front face, frame, plate,
## label and front Launch hidden; back assembly shown, its
## Launch pickable under the standing laws); before it, the
## FRONT stands and the back is hidden and unpickable.
## Called on every midpoint crossing and wherever a
## standing visibility changes underneath a flipped card
## (a face landing re-derives the plate - see _fill_one_face).
func _apply_flip_side(idx: int, back_up: bool) -> void:
	if idx < 0 or idx >= _panels.size():
		return
	var nodes: Dictionary = _flip_nodes(idx)
	var q: ClickableQuad = _panels[idx]
	if nodes.is_empty() or q == null:
		return
	q.set_face_shown(not back_up)
	var frame: MeshInstance3D = nodes.get("frame") as MeshInstance3D
	if frame != null:
		frame.visible = not back_up
	if idx < _panel_plates.size() and _panel_plates[idx] != null:
		# The plate/label follow the face fill's own law on
		# the front (an art face wears them, a title card
		# does not - _fill_one_face owns that fact via the
		# standing face key); the swap only ever ADDS the
		# back's claim: while the back is up both hide.
		var from_art: bool = str(_panel_face_key.get(_visible_games[idx].game_id, "")) != "" \
			and _panel_art_aspect[idx] > 0.0
		if OS.get_environment("PVLDS_GRAD_NC") == "noplate":
			from_art = false ## the nameplate NC's removal stands on both sides of the turn
		_panel_plates[idx].visible = not back_up and from_art
		_panel_labels[idx].visible = not back_up and from_art
	# FIX162: the mark word rides the same discipline as the
	# nameplate — hidden while the back stands, re-derived
	# from the standing mark when the front returns.
	var ml: Label3D = nodes.get("mark_label") as Label3D
	if ml != null:
		if back_up:
			ml.visible = false
		else:
			_sync_mark_label(idx, _visible_games[idx])
	if idx < _panel_launches.size() and _panel_launches[idx] != null:
		_panel_launches[idx].pick_enabled = not back_up and _mode == "wall" \
			and _panels[idx].visible and not (_tournament and not _tournament_launchable(idx))
	var back: Node3D = nodes["back"] as Node3D
	if back != null:
		back.visible = back_up
	var blq: ClickableQuad = nodes["back_launch"] as ClickableQuad
	if blq != null:
		var launchable: bool = not _tournament or _tournament_launchable(idx)
		blq.visible = back_up and launchable
		blq.pick_enabled = back_up and launchable and _mode == "wall" and _panels[idx].visible


## The flip's cubic in-out ease: slow at both ends of the
## turn, honest speed through the edge-on midpoint - the
## "quick, neat" profile (FLIP_SEC for the whole half-turn).
static func flip_ease(t: float) -> float:
	if t < 0.5:
		return 4.0 * t * t * t
	return 1.0 - pow(-2.0 * t + 2.0, 3.0) / 2.0


## Per-frame flip drive, from _update_pop beside the pop's
## own walk: the closing conditions are read fresh (the
## centre moved, the view left the wall), the progress
## walks toward its target, the pivot turns, and the
## showing side swaps at the midpoint. A resting room with
## no turn standing pays one comparison.
func _update_flip(delta: float) -> void:
	if _flip_idx < 0:
		return
	if _flip_idx >= _panels.size():
		_snap_flip_shut()
		return
	# Closing conditions: the centre left the flipped card,
	# or the room left the plain wall (detail, placard,
	# SETUP panel, the load wait). The turn closes; it never
	# holds the room hostage while doing so.
	if _flip_open and (_centre_index != _flip_idx or _mode != "wall" or _placard_up or _decl_up \
			or _setup_panel_up or _launching_game_id != ""):
		_flip_open = false
	var target: float = 1.0 if _flip_open else 0.0
	if _flip_t != target:
		var was_back: bool = _flip_t >= 0.5
		_flip_t = move_toward(_flip_t, target, delta / FLIP_SEC)
		var q: ClickableQuad = _panels[_flip_idx]
		if q != null:
			q.set_flip_angle(flip_ease(_flip_t) * PI)
			var is_back: bool = _flip_t >= 0.5
			if is_back != was_back:
				_apply_flip_side(_flip_idx, is_back)
	if _flip_t == 0.0 and not _flip_open:
		if _flip_advance and _tournament and _centre_index == _flip_idx and _mode == "wall" \
				and not _placard_up and not _decl_up and not _setup_panel_up and _launching_game_id == "":
			# FIX187 (Part B): the advance lands - reopen on
			# the full board under the stage-2 key instead of
			# clearing. (FIX188: reached only under the
			# threestop NC - the standing cycle opens at
			# stage 2 and never sets the advance.) Any
			# closing condition standing (the
			# centre moved, the room left the wall) vetoes the
			# reopen and the flip simply closes, like any
			# other.
			_flip_advance = false
			_flip_open = true
			_flip_key = _card_back_key(_flip_idx)
			_flip_tex_key = ""
			_flip_tex_real = false
			_flip_render_key = ""
			_flip_retry_key = ""
			_flip_retries = 0
			_refresh_card_back()
		else:
			# The turn is home: clear the standing state (the
			# pivot already rests at 0 and the front stands).
			_flip_idx = -1
			_flip_stage = 0
			_flip_advance = false
			_flip_key = ""
			_flip_tex_key = ""
			_flip_tex_real = false
			_flip_render_key = ""
	elif _flip_open:
		_heal_card_back()


## Smoke support: the flip's standing state - the turned
## card, the turn's progress and angle, which side shows,
## and the back's applied-texture bookkeeping (the heal's
## facts, readable: standing key, applied key, real or
## fallback).
func flip_state() -> Dictionary:
	var out: Dictionary = {
		"active": _flip_idx >= 0,
		"idx": _flip_idx,
		"t": _flip_t,
		"open": _flip_open,
		"angle_deg": 0.0,
		"back_up": _flip_t >= 0.5,
		"standing_key": _flip_key,
		"texture_key": _flip_tex_key,
		"texture_real": _flip_tex_real,
		"centre_index": _centre_index,
		# FIX187: the cycle's stage (0 = no flip standing,
		# 1 = front turned to the first back - the library's
		# PINemHi back, or, under FIX188's threestop NC, the
		# tournament condensed board - 2 = the tournament
		# full board, the cycle's standing back since
		# FIX188) and the standing back's kind, for the
		# harness's cycle legs.
		"stage": _flip_stage if _flip_idx >= 0 else 0,
		"board_kind": "" if _flip_idx < 0 else ("full" if _tournament and _flip_stage >= 2 else ("condensed" if _tournament else "pinemhi")),
	}
	if _flip_idx >= 0 and _flip_idx < _panels.size():
		var q: ClickableQuad = _panels[_flip_idx]
		if q != null:
			out["angle_deg"] = rad_to_deg(q.flip_angle())
			out["game_id"] = _visible_games[_flip_idx].game_id
			var nodes: Dictionary = _flip_nodes(_flip_idx)
			if not nodes.is_empty():
				var back: Node3D = nodes["back"] as Node3D
				out["back_visible"] = back != null and back.visible
				var bmat: StandardMaterial3D = nodes["back_mat"] as StandardMaterial3D
				out["has_back_texture"] = bmat != null and bmat.albedo_texture != null
				out["back_texture"] = bmat.albedo_texture if bmat != null else null
				out["back_launch_pickable"] = (nodes["back_launch"] as ClickableQuad) != null \
					and (nodes["back_launch"] as ClickableQuad).pick_enabled
	return out


func _on_select(quad: ClickableQuad) -> void:
	if quad == null or not quad.pick_enabled:
		return
	_boot_guard = false ## a delivered select is a genuine act: the boot seating guard's work is done (see setup)
	_activate(quad)


func _activate(quad: ClickableQuad) -> void:
	if _setup_panel_up:
		# While the SETUP panel stands, its eight buttons are
		# the room: everything else refuses. The pick flags
		# already say so for the pointer; this is the lock for
		# the keyboard/gamepad paths, which activate the
		# focused quad directly.
		match quad.action_id:
			"setup_panel_back":
				quad.pulse()
				hide_setup_panel()
			"setup_panel_scan":
				if not _setup_scanning:
					quad.pulse()
					setup_panel_scan_requested.emit()
			"setup_panel_download":
				if _setup_downloader != null and not _setup_downloader.is_downloading():
					quad.pulse()
					_start_setup_panel_download()
			"setup_panel_ipdb":
				quad.pulse()
				set_setup_panel_message("Re-applying the bundled IPDB snapshot - the coverage line below counts it...")
				setup_panel_ipdb_requested.emit()
			"setup_panel_wovp_paste":
				quad.pulse()
				_paste_wovp_key()
			"setup_panel_wovp_test":
				quad.pulse()
				set_setup_panel_message("Testing the saved WoVP key...")
				wovp_key_test_requested.emit()
			"setup_setting_stars":
				quad.pulse()
				var modes: Array[String] = ["layered", "flat", "off"]
				var next: String = modes[(modes.find(_starfield_mode) + 1) % modes.size()]
				set_starfield_mode(next)
				display_settings_changed.emit()
				_request_setup_panel_render(true)
			"setup_setting_wall_motion":
				quad.pulse()
				var next_mode: String = "stepped" if _wall_motion_mode == "smooth" else "smooth"
				set_wall_motion_mode(next_mode)
				set_setup_panel_message("Wall motion: the wall will roll smoothly on a held stick - saving..." if next_mode == "smooth" else "Wall motion: the wall will step one card at a time - saving...")
				wall_motion_toggled.emit(next_mode)
				_request_setup_panel_render(true)
			"setup_setting_pinemhi_watcher":
				quad.pulse()
				_pinemhi_manage_watcher = not _pinemhi_manage_watcher
				set_setup_panel_message("PINemHi watcher: LaunchPin will run the watcher while LaunchPin is open - saving..." if _pinemhi_manage_watcher else "PINemHi watcher: LaunchPin will not run the watcher - saving...")
				pinemhi_watcher_toggled.emit(_pinemhi_manage_watcher)
				_request_setup_panel_render(true)
			"setup_setting_edge_arrows":
				quad.pulse()
				_edge_arrows = not _edge_arrows
				set_setup_panel_message("Edge arrows: the wall's edge chevrons will show when a scroll is available - saving..." if _edge_arrows else "Edge arrows: the wall's edge chevrons will stay hidden - saving...")
				edge_arrows_toggled.emit(_edge_arrows)
				_update_scroll_arrows()
				_request_setup_panel_render(true)
			"setup_setting_vr_stick_scroll":
				quad.pulse()
				_vr_stick_scroll = not _vr_stick_scroll
				if _rig != null:
					_rig.vr_scroll_enabled = _vr_stick_scroll
				set_setup_panel_message("VR sticks scroll wall: the VR controllers' sticks will scroll the wall - saving..." if _vr_stick_scroll else "VR sticks scroll wall: the VR controllers' sticks will not scroll the wall - saving...")
				vr_stick_scroll_toggled.emit(_vr_stick_scroll)
				_request_setup_panel_render(true)
			"setup_setting_hold_resident":
				quad.pulse()
				_hold_resident = not _hold_resident
				set_setup_panel_message("Stay in VR between tables: LaunchPin will stay in the room while a table plays, and the room will return when it exits - saving..." if _hold_resident else "Stay in VR between tables: LaunchPin will exit while a table plays, as before - saving...")
				hold_resident_toggled.emit(_hold_resident)
				_request_setup_panel_render(true)
		return
	if _submit_panel_up:
		# ROOMSUBMIT: while the submit panel stands, its
		# stops are the room - the same lock the SETUP panel
		# keeps, for the same reason (the pick flags say it
		# for the pointer; this is the lock for the pad and
		# keyboard paths).
		match quad.action_id:
			"submit_shot":
				quad.pulse()
				_set_focused(quad) ## focus is the selection: the shot stands large (see _set_focused)
			"submit_send":
				quad.pulse()
				_submit_panel_send()
			"submit_back":
				quad.pulse()
				hide_submit_panel()
		return
	if _submissions_panel_up:
		# CHECKLIST: while the submissions panel stands,
		# its one stop is the room - the same lock.
		if quad.action_id == "submissions_back":
			quad.pulse()
			hide_submissions_panel()
		return
	if _decl_up:
		# While the declaration stands, everything else is
		# inert - the placard's lock, word for word.
		if quad.action_id == "decl_back":
			quad.pulse()
			hide_declaration()
		return
	if _placard_up:
		# While the placard stands, everything else is inert. The
		# pick flags already say so for the pointer; this is the
		# lock for the keyboard/gamepad paths, which activate the
		# focused quad directly.
		if quad.action_id == "placard_back":
			quad.pulse()
			hide_setup_placard()
		return
	if _launching_game_id != "":
		# The load wait is deaf (see begin_launch): NO quad
		# activates until the wait settles - not EXIT, not SETUP,
		# not a card. Every input path funnels through here, so
		# this one refusal covers pointer, keyboard, and gamepad.
		return
	if _mode == "detail":
		if quad.action_id.begins_with("detail"):
			quad.pulse()
			_detail.handle(quad)
		return
	match quad.action_id:
		"panel":
			var game: GameEntry = _scanner.game_by_id(quad.payload)
			if game != null:
				quad.pulse()
				# FIX157: remember which panel opened this
				# detail - if its Play launches, that panel's
				# seat is the launch's seat (see _detail_seat).
				_detail_seat = pool_seat_for_idx(_panels.find(quad))
				_open_detail(game)
		"panel_launch":
			var game2: GameEntry = _scanner.game_by_id(quad.payload)
			if game2 != null:
				var build: TableBuild = game2.resolve_default_build(_store)
				if build != null:
					quad.pulse()
					# FIX140: the plinth rides a panel -
					# record that panel's seat mode for the
					# marker writer, as _launch_focused_card
					# does for the A-press. The plinth's root
					# is the panel quad up its parent chain.
					var owner: Node = quad
					while owner != null and not _panels.has(owner as ClickableQuad):
						owner = owner.get_parent()
					var oidx: int = _panels.find(owner as ClickableQuad) if owner != null else -1
					_launch_panel_mode = "board" if (oidx >= 0 and _tourn_board_panel_idx(oidx)) else "card"
					_launch_panel_seat = pool_seat_for_idx(oidx) ## FIX141: the pressed panel's seat, beside its mode
					_launch_seat = _launch_panel_seat ## FIX157: the launch's seat, for the origin record
					_selected_game_id = game2.game_id
					_persist_view()
					launch_requested.emit(game2, build)
		"rail":
			quad.pulse()
			_handle_rail(quad.payload)
		"letter":
			quad.pulse()
			_jump_to_letter(quad.payload)


## Launch the focused card's default build. Through
## GRADFIX12 this press routed through _activate on the
## card's own Launch quad - the path was literally the
## button's. GRADFIX13 (item 2) strips the plinth, so the
## press now does the button's work directly: the default
## build resolves, the selection persists, and
## launch_requested fires - the same outcome the button's
## "panel_launch" branch of _activate produced, minus the
## quad. (That branch survives for the plinth NC's minted
## buttons, whose pointer clicks still land on it.) The
## tournament law the button's visibility carried is
## applied here instead: a challenge he does not own does
## not launch. Only a PANEL focused in plain wall mode
## counts: rail focus, the detail view, and the SETUP
## placard all leave it inert, and the load wait refuses at
## the poll's deaf gate. A press that lands mid page-slide
## fires the card focus still sits on (the page on screen);
## the slide's pending travel then drops whole at its far
## point, by its own rule.
func _launch_focused_card() -> void:
	if _mode != "wall" or _placard_up or _decl_up or _setup_panel_up or _submit_panel_up or _focused == null:
		return
	var idx: int = _panels.find(_focused)
	if idx < 0 or idx >= _visible_games.size():
		return
	if _tournament and not _tournament_launchable(idx):
		return
	var game: GameEntry = _visible_games[idx]
	if game == null:
		return
	var build: TableBuild = game.resolve_default_build(_store)
	if build == null:
		return
	# FIX140: record the pressed seat's mode before the
	# signal fires - begin_launch's marker writer keys on
	# it, and with a panel per mode the game alone no longer
	# names the panel that was pressed.
	# FIX141: the pressed seat's seat rides beside the mode -
	# with a panel per row the mode alone no longer names it
	# either.
	_launch_panel_mode = "board" if _tourn_board_panel_idx(idx) else "card"
	_launch_panel_seat = pool_seat_for_idx(idx)
	_launch_seat = _launch_panel_seat ## FIX157: the launch's seat, for the origin record
	_selected_game_id = game.game_id
	_persist_view()
	launch_requested.emit(game, build)


## A on the pad (and Enter/Space on the keyboard, A's
## equivalent): the context press. On a wall card, A STARTS
## the card - it routes to _launch_focused_card above
## (Chris's ruling, 2026-10-26: "A should start, Y should be
## more info" - A is the button the thumb expects to mean
## go). Everywhere else A keeps the meaning it always had:
## activate the focused quad - rail stops, detail buttons,
## SETUP panel rows, the placard's BACK.
func _a_press() -> void:
	if _focused == null:
		return
	if _mode == "wall" and not _placard_up and not _decl_up and not _setup_panel_up and not _submit_panel_up and _panels.has(_focused):
		_launch_focused_card()
	else:
		_activate(_focused)


## Y on the pad (and KEY_Y on the keyboard): FLIP the
## focused card (GRADFIX6 item 1 - Chris's ruling, 2026-10-31:
## "back to how we originally had the concept: Y button
## flips the card"). The card turns in its seat: the back
## carries the table's data (and its Launch button), a
## second Y turns it back. This replaces Y's More Info
## binding outright - the detail view still stands behind
## the pointer's click on a card, which is where build
## picking lives. Only a PANEL focused in plain wall mode
## counts: rail focus, the detail view, the SETUP panel,
## and the placard all leave Y inert, as does the load wait
## (the poll's deaf gate at the call site). Under the
## noflip NC the press is inert (the pre-flip world).
func _info_focused_card() -> void:
	if _tournament:
		# ROOMSUBMIT: Y in the Tournament Room opens the
		# SUBMIT panel for the focused challenge (see
		# _open_submit_for_focused). GRADFIX7's inertness
		# was about the FLIP - boards stand open beside
		# their cards, nothing needs turning - and the flip
		# stays refused here: no card turns in tournie,
		# ever. Y's new business is the panel, which is not
		# a flip: the tournie plate's controls line names
		# the command itself ("Y - SUBMIT A SCORE").
		_open_submit_for_focused()
		return
	if _mode != "wall" or _placard_up or _decl_up or _setup_panel_up or _focused == null:
		return
	if not _panels.has(_focused):
		return
	if _flip_disabled():
		return
	_toggle_flip(_panels.find(_focused))


## Rail handling. Page travel (page_prev / page_next) is the
## one branch that does not rebuild: it jumps the centre a
## page of shelf indices and the drum swings to it (see
## _page_travel). after_swap is a press's focus landing, run
## in the press's own frame; pointer and keyboard travel
## pass none.
## BACKSTEP (Chris, 2026-11-07: "B button needs to return
## to main screen from favorites screen"): the pad BACK's
## first step. Standing in a library FILTER VIEW - anything
## but ALL: FAVORITES (his named case), VR, RECENTS, NEW -
## BACK returns to the MAIN SCREEN (the ALL wall) instead
## of leaving; only a BACK from the ALL wall itself runs
## the exit, exactly as it always has. The step rides the
## rail's own filter press, so the wall, the strip's
## standing section, the focus landing and the persisted
## view all change exactly as if the player had pressed
## ALL - and the letter net leaves with the view, as it
## does on every filter press. Returns true when the step
## was taken (the caller must NOT continue to the exit).
## SORT is a sort, not a view, and never steps; a letter
## landing is a position inside the standing view, so the
## step keys on _filter alone. The detail view and the
## Tournament Room never step - the caller gates those,
## and the mode check here is the second lock. Under the
## NC (PVLDS_BACKSTEP_NC=oldback) the step never happens:
## BACK from a filter view skips the main screen again.
func _back_step_to_all() -> bool:
	if debug_backstep_nc == "oldback":
		return false
	if _tournament or _mode != "wall" or _filter == "all":
		return false
	_handle_rail("filter:all")
	return true


func _handle_rail(key: String, after_swap: Callable = Callable()) -> void:
	if key.begins_with("filter:") or key == "sort" or key == "page_prev" or key == "page_next":
		# Browsing onward retires the last launch's marks.
		_failed_game_id = ""
		_status_note = ""
	if key.begins_with("filter:"):
		_filter = key.trim_prefix("filter:")
		_letter_net = "" ## a filter press leaves the net view: the wall it rebuilds is the filter's own set
		_exit_tournament() ## and the Tournament Room - the views are alternatives, never layers
		_page = 0
		_centre_index = 0
		_recompute_visible()
		_rebuild_wall()
		_persist_view()
		# FIX184: the landing names the filter IN FORCE,
		# not the one pressed. _recompute_visible's
		# empty-filter guard may have rewritten _filter
		# to ALL (the banner says why); landing on the
		# pressed stop then left focus sitting on (say)
		# VR while ALL stood lit — and B from there fell
		# through _back_step_to_all (false in ALL) to
		# the exit, quitting where the player expected
		# "back". The NC restores the pressed landing.
		if debug_fix184_nc == "pressedland":
			_land_on_rail_stop(key)
		else:
			_land_on_rail_stop("filter:" + _filter)
	elif key == "sort":
		var idx: int = SORTS.find(_sort)
		_sort = SORTS[(idx + 1) % SORTS.size()]
		_letter_net = "" ## a sort press leaves the net view too - the net's order was title order by definition
		_exit_tournament()
		_page = 0
		_centre_index = 0
		_recompute_visible()
		_rebuild_wall()
		_persist_view()
		_land_on_rail_stop(key)
	elif key == "tournament":
		if _tournament:
			# Already standing in it: the press is a refresh
			# (the same ask REFRESH makes), focus unmoved -
			# FOCUSFIX makes the code keep the comment's word:
			# it used to land on the stop, yanking a card
			# focus to the bar. The NC restores the yank.
			tournament_refresh_requested.emit()
			if debug_focus_nc == "tournland":
				_land_on_rail_stop(key)
		else:
			_enter_tournament()
	elif key == "wovp_refresh":
		# A stop in every view (GRADFIX16 item 1): the press
		# asks Main to re-pull the WoVP boards wherever it is
		# pressed from, and focus lands on the stop pressed.
		tournament_refresh_requested.emit()
		_land_on_rail_stop(key)
	elif key == "page_prev":
		if _page > 0:
			_page_travel(-1, _page_travel_landing(key, after_swap))
	elif key == "page_next":
		if _page < page_count() - 1:
			_page_travel(1, _page_travel_landing(key, after_swap))
	elif key == "desk":
		# SETUP: in the headset the operations live in the room
		# now (the SETUP panel - the view may bend, it may not
		# break); flat, the desk pass takes the viewport as
		# always (Main routes the signal).
		if _xr_enabled:
			show_setup_panel()
		else:
			setup_requested.emit()
	elif key == "exit":
		exit_requested.emit()


## A rail activation keeps focus on the bar (Chris's field
## report, 2026-10-25): a filter or sort press rebuilds the
## wall, and the rebuild drops focus - the next step then
## landed on the first card at the top of the window, and the
## player had to tap tap tap back down to the bar they were
## just using. The landing rule for rail-caused rebuilds:
## focus takes the SAME stop that was activated (the rail is
## persistent furniture, so the quad is the same instance),
## whether the press came from the pad's focus or the pointer.
## Page travel keeps its own landing (the bumper rule), and
## rebuilds with other causes - detail close, launch failure,
## library refresh - keep the landings they already had.
func _land_on_rail_stop(key: String) -> void:
	var rq: ClickableQuad = _rail_quads.get(key) as ClickableQuad
	if rq != null:
		_set_focused(rq)


## The focus landing a page-travel press rides with. A press
## that brings its own (the bumpers') keeps it - focus keeps
## its PLACE across a bumper flip, untouched. A press without
## one (the pad or the pointer activating the arrow itself)
## lands on the arrow that was pressed, at the slide's far
## point: the landing rule above was wired for filter and
## sort in the 2026-10-25 round but never for page travel,
## so an arrow press rebuilt the wall at the far point,
## the rebuild cleared focus to nothing, and the player's
## next step landed on the first card at the top of the
## wall - "tap-tap-tap back down to arrow" (Chris,
## 2026-10-27). The hole is older than the letter round:
## the same shape stands at 25fd4e5 (the rebuild's focus
## clear, the arrow's landingless call, the filter/sort-only
## landing). A clamped press (first/last page) starts no
## slide and no rebuild, so focus never leaves the arrow
## there either. The NC value "pager" drops the landing,
## restoring the hole for the harness.
func _page_travel_landing(key: String, after_swap: Callable) -> Callable:
	if after_swap.is_valid():
		return after_swap
	if debug_focus_nc == "pager":
		return Callable()
	return Callable(self, "_land_on_rail_stop").bind(key)


## CHECKLIST: X's one door. In the library X is the
## favourite toggle (below); in the Tournament Room X
## raises the submissions panel - the receipt book that
## used to stand on the desk. The pick is by room, never
## by focus: the Tournament Room carries no favourites
## (the toggle refuses there), and the library carries
## no submissions. While any panel or the placard owns
## the room, X does nothing at all.
func _x_press() -> void:
	if _submissions_panel_up or _submit_panel_up or _setup_panel_up or _placard_up or _decl_up:
		return
	if _tournament:
		show_submissions_panel()
	else:
		_toggle_focused_favorite()


## X on the pad (and KEY_X on the keyboard): toggle the
## focused card's favorite, through the same store the detail
## view's Favorite quad writes - so the wall, the detail view,
## and the file on disk never disagree - persisted on the
## spot, like the detail toggle. Only a PANEL focused in plain
## wall mode counts: rail focus, the detail view (its own
## Favorite quad owns the toggle there), the SETUP placard,
## and the load wait all leave X inert.
##
## The card's face re-renders in place so the favorite mark
## (the panel face's FAVORITE chip, the art face's star badge)
## appears or clears where the player is looking. The one
## structural case: X-ing OFF a card while browsing the
## FAVORITES filter removes the card from the visible set, so
## the wall recomputes and rebuilds; the landing rule there is
## the panel that took the removed card's slot, clamped to the
## wall's last panel - and if the set emptied, the recompute's
## empty-filter guard has already fallen back to ALL, whose
## first panel takes the focus.
func _toggle_focused_favorite() -> void:
	if _mode != "wall" or _placard_up or _decl_up or _setup_panel_up or _launching_game_id != "" or _focused == null or _tournament:
		# The Tournament Room is a standings surface, not a
		# browsing one: X is inert there (a board face carries
		# no favorite mark to flip, and the in-place re-render
		# would paint a game face over the board).
		return
	var idx: int = _panels.find(_focused)
	if idx < 0:
		return
	if idx >= _visible_games.size():
		return
	var game: GameEntry = _visible_games[idx]
	var now_on: bool = not _store.is_favorite(game.game_id)
	_store.set_favorite(game.game_id, now_on)
	_store.save_to_disk()
	if _filter == "favorites" and not now_on:
		_recompute_visible()
		_rebuild_wall()
		_persist_view()
		if not _panels.is_empty():
			var land: int = mini(idx, _panels.size() - 1)
			_set_centre(land, true)
			_set_focused(_panels[land])
		return
	_rerender_panel_face(idx)


## Re-render one wall panel's face in place (the X favorite
## toggle's feedback): the face key carries the favorite
## flag, so the window fill's one-face path re-renders it -
## same ranking, same strip law, same power-on debt settling
## as any face arrival.
func _rerender_panel_face(idx: int) -> void:
	_fill_one_face(idx, _gen)


## A page change's ride on the drum: the centre jumps one
## page of shelf indices (PAGE_SIZE) and the drum SWINGS to
## it - the flat wall's out-and-back slide is retired with
## the wall itself; travel on a standing wall is always the
## swing now. The press's focus landing runs in the same
## frame (the drum glides under it): the rail/bumper landing
## laws are unchanged, only their timing - there is no far
## point on a drum, because there is no swap. A press that
## lands mid-swing simply retargets the swing.
func _page_travel(step: int, after_swap: Callable) -> void:
	if _mode != "wall" or _placard_up or _decl_up or _setup_panel_up or _launching_game_id != "":
		return
	var target_page: int = clampi(_page + step, 0, page_count() - 1)
	var idx: int = clampi(target_page * PAGE_SIZE, 0, maxi(0, _visible_games.size() - 1))
	_set_centre(idx)
	_persist_view()
	if after_swap.is_valid():
		after_swap.call()
	elif debug_focus_nc == "pager" and not _panels.is_empty():
		# The NC's fault, restated for the drum: the flat
		# wall lost the arrow because its page swap rebuilt
		# the wall and the rebuild cleared focus; the drum
		# has no rebuild in its page travel, so the hole
		# cannot reopen on its own - the control drops the
		# focus itself, and the letters leg must convict
		# the drop by name.
		_set_focused(_panels[0])


## The strip's pickable slots, in drawn order: the ONE list
## (slot_keys) filtered to slots that are laid out (visible)
## and lit (pick_enabled) in the current view - the same
## truth _refresh_focusables admits as focus stops. The NC
## value "greyanchors" drops the pick filter, so the anchor
## math runs over greyed slots too and the letters smoke's
## anchor legs fail by name.
func _strip_pickable_keys() -> Array[String]:
	var out: Array[String] = []
	for key: String in _strip_slot_keys():
		var q: ClickableQuad = _strip_quads.get(key) as ClickableQuad
		if q == null or not q.visible:
			continue
		if debug_focus_nc != "greyanchors" and not q.pick_enabled:
			continue
		out.append(key)
	return out


## A TRIGGER press inside the strip country: focus hops
## to the nearest anchor strictly in the press's direction
## over the pickable slots - first, middle, last
## (LetterIndex.anchor_target owns the math, the middle
## rule included, THE-as-net and the clamp law with it).
## POSITIONAL, NO MEMORY: the anchors are recomputed from
## the standing presence on every press, so a filter
## change between presses is absorbed by the next press
## without any state to go stale. Only strip focus moves -
## the wall never turns - and a press at the far anchor
## clamps, spent, focus staying put.
##
## GRADFIX14 SUPERSESSION (a), stated plainly (Chris,
## 2026-11-01): this hop USED to live on the strip's
## BUMPERS (the bumper-anchors round, 2026-10-28, field-
## passed 2026-10-29 - bumpers on the strip should "move
## you to middle, then end"). Under the unified travel
## grammar the hop MOVES to the triggers, unchanged in
## every other respect; the strip's bumpers become
## single-slot steps (see _bumper_page). The NC value
## "stripanchor" (PVLDS_GF14_NC) puts the hop back on the
## bumpers so the grammar legs fail by name.
func _strip_anchor_step(step: int) -> void:
	var current: String = ""
	for k: Variant in _strip_quads.keys():
		if _strip_quads[k] == _focused:
			current = str(k)
			break
	if current == "":
		return
	var target: String = LetterIndex.anchor_target(_strip_pickable_keys(), current, step)
	if target == "":
		return ## clamped at the far anchor (or a degenerate strip): the press is spent
	var q: ClickableQuad = _strip_quads.get(target) as ClickableQuad
	if q != null:
		_set_focused(q)


## The rail stops focus can actually stand on right now,
## in RAIL_FOCUS_ORDER order: the same admission the
## sideways walk uses (pickable and in the focusable set -
## wovp_refresh stands in every view since GRADFIX16
## item 1). The rail's trigger anchors are computed over
## THIS live list, recomputed on every press, so a view
## change between presses is absorbed with no state to go
## stale (the strip anchors' positional rule, carried to
## the rail).
func _rail_focusable_keys() -> Array[String]:
	var out: Array[String] = []
	for key: String in RAIL_FOCUS_ORDER:
		var q: ClickableQuad = _rail_quads.get(key) as ClickableQuad
		if q != null and q.pick_enabled and _focusables.has(q):
			out.append(key)
	return out


## The rail's anchors (GRADFIX14 item 3): first, middle
## and last of the live rail stops - the middle at index
## (count - 1) / 2 of the list, the wall/strip middle rule
## carried to the rail. Ten stops stand in both views
## since GRADFIX16 item 1 (REFRESH live over the library
## too), and the anchors are filter:all / filter:new /
## exit in both. Fewer than three live stops degenerate
## honestly, exactly as the wall's column anchors do.
func rail_anchor_keys() -> Array[String]:
	var stops: Array[String] = _rail_focusable_keys()
	var out: Array[String] = []
	if stops.is_empty():
		return out
	out.append(stops[0])
	if stops.size() >= 2:
		var mid: String = stops[(stops.size() - 1) / 2]
		if not out.has(mid):
			out.append(mid)
		var last: String = stops[stops.size() - 1]
		if not out.has(last):
			out.append(last)
	return out


## The rail key a quad answers to, or "" when it is not a
## rail quad.
func _rail_key_of_quad(q: ClickableQuad) -> String:
	for k: Variant in _rail_quads.keys():
		if _rail_quads[k] == q:
			return str(k)
	return ""


## A TRIGGER press with a rail stop focused (GRADFIX14
## item 3): focus hops the rail's anchors - first / middle
## / last of the live stops (rail_anchor_keys). The travel
## rule MIRRORS THE WALL'S trigger rule exactly: from a
## non-anchor stop, the nearest anchor STRICTLY in the
## travel direction, wrapping to the far anchor when none
## lies that way; a press while ON an anchor advances to
## the next one, never a no-op, wraps included.
##
## THE RAIL ANALOGUE of the wall law's landing rule,
## stated: the wall's landing preserves the focused ROW
## (band) and the drum centres the column focus lands in.
## The rail is a single row, so there is no band to
## preserve - the landing IS the anchor stop itself, the
## exact quad - and, the mirror image of the wall's
## centre-follows rule, NOTHING follows it: rail focus
## never drives the drum, so the centre index, the swing
## target and the page stand byte-identical across the
## hop, and no filter/sort/view state changes (a hop lands
## ON a stop; it never presses it). With fewer than two
## anchors standing the press is spent (the wall's
## single-column rule, carried over).
func _rail_anchor_step(step: int) -> void:
	var current: String = _rail_key_of_quad(_focused)
	if current == "":
		return
	var stops: Array[String] = _rail_focusable_keys()
	var idx: int = stops.find(current)
	if idx < 0:
		return ## the focused stop is not standing in this view: spent
	var anchors: Array[String] = rail_anchor_keys()
	if anchors.size() < 2:
		return ## nowhere to cycle to: the press is spent
	var target: String = ""
	if step > 0:
		for a: String in anchors:
			if stops.find(a) > idx:
				target = a
				break
		if target == "":
			target = anchors[0] ## wrap: last stop -> first anchor
	else:
		for i: int in range(anchors.size() - 1, -1, -1):
			if stops.find(anchors[i]) < idx:
				target = anchors[i]
				break
		if target == "":
			target = anchors[anchors.size() - 1] ## wrap: first stop -> last anchor
	var q: ClickableQuad = _rail_quads.get(target) as ClickableQuad
	if q != null:
		_set_focused(q)


## A bumper press (GRADFIX14 item 3 - the UNIFIED TRAVEL
## GRAMMAR, Chris, 2026-11-01: "the right bumpers continue
## to navigate the wall while you're down there... If you
## go down to letters, you have to tap-tap-tap through each
## letter"). Controls follow focus - ONE grammar in every
## zone:
## - WALL focus: page travel, UNCHANGED (below): the
##   centre jumps one page of shelf indices (Chris's
##   clarification, 2026-10-24 - the bumpers flip PAGES,
##   never filters; the filters change only via the rail).
##   CLAMPED at both ends, no wrap; focus keeps its PLACE
##   across the flip - a focused panel hands focus to the
##   panel one page over FROM IT (its own index ±
##   PAGE_SIZE, clamped to the shelf's last panel); no
##   focus lands on the first panel of the new centre's
##   window; a clamped press changes nothing at all.
## - RAIL focus: ONE STOP along the rail (the sideways
##   walk's own step, clamps at the rail's ends). The wall
##   does NOT move - no centre, page or filter change.
## - STRIP focus: ONE SLOT along the strip (the sideways
##   walk's own step, greyed slots skipped, clamps at the
##   strip's ends). The wall does NOT move.
## - TOURNAMENT block focus: ONE CARD COLUMN within the
##   block (the pair grid's own sideways step - nearest
##   card column, board columns skipped, band nearest,
##   ends clamp). See the tournament note in the code.
## Inert under the room's standing input law, as shipped:
## the load wait is deaf, the SETUP placard/panel own the
## room, and the detail view is not the wall.
##
## GRADFIX14 SUPERSESSIONS, stated plainly:
## (a) the strip's bumper anchor-hops (field-passed
##     2026-10-29) MOVE to the triggers - strip bumpers
##     are single-slot steps now (NC "stripanchor"
##     restores the hops here);
## (b) rail-focus bumpers STOP driving the wall: the
##     shipped law below kept the rail stop and jumped
##     the centre a page - that branch is gone (NC
##     "railwall" restores it);
## (c) the triggers stop being inert under rail/strip
##     focus - they hop those zones' anchors now (see
##     _trigger_anchor; NC "bartriginert" restores the
##     inertness).
## NOTHING in the bar zone (rail or strip focus) moves
## the wall; nothing on the wall reaches the bar.
func _bumper_page(step: int) -> void:
	if _launching_game_id != "" or _placard_up or _decl_up or _setup_panel_up or _submit_panel_up or _mode != "wall":
		return
	# The strip country spends its bumpers at home
	# (GRADFIX14 supersession (a)): one slot along the
	# strip, the wall untouched. The NC restores the
	# shipped anchor-hop here.
	if _focused != null and _is_strip_quad(_focused):
		if debug_gf14_nc == "stripanchor":
			_strip_anchor_step(step)
			return
		var nq: ClickableQuad = _rail_focus_neighbour(step)
		if nq != null:
			_set_focused(nq)
		return
	# The rail spends its bumpers at home (GRADFIX14
	# supersession (b)): one stop along the rail, the wall
	# untouched. The NC restores the shipped behaviour -
	# the rail branch of the page-travel law below.
	if _focused != null and _is_rail_quad(_focused) and debug_gf14_nc != "railwall":
		var rq: ClickableQuad = _rail_focus_neighbour(step)
		if rq != null:
			_set_focused(rq)
		return
	if _visible_games.is_empty():
		return
	_failed_game_id = ""
	_status_note = ""
	if _focused != null and _panels.has(_focused):
		# TOURNAMENT BUMPERS, stated: today (pre-GRADFIX14)
		# a bumper on a block card ran the page law below -
		# index ± PAGE_SIZE clamped to the block, which on a
		# block smaller than a page is a jump to the far end,
		# not a step. The grammar's consistent form: bumpers
		# step WITHIN the block, one card column (the pair
		# grid's own sideways step, _tourn_side_step), ends
		# clamped, focus following to the stepped column's
		# band-nearest card. The library wall below keeps
		# its page travel untouched.
		if _tournament:
			var tpidx: int = _panels.find(_focused)
			var tnidx: int = _tourn_side_step(tpidx, step)
			if tnidx != tpidx and tnidx >= 0 and tnidx < _panels.size():
				_set_focused(_panels[tnidx])
			return
		var from: int = _panels.find(_focused)
		var target: int = clampi(from + step * PAGE_SIZE, 0, _visible_games.size() - 1)
		if target == from:
			return ## clamped at the shelf's end: the press is spent
		_set_centre(target)
		_set_focused(_panels[target])
		_persist_view()
	elif _focused != null and _is_rail_quad(_focused):
		# Reached only under the NC (supersession (b)'s
		# pre-fix shape): rail focus keeps its stop while
		# the centre jumps a page.
		var target_page: int = clampi(_page + step, 0, page_count() - 1)
		if target_page == _page:
			return
		_set_centre(clampi(target_page * PAGE_SIZE, 0, _visible_games.size() - 1))
		_persist_view()
	else:
		var target_page2: int = clampi(_page + step, 0, page_count() - 1)
		if target_page2 == _page:
			return
		var idx: int = clampi(target_page2 * PAGE_SIZE, 0, _visible_games.size() - 1)
		_set_centre(idx)
		_set_focused(_panels[idx])
		_persist_view()


## The trigger threshold (GRADFIX10 item 4): a joypad
## trigger axis reads DOWN past this value - the same 0.55
## the stick's directional deadzone uses, so the pad's
## analog controls share one "meant it" line.
const TRIGGER_PRESS_THRESHOLD: float = 0.55

## The stick-step thresholds (FIX114): a wall step fires
## when an axis crosses STICK_STEP_THRESHOLD - the shipped
## 0.55, unchanged, so deliberate input feels exactly as it
## always has. STICK_NEUTRAL_BAND is the hysteresis' inner
## line: an axis reads "centred" inside it, and only a pass
## through it re-arms the axis after a refused reversal
## (see _stick_axis_dir).
const STICK_STEP_THRESHOLD: float = 0.55
const STICK_NEUTRAL_BAND: float = 0.30


## FIX114: one axis of the stick-step hysteresis. Returns
## the direction this axis contributes to the step poll
## this frame (-1, 0, or +1) and updates the axis's state
## pair ([latch, locked], rewritten in place). The laws:
## - Inside the neutral band the latch and the lock both
##   clear: the stick has been centred, and the next
##   crossing is a fresh deliberate push.
## - Crossing the step threshold takes the latch in that
##   direction (from centred, or continuing the latched
##   direction) and contributes it; the grey zone between
##   the bands contributes nothing but keeps the latch, so
##   a held stick hovering at the line neither loses its
##   hold nor gains steps it did not earn.
## - Crossing the threshold AGAINST the latch is a
##   reversal without neutral: it contributes nothing and
##   LOCKS the axis - nothing steps on this axis, in
##   either direction, until the stick passes back through
##   neutral. A noisy stick rattling across the threshold
##   (droscoe's Quest-controller report) moves the wall one
##   step - its first crossing is indistinguishable from
##   intent - and never a second one; a deliberate flick
##   through centre re-arms on the way through, so real
##   reversals still answer at once.
func _stick_axis_dir(value: float, state: Array) -> int:
	var latch: int = int(state[0])
	var locked: bool = bool(state[1])
	if absf(value) < STICK_NEUTRAL_BAND:
		state[0] = 0
		state[1] = false
		return 0
	if value > STICK_STEP_THRESHOLD:
		if latch < 0:
			state[1] = true ## reversal without neutral: lock
			return 0
		state[0] = 1
		return 0 if locked else 1
	if value < -STICK_STEP_THRESHOLD:
		if latch > 0:
			state[1] = true ## reversal without neutral: lock
			return 0
		state[0] = -1
		return 0 if locked else -1
	return 0


## The distinct columns the standing view's CARDS occupy,
## in shelf order: every column of the shelf in the library
## (0 .. _columns-1 - the last may stand partial), and in
## the Tournament view only the pair block's card columns
## (board columns carry no card and are never columns a
## focus can land in).
func _card_columns() -> Array[int]:
	var out: Array[int] = []
	if _tournament:
		var seen: Dictionary = {}
		for i: int in range(_visible_games.size()):
			var c: int = _grid_coord(i).x
			if not seen.has(c):
				seen[c] = true
				out.append(c)
		out.sort()
		return out
	for c: int in range(maxi(0, _columns)):
		out.append(c)
	return out


## The wall anchors over a column list (GRADFIX10 item 4):
## first, middle and last - the middle at index
## (count - 1) / 2 of the list, the letter strip's own
## middle rule (LetterIndex.anchor_keys) carried to the
## wall. Fewer than three distinct columns degenerate
## honestly: two columns give two anchors (no centre
## exists to name), one column gives one.
func _wall_anchor_columns() -> Array[int]:
	var cols: Array[int] = _card_columns()
	var out: Array[int] = []
	if cols.is_empty():
		return out
	out.append(cols[0])
	if cols.size() >= 2:
		var mid: int = cols[(cols.size() - 1) / 2]
		if not out.has(mid):
			out.append(mid)
		var last: int = cols[cols.size() - 1]
		if not out.has(last):
			out.append(last)
	return out


## The standing view's wall anchors (the input smoke reads
## the room's anchors the way the other smokes read theirs).
func wall_anchor_columns() -> Array[int]:
	return _wall_anchor_columns()


## One trigger press's wall-anchor step (GRADFIX10 item 4):
## focus jumps to the next anchor in the press's direction -
## RT steps forward (left -> middle -> right -> wraps to
## left), LT steps backward (right -> middle -> left ->
## wraps to right). FROM A NON-ANCHOR COLUMN the rule is
## the nearest anchor STRICTLY in the travel direction,
## wrapping to the far anchor when none lies that way (the
## strip anchors' positional rule, with wrap in place of
## their clamp - a cycle, Chris's word, never dead-ends).
## A press while ON an anchor advances to the next one,
## never a no-op, wraps included.
##
## LANDING: the focused ROW (band) is kept - the landing
## panel is the anchor column's card on the same band when
## the column has one; at the shelf's edge geometry, where
## the anchor column stands partial (the last column of a
## shelf whose count is not a multiple of the band count),
## the landing is that column's card NEAREST the focused
## band. _set_centre + focus together: per the focus law
## the drum centres the anchor column the focus lands in.
##
## Gating and scope, stated as decisions:
## - The load wait is deaf, the SETUP placard/panel own the
##   room, and the detail view is not the wall: inert there
##   (the bumper law, shared).
## - GRADFIX14 (item 3, the unified travel grammar): the
##   triggers hop the FOCUSED zone's anchors in every
##   zone. A CARD focus rides the wall anchors (below,
##   unchanged). A RAIL focus hops the rail's anchors
##   (first / middle / last of the live rail stops - see
##   _rail_anchor_step for the travel rule and the rail
##   analogue of this landing law). A STRIP focus hops
##   the strip's pickable anchors (see _strip_anchor_
##   step - the hop the bumpers used to own).
##   SUPERSESSION (a): the strip's anchor hop moved from
##   the bumpers to these triggers.
##   SUPERSESSION (c): the triggers STOP being inert
##   under rail/strip focus - the shipped scope note here
##   read "with the rail or a strip slot focused the
##   press is inert", and that is gone (the NC value
##   "bartriginert" restores it). NOTHING in the bar zone
##   moves the wall on a trigger press either: the rail
##   hop lands on a stop (it never presses it) and the
##   strip hop lands on a slot, both with the drum
##   standing byte-identical.
## - TOURNAMENT VIEW (the decision, unchanged): the
##   block's card columns are few (the crew fixture's
##   cards stand in three columns; Chris's live set in
##   two), so three library anchors would degenerate
##   there. The triggers map to the BLOCK'S OWN anchors
##   instead - first / middle / last of the card columns
##   actually standing (two columns: left/right only; one
##   column: no anchors to cycle, the press is spent).
##   Same cycle, same wrap, same band rule, over the
##   block's own geometry - never a fall-through to the
##   library's shelf columns, which do not exist in this
##   view. The grammar reconciles as: anchors = the
##   focused block's own columns.
func _trigger_anchor(step: int) -> void:
	if _launching_game_id != "" or _placard_up or _decl_up or _setup_panel_up or _submit_panel_up or _mode != "wall":
		return
	if _focused == null:
		return
	# The bar countries spend their triggers at home
	# (GRADFIX14 supersession (c)): the rail hops its own
	# anchors, the strip hops its own pickable anchors,
	# and neither moves the wall. The NC restores the
	# shipped inertness under bar focus.
	if _is_rail_quad(_focused):
		if debug_gf14_nc != "bartriginert":
			_rail_anchor_step(step)
		return
	if _is_strip_quad(_focused):
		if debug_gf14_nc != "bartriginert":
			_strip_anchor_step(step)
		return
	var pidx: int = _panels.find(_focused)
	if pidx < 0:
		return ## no country owns this focus (a detail/placard quad): inert
	var anchors: Array[int] = _wall_anchor_columns()
	if anchors.size() < 2:
		return ## a single standing column has nowhere to cycle to
	var coord: Vector2i = _grid_coord(pidx)
	var target_col: int = -1
	if step > 0:
		for a: int in anchors:
			if a > coord.x:
				target_col = a
				break
		if target_col < 0:
			target_col = anchors[0] ## wrap: right end -> left end
	else:
		for i: int in range(anchors.size() - 1, -1, -1):
			if anchors[i] < coord.x:
				target_col = anchors[i]
				break
		if target_col < 0:
			target_col = anchors[anchors.size() - 1] ## wrap: left end -> right end
	var best: int = -1
	var best_d: int = 999999
	for i: int in range(_panels.size()):
		var c2: Vector2i = _grid_coord(i)
		if c2.x != target_col:
			continue
		var d: int = absi(c2.y - coord.y)
		if d < best_d:
			best_d = d
			best = i
	if best < 0 or best == pidx:
		return
	_set_centre(best)
	_set_focused(_panels[best])
	_persist_view()


func _open_detail(game: GameEntry) -> void:
	_mode = "detail"
	_selected_game_id = game.game_id
	_store.touch_recent(game.game_id)
	_persist_view()
	for q: ClickableQuad in _panels:
		q.pick_enabled = false
	for q: ClickableQuad in _panel_launches:
		if q != null:
			q.pick_enabled = false
	for q: ClickableQuad in _panel_back_launches:
		if q != null:
			q.pick_enabled = false
	for k: Variant in _rail_quads.keys():
		_rail_quads[k].pick_enabled = false
	for skey: Variant in _strip_quads.keys():
		var sq: ClickableQuad = _strip_quads[skey] as ClickableQuad
		if sq != null:
			sq.pick_enabled = false
	_detail.set_scoremark(_pinemhi_mark(game))
	_detail.show_game(game)
	_set_focused(null)
	_refresh_focusables()


## Detail Play forwards into the same launch path as the card's
## Launch button (default build, or the armed play-once build).
func _on_detail_play(game: GameEntry, build: TableBuild) -> void:
	# FIX157: the launch's seat is the seat of the panel that
	# opened this detail (recorded at the open, _detail_seat) -
	# the detail itself stands on no panel, so without this the
	# origin record could not name the launching row.
	_launch_seat = _detail_seat
	_selected_game_id = game.game_id
	_persist_view()
	launch_requested.emit(game, build)


# ------------------------------------------------------- setup placard

## SETUP while XR is live (Main routes here): the desk itself is a
## 2D form in the root viewport and cannot reach the headset, so the
## room stays up and this placard stands in it - the explanation,
## plus the way back. While it stands, every other control in the
## room is inert: pick flags down (the snapshot restores them on
## the way out), focus confined to BACK, and _activate refuses
## everything else. A Launch fired blind behind a setup session
## would be a state bug waiting to happen.
func show_setup_placard(message: String = "") -> void:
	# FIX158: the desk opening supersedes a standing
	# declaration - cleared FIRST, while its pick snapshot
	# still restores the live states the placard's own
	# snapshot must record.
	clear_declaration()
	_placard_message = message
	if _placard == null:
		_build_placard()
	if not _placard_up:
		_pick_snapshot.clear()
		for q: ClickableQuad in _room_pickables():
			_pick_snapshot[q] = q.pick_enabled
		_placard_up = true
		add_child(_placard)
		ClickableQuad.face_point(_placard, EYE)
		_inert_room_quads()
	_refresh_focusables()
	_set_focused(_placard_back)
	_placard_gen += 1
	_fill_placard_textures(_placard_gen, message)


## The placard's BACK: tear it down, hand the room back, and tell
## Main to close the desk it opened alongside.
func hide_setup_placard() -> void:
	if not _placard_up:
		return
	clear_setup_placard()
	setup_placard_dismissed.emit()


## Silent teardown for Main's own routes (Enter the Room on the
## desk, a fresh room entry): no signal - Main is already driving,
## and entering the room must never find a stale placard standing.
func clear_setup_placard() -> void:
	if not _placard_up:
		return
	_placard_up = false
	_placard_gen += 1
	if _placard != null:
		# Freed, not parked: an out-of-tree holder kept alive
		# orphans its meshes/materials/textures, and the renderer
		# teardown choked on them at exit (exported-build crash,
		# placard round). The detail view frees its quads the
		# same way; a rebuild on the next show costs nothing.
		if _placard.get_parent() != null:
			remove_child(_placard)
		_placard.queue_free()
		_placard = null
		_placard_face = null
		_placard_back = null
	_restore_room_pick_states()
	_set_focused(null)
	_refresh_focusables()


func is_setup_placard_up() -> bool:
	return _placard_up


func setup_placard_back_quad() -> ClickableQuad:
	return _placard_back


func setup_placard_message() -> String:
	return _placard_message


func _build_placard() -> void:
	_placard = Node3D.new()
	_placard.name = "SetupPlacard"
	_placard.position = Vector3(0.0, 1.32, -1.72)
	var placeholder: Texture2D = TextureFactory.make_solid(Color(0.07, 0.07, 0.11))
	_placard_face = ClickableQuad.new()
	_placard_face.setup("placard_face", "", placeholder, Vector2(1.3, 0.64))
	_placard_face.position = Vector3(0.0, 0.17, 0.0)
	_placard_face.pick_enabled = false
	_placard.add_child(_placard_face)
	_placard_back = ClickableQuad.new()
	_placard_back.setup("placard_back", "", placeholder, Vector2(0.44, 0.15))
	_placard_back.position = Vector3(0.0, -0.30, 0.0)
	_placard.add_child(_placard_back)
	# No face_point here: the holder is oriented in
	# show_setup_placard, once it is inside the tree (look_at on
	# an out-of-tree node just errors and does nothing).


func _fill_placard_textures(gen: int, message: String) -> void:
	var tex: Texture2D = await _factory.render_texture(RoomSpecs.placard_spec(message), Vector2i(1024, 504))
	if gen != _placard_gen or not _placard_up or _placard_face == null:
		return
	_placard_face.set_texture(tex)
	var btex: Texture2D = await _factory.render_texture(RoomSpecs.button_spec("BACK", true), Vector2i(512, 164))
	if gen != _placard_gen or not _placard_up or _placard_back == null:
		return
	_placard_back.set_texture(btex)


## --------------------------------------------------- declaration (FIX158)

## Detect and Declare: Main raises this panel at room entry
## when the desktop preliminaries are incomplete (the read is
## PvldsConfig.declaration_missing; Main calls only when its
## required set is non-empty). The words are Chris's approved
## copy, composed by RoomSpecs.declaration_spec - the panel
## names each missing item and where it lives, in the room,
## instead of letting an unconfigured state present as
## normal. Presentation is the placard's family: while it
## stands the room behind it is inert (the shared pick
## snapshot), focus is confined to BACK, and BACK - by pad,
## B, D-pad Right, or pointer - dismisses it and hands the
## room back. It informs; it does not jail the entry: the
## room stands around it, and Main re-raises it at most once
## per entry while the preliminaries stay incomplete.
func show_declaration(decl: Dictionary) -> void:
	clear_setup_placard()
	_decl_set = decl
	if _decl == null:
		_build_declaration()
	if not _decl_up:
		_pick_snapshot.clear()
		for q: ClickableQuad in _room_pickables():
			_pick_snapshot[q] = q.pick_enabled
		_decl_up = true
		add_child(_decl)
		ClickableQuad.face_point(_decl, EYE)
		_inert_room_quads()
	_refresh_focusables()
	_set_focused(_decl_back)
	_decl_gen += 1
	_fill_declaration_textures(_decl_gen)


## The declaration's BACK: tear it down and hand the room
## back. No signal - no desk stands alongside it for Main to
## close (the placard's dismissal carries one; this does not).
func hide_declaration() -> void:
	if not _decl_up:
		return
	clear_declaration()


## Silent teardown for Main's own routes (a fresh room entry,
## the desk opening over it): the entry re-judges the
## preliminaries itself, so no stale declaration may stand.
func clear_declaration() -> void:
	if not _decl_up:
		return
	_decl_up = false
	_decl_gen += 1
	if _decl != null:
		# Freed, not parked - the placard's law (an out-of-tree
		# holder orphans its render resources).
		if _decl.get_parent() != null:
			remove_child(_decl)
		_decl.queue_free()
		_decl = null
		_decl_face = null
		_decl_back = null
	_restore_room_pick_states()
	_set_focused(null)
	_refresh_focusables()


func is_declaration_up() -> bool:
	return _decl_up


func declaration_set() -> Dictionary:
	return _decl_set


func declaration_back_quad() -> ClickableQuad:
	return _decl_back


func _build_declaration() -> void:
	_decl = Node3D.new()
	_decl.name = "DeclarationPanel"
	_decl.position = Vector3(0.0, 1.30, -1.72)
	var placeholder: Texture2D = TextureFactory.make_solid(Color(0.07, 0.07, 0.11))
	_decl_face = ClickableQuad.new()
	_decl_face.setup("decl_face", "", placeholder, Vector2(1.36, 1.04))
	_decl_face.position = Vector3(0.0, 0.10, 0.0)
	_decl_face.pick_enabled = false
	_decl.add_child(_decl_face)
	_decl_back = ClickableQuad.new()
	_decl_back.setup("decl_back", "", placeholder, Vector2(0.44, 0.15))
	_decl_back.position = Vector3(0.0, -0.52, 0.0)
	_decl.add_child(_decl_back)
	# No face_point here: the holder is oriented in
	# show_declaration, once it is inside the tree (the
	# placard's note, word for word).


func _fill_declaration_textures(gen: int) -> void:
	var tex: Texture2D = await _factory.render_texture(RoomSpecs.declaration_spec(_decl_set), Vector2i(1152, 880))
	if gen != _decl_gen or not _decl_up or _decl_face == null:
		return
	_decl_face.set_texture(tex)
	var btex: Texture2D = await _factory.render_texture(RoomSpecs.button_spec("BACK", true), Vector2i(512, 164))
	if gen != _decl_gen or not _decl_up or _decl_back == null:
		return
	_decl_back.set_texture(btex)


## Every quad the placard stands in front of, in one list: the
## pick-state snapshot and the inert sweep share it.
func _room_pickables() -> Array[ClickableQuad]:
	var out: Array[ClickableQuad] = []
	out.append_array(_panels)
	for lq3: ClickableQuad in _panel_launches:
		if lq3 != null:
			out.append(lq3)
	for k: Variant in _rail_quads.keys():
		var rq: ClickableQuad = _rail_quads[k] as ClickableQuad
		if rq != null:
			out.append(rq)
	for skey: Variant in _strip_quads.keys():
		var sq: ClickableQuad = _strip_quads[skey] as ClickableQuad
		if sq != null:
			out.append(sq)
	if _detail != null:
		out.append_array(_detail.get_clickables())
	for blq: ClickableQuad in _panel_back_launches:
		if blq != null:
			out.append(blq)
	return out


func _inert_room_quads() -> void:
	for q: ClickableQuad in _room_pickables():
		q.pick_enabled = false


func _restore_room_pick_states() -> void:
	var handled: Array[ClickableQuad] = []
	for key: Variant in _pick_snapshot.keys():
		if not is_instance_valid(key):
			continue
		var q: ClickableQuad = key as ClickableQuad
		if q == null:
			continue
		q.pick_enabled = bool(_pick_snapshot[key])
		handled.append(q)
	_pick_snapshot.clear()
	# Quads born while the placard stood (a wall rebuild on the
	# launch-failure path) hold no snapshot entry; they take the
	# state the room's current mode would have built them with.
	var launching: bool = _launching_game_id != ""
	for q: ClickableQuad in _panels:
		if not handled.has(q):
			q.pick_enabled = not launching
	for q: ClickableQuad in _panel_launches:
		if q != null and not handled.has(q):
			q.pick_enabled = not launching
	for k: Variant in _rail_quads.keys():
		var rq: ClickableQuad = _rail_quads[k] as ClickableQuad
		if rq != null and not handled.has(rq):
			if launching:
				rq.pick_enabled = false ## the load wait is deaf: no rail quad picks, EXIT/SETUP included
			elif str(k) == "wovp_refresh":
				rq.pick_enabled = _refresh_pickable() ## GRADFIX16 item 1: a REFRESH born behind the placard takes the standing view's state, not the blanket rail reset
			else:
				rq.pick_enabled = str(k) != "page_label"
	# The strip's slots take the state the room's current view
	# would have built them with: pickable exactly when their
	# letter has games in the filter's set (greyed is not a
	# stop), and never during the load wait.
	if not _strip_quads.is_empty():
		var strip_presence: Dictionary = LetterIndex.presence_over(_collect_filtered()) if _scanner != null else {}
		for skey: Variant in _strip_quads.keys():
			var sq: ClickableQuad = _strip_quads[skey] as ClickableQuad
			if sq != null and not handled.has(sq):
				sq.pick_enabled = not launching and sq.visible and strip_presence.has(str(skey))


# ------------------------------------------------------- setup panel

## SETUP while XR is live (the rail routes here): the desk
## pass cannot reach the headset, and the old answer - a
## placard sending the player to the desktop - broke the
## room's standing law (the view may bend, it may not break;
## Chris's ruling, 2026-10-24). The operations live in the
## room now, on one panel in the placard's presentation
## family, front and center at reading distance:
##   SCAN LIBRARY - Main's scan, the desk's own machinery
##     (setup_panel_scan_requested), with its progress on the
##     message line and its landing refreshing the wall
##     behind the panel;
##   the library's health in words on the face - tables
##     found, database matches, the missing-backglass count
##     (the list itself is regenerated by the scan as always;
##     the panel names where it lives and NEVER shell-opens
##     anything - no desktop trips from inside VR);
##   DOWNLOAD VPS DATABASE - the desk's download, shared
##     (VpsDownloader);
##   a message line carrying the last action's outcome in
##     plain words;
##   BACK - closes the panel, focus returns to the rail's
##     SETUP stop.
## Clean and CLEAR (Chris, 2026-10-25 - "make it look clean,
## and CLEAR. People are dumb... though by its nature, VPX
## people are not quite as dumb"): one action per row,
## generous spacing, every row saying what it does and
## showing its state, working faces while work runs - and
## the hobby's own words (VPS, backglass, .vpx) stay.
## Path editing and first-run configuration stay on the
## desktop desk - set-once typing that wants a keyboard -
## and the flat route to it is untouched.
##
## While the panel stands, the room behind it is inert,
## exactly as behind the placard: pick flags down (the
## snapshot restores them on the way out), focus confined
## to the panel's eight buttons, _activate refusing
## everything else, launching unreachable, and B / D-pad
## Right acting as BACK - the panel never exits the app.
func show_setup_panel() -> void:
	if _setup_panel == null:
		_build_setup_panel()
	if not _setup_panel_up:
		_pick_snapshot.clear()
		for q: ClickableQuad in _room_pickables():
			_pick_snapshot[q] = q.pick_enabled
		_setup_panel_up = true
		add_child(_setup_panel)
		ClickableQuad.face_point(_setup_panel, EYE)
		_inert_room_quads()
	_refresh_focusables()
	_setup_last_side = 0 ## FIX164: the ladder's remembered side seeds LEFT at panel open (the entry seat is SCAN, the left column's head)
	_set_focused(_setup_panel_scan_btn)
	_request_setup_panel_render(true)


## The panel's BACK: tear it down, hand the room back, and
## land focus on the rail's SETUP stop - the stop that
## opened it (the rail-landing rule). The close contract
## (Chris, 2026-10-25): exiting setup ALWAYS lands on the
## Table Select wall - if a scan landed while the panel
## stood, clear_setup_panel has just rebuilt that wall once
## from the new scan; the player never returns to a leftover
## panel, marquee, or placard arrangement.
func hide_setup_panel() -> void:
	if not _setup_panel_up:
		return
	clear_setup_panel()
	_land_on_rail_stop("desk")


## Silent teardown for Main's own routes (a fresh room
## entry): no landing - Main is already driving, and
## entering the room must never find a stale panel standing.
func clear_setup_panel() -> void:
	if not _setup_panel_up:
		return
	_setup_panel_up = false
	_setup_panel_gen += 1
	if _setup_panel != null:
		# Freed, not parked - the placard's rule (see
		# clear_setup_placard): parked holders orphan their
		# meshes at renderer teardown.
		if _setup_panel.get_parent() != null:
			remove_child(_setup_panel)
		_setup_panel.queue_free()
		_setup_panel = null
		_setup_panel_face = null
		_setup_panel_scan_btn = null
		_setup_panel_dl_btn = null
		_setup_panel_wovp_paste_btn = null
		_setup_panel_wovp_test_btn = null
		_setup_panel_ipdb_btn = null
		_setup_panel_watcher_btn = null
		_setup_panel_arrows_btn = null
		_setup_panel_vrsticks_btn = null
		_setup_panel_hold_btn = null
		_setup_panel_back_btn = null
		_setup_btn_tex.clear()
		_setup_btn_home.clear()
	_restore_room_pick_states()
	_set_focused(null)
	_refresh_focusables()
	if _pending_library != null:
		# The deferred adoption lands exactly once, here, with
		# the panel already down: the wall the player returns
		# to is built from the scan that landed behind the
		# panel - never rebuilt piecemeal behind it while it
		# stood. hide_setup_panel lands the focus on the
		# rail's SETUP stop right after this.
		_adopt_pending_library()


## Panel queries (Main's feeds and the smokes read the panel
## the way the other smokes read their subjects).
func is_setup_panel_up() -> bool:
	return _setup_panel_up


func setup_panel_holder() -> Node3D:
	return _setup_panel


func setup_panel_face_quad() -> ClickableQuad:
	return _setup_panel_face


func setup_panel_scan_quad() -> ClickableQuad:
	return _setup_panel_scan_btn


func setup_panel_download_quad() -> ClickableQuad:
	return _setup_panel_dl_btn


func setup_panel_back_quad() -> ClickableQuad:
	return _setup_panel_back_btn


func setup_panel_wovp_paste_quad() -> ClickableQuad:
	return _setup_panel_wovp_paste_btn


func setup_panel_wovp_test_quad() -> ClickableQuad:
	return _setup_panel_wovp_test_btn


func setup_panel_stars_quad() -> ClickableQuad:
	return _setup_panel_stars_btn


func setup_panel_motion_quad() -> ClickableQuad:
	return _setup_panel_motion_btn


func setup_panel_ipdb_quad() -> ClickableQuad:
	return _setup_panel_ipdb_btn


func setup_panel_watcher_quad() -> ClickableQuad:
	return _setup_panel_watcher_btn


func setup_panel_arrows_quad() -> ClickableQuad:
	return _setup_panel_arrows_btn


func setup_panel_vrsticks_quad() -> ClickableQuad:
	return _setup_panel_vrsticks_btn


func setup_panel_hold_quad() -> ClickableQuad:
	return _setup_panel_hold_btn



## PINEMHI2 (Part B): the watcher dial's standing value -
## Main pushes the config's toggle in at room entry (the
## room never holds config), a press on the dial flips the
## local value and reports it (pinemhi_watcher_toggled),
## and Main calls back here if its save failed, so the
## dial never shows a state the config does not hold.
func set_pinemhi_manage_watcher(on: bool) -> void:
	_pinemhi_manage_watcher = on
	if _setup_panel_up:
		_request_setup_panel_render(true)


func pinemhi_manage_watcher() -> bool:
	return _pinemhi_manage_watcher


## FIX122: the edge-arrows dial's standing value - Main pushes
## the config's toggle in at room entry (the room never holds
## config), a press on the dial flips the local value and
## reports it (edge_arrows_toggled), and Main calls back here
## if its save failed, so the dial never shows a state the
## config does not hold. Flipping applies at once: the
## chevrons vanish (or return) without leaving the panel.
func set_edge_arrows(on: bool) -> void:
	_edge_arrows = on
	_update_scroll_arrows()
	if _setup_panel_up:
		_request_setup_panel_render(true)


func edge_arrows() -> bool:
	return _edge_arrows


## FIX160: the VR-stick scroll dial's standing value - Main
## pushes the config's toggle in at room entry (the room
## never holds config), a press on the dial flips the local
## value and reports it (vr_stick_scroll_toggled), and Main
## calls back here if its save failed, so the dial never
## shows a state the config does not hold. The value is
## pushed into the pointer rig at once: the rig's sample
## gate is where the switch acts, so flipping applies
## without leaving the panel.
func set_vr_stick_scroll(on: bool) -> void:
	_vr_stick_scroll = on
	if _rig != null:
		_rig.vr_scroll_enabled = on
	if _setup_panel_up:
		_request_setup_panel_render(true)


func vr_stick_scroll() -> bool:
	return _vr_stick_scroll


## FIX166: the STAY IN VR dial's standing value - Main
## pushes the config's toggle in at room entry (the room
## never holds config), a press on the dial flips the local
## value and reports it (hold_resident_toggled), and Main
## calls back here if its save failed, so the dial never
## shows a state the config does not hold. Unlike the VR
## sticks dial there is nothing in the room to apply: the
## behaviour lives in Main's hand-off and the watchdog's
## return signal, both fed from the config's one key.
func set_hold_resident(on: bool) -> void:
	_hold_resident = on
	if _setup_panel_up:
		_request_setup_panel_render(true)


func hold_resident() -> bool:
	return _hold_resident


## PASTE KEY: the room's paste field. VR has no keyboard,
## so the field is the clipboard itself - the player copies
## the key on the PC (it is one line in his WoVP profile),
## and this button takes it from there and hands it to Main
## to save. An empty clipboard is a stated outcome, never a
## silent no-op; the key itself is never written anywhere
## here - it passes through this one signal to Main's
## config save.
func _paste_wovp_key() -> void:
	var text: String = DisplayServer.clipboard_get().strip_edges()
	if text == "":
		set_setup_panel_message("The clipboard was empty - copy your WoVP key first, then press PASTE KEY.")
		return
	set_setup_panel_message("WoVP key pasted - saving it...")
	wovp_key_pasted.emit(text)


func setup_panel_message() -> String:
	return _setup_message


func setup_panel_health() -> Dictionary:
	return _setup_health


## PANEL112: the adopted face render's section layout
## record (headers, band rects, wrapped vs logical lines).
func setup_panel_face_metrics() -> Dictionary:
	return _setup_face_metrics


## The last completed scan's numbers (Main feeds these on
## every scan landing, panel or not): the face renders its
## health rows from them, so a panel opened later already
## knows the library's state.
func set_setup_health(health: Dictionary) -> void:
	_setup_health = health
	if _setup_panel_up:
		_request_setup_panel_render(true)


## The message line. Scan progress ticks arrive once per
## frame from Main's poll - the change guard plus the render
## throttle keep the line fresh without flooding the shared
## factory.
func set_setup_panel_message(text: String) -> void:
	if text == _setup_message:
		return
	_setup_message = text
	if _setup_panel_up:
		_request_setup_panel_render(false)


## Main started the panel's scan (or could not - the caller
## says why on the message line instead).
func set_setup_panel_scanning(on: bool) -> void:
	_setup_scanning = on
	if _setup_panel_up:
		_request_setup_panel_render(true)


## A scan has landed: the health numbers and the outcome
## line land together, and the working state clears. Called
## on every scan landing (the desk's Save & Scan included) -
## the message is simply the last thing that happened.
func apply_setup_panel_scan(health: Dictionary, message: String) -> void:
	_setup_scanning = false
	_setup_health = health
	_setup_message = message
	if _setup_panel_up:
		_request_setup_panel_render(true)


func _start_setup_panel_download() -> void:
	if _setup_downloader == null:
		return
	if _setup_downloader.start_download():
		set_setup_panel_message("Downloading VPS database...")
		_request_setup_panel_render(true)


func _on_setup_panel_download_finished(ok: bool, message: String, _downloaded_path: String) -> void:
	if ok:
		# The bare fact plus this surface's tail - the cache
		# the download stored is the database the next scan
		# resolves to (VpsDatabase.resolve_path).
		set_setup_panel_message(message + " It will be used by the next scan.")
	else:
		set_setup_panel_message(message)
	_request_setup_panel_render(true)


func _build_setup_panel() -> void:
	_setup_panel = Node3D.new()
	_setup_panel.name = "SetupPanel"
	# PANELFIT (item 1): the seat takes the SUBMITDIST
	# family's distance (-1.72 -> -2.35) and the whole stack
	# is re-proportioned at the standing texture density
	# (~681 px/m, so the spec's text sizes keep their
	# physical size): the face grows to hold the worst-case
	# health census with margin, the buttons widen until no
	# label wraps, and the stack's bottom clears the numbers
	# line and the strip below it. Stack: face +0.14..+1.645.
	# FIX122: the EDGE ARROWS dial added a sixth row, so the
	# pitch compresses 0.245 -> 0.21 (rows at 0.0 / -0.21 /
	# -0.42 / -0.63 / -0.84 / -1.05) and the bottom stands at
	# local -1.135, world y 0.185 - still 5.4 degrees above
	# the numbers line, inside PANELFIT's 3-degree law. A
	# sixth row at the old pitch would have landed at 1.9
	# degrees and failed the clearance leg.
	# FIX160: the VR STICKS dial adds a seventh row, so the
	# pitch compresses again, 0.21 -> 0.185 (rows at 0.0 /
	# -0.185 / -0.37 / -0.555 / -0.74 / -0.925 / -1.11) and
	# the bottom stands at local -1.195, world y 0.125 -
	# about 4.2 degrees above the numbers line by the same
	# arithmetic, still inside the 3-degree law (the
	# PANELFIT leg reads the new lowest quad and judges).
	# PANEL112 (item 2): the face grows UP to hold the
	# sectioned body at the standing body size - the fit
	# law's own term. The bottom stays at local +0.14 (the
	# stack below it, seat included, does not move an inch);
	# the top rises to +2.021 and the canvas to
	# RoomSpecs.SETUP_PANEL_FACE_PX at the same density.
	_setup_panel.position = Vector3(0.0, 1.32, -2.35)
	var placeholder: Texture2D = TextureFactory.make_solid(Color(0.07, 0.07, 0.11))
	_setup_panel_face = ClickableQuad.new()
	_setup_panel_face.setup("setup_panel_face", "", placeholder, Vector2(2.16, 1.88125))
	_setup_panel_face.position = Vector3(0.0, 1.0806, 0.0)
	_setup_panel_face.pick_enabled = false
	_setup_panel.add_child(_setup_panel_face)
	_setup_panel_scan_btn = ClickableQuad.new()
	_setup_panel_scan_btn.setup("setup_panel_scan", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_scan_btn.position = Vector3(-0.515, 0.0, 0.0)
	_setup_panel.add_child(_setup_panel_scan_btn)
	_setup_panel_dl_btn = ClickableQuad.new()
	_setup_panel_dl_btn.setup("setup_panel_download", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_dl_btn.position = Vector3(0.515, 0.0, 0.0)
	_setup_panel.add_child(_setup_panel_dl_btn)
	# The WoVP row (the Tournament Room round): the key's
	# two acts in the room. PASTE KEY is the paste field and
	# its Save in one button - it reads the key off the PC
	# clipboard and hands it to Main to save; TEST KEY asks
	# Main whose the saved key is. The face's WoVP line says
	# the standing state in words.
	_setup_panel_wovp_paste_btn = ClickableQuad.new()
	_setup_panel_wovp_paste_btn.setup("setup_panel_wovp_paste", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_wovp_paste_btn.position = Vector3(-0.515, -0.185, 0.0)
	_setup_panel.add_child(_setup_panel_wovp_paste_btn)
	_setup_panel_wovp_test_btn = ClickableQuad.new()
	_setup_panel_wovp_test_btn.setup("setup_panel_wovp_test", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_wovp_test_btn.position = Vector3(0.515, -0.185, 0.0)
	_setup_panel.add_child(_setup_panel_wovp_test_btn)
	# The display dial row (the GRAD FIX round; the WING
	# dial retired with the wing itself in GRADFIX6 - the
	# flip has no off state to offer): STARS cycles the
	# starfield's layering. The button's label states the
	# standing value; a press turns the dial one step,
	# applies it in the room at once, and Main persists it
	# (display_settings_changed).
	# PANELFIT (item 3): the row is STARS' alone now, so it
	# takes the full width like the watcher row. The WALL
	# MOTION button that shared it (GRADFIX10) is gone:
	# since OPTIMIZE the gait is stepped, always - the
	# config coerces every value to it - so the button's
	# press only ever re-affirmed the one mode, a control
	# that could not change anything.
	# FIX163: the gait is real again, and WALL MOTION comes
	# home to this row (its GRADFIX10 seat): the panel's
	# stack has no eighth row - FIX160 left the lowest
	# button ~4.2 degrees above the numbers line against
	# the PANELFIT 3-degree clearance law, and an eighth
	# row at any non-overlapping pitch lands below it - so
	# STARS and WALL MOTION share the row again, two
	# half-width dials, the panel's own two-column grammar.
	_setup_panel_stars_btn = ClickableQuad.new()
	_setup_panel_stars_btn.setup("setup_setting_stars", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_stars_btn.position = Vector3(-0.515, -0.37, 0.0)
	_setup_panel.add_child(_setup_panel_stars_btn)
	_setup_panel_motion_btn = ClickableQuad.new()
	_setup_panel_motion_btn.setup("setup_setting_wall_motion", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_motion_btn.position = Vector3(0.515, -0.37, 0.0)
	_setup_panel.add_child(_setup_panel_motion_btn)
	# The last two-column row (CARDBACK/IPDBFIX): RE-APPLY
	# IPDB DATA shares it with BACK - the bundled snapshot's
	# apply is Main's (the signal route, like SCAN), the
	# panel only asks.
	_setup_panel_ipdb_btn = ClickableQuad.new()
	_setup_panel_ipdb_btn.setup("setup_panel_ipdb", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_ipdb_btn.position = Vector3(-0.515, -0.555, 0.0)
	_setup_panel.add_child(_setup_panel_ipdb_btn)
	_setup_panel_back_btn = ClickableQuad.new()
	_setup_panel_back_btn.setup("setup_panel_back", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_back_btn.position = Vector3(0.515, -0.555, 0.0)
	_setup_panel.add_child(_setup_panel_back_btn)
	# The watcher row (PINEMHI2 Part B): one full-width dial
	# under the BACK row - PINEMHI WATCHER: ON/OFF, the STARS
	# dial's terms (the label states the standing value; a
	# press flips it in the room at once and Main persists
	# it via pinemhi_watcher_toggled). The panel's PINemHi
	# presence above is the face's PINemHi line; this dial
	# is that line's one control, standing in the button
	# stack directly beneath it.
	_setup_panel_watcher_btn = ClickableQuad.new()
	_setup_panel_watcher_btn.setup("setup_setting_pinemhi_watcher", "", placeholder, Vector2(2.01, 0.17))
	_setup_panel_watcher_btn.position = Vector3(0.0, -0.74, 0.0)
	_setup_panel.add_child(_setup_panel_watcher_btn)
	# The arrows row (FIX122): one full-width dial under the
	# watcher row - EDGE ARROWS: ON/OFF, the STARS dial's
	# terms (the label states the standing value; a press
	# flips it in the room at once and Main persists it via
	# edge_arrows_toggled). OFF by default: the chevrons
	# stay hidden until the player asks for them.
	_setup_panel_arrows_btn = ClickableQuad.new()
	_setup_panel_arrows_btn.setup("setup_setting_edge_arrows", "", placeholder, Vector2(2.01, 0.17))
	_setup_panel_arrows_btn.position = Vector3(0.0, -0.925, 0.0)
	_setup_panel.add_child(_setup_panel_arrows_btn)
	# The VR sticks row (FIX160): one full-width dial under
	# the arrows row - VR STICKS SCROLL WALL: ON/OFF, the
	# STARS dial's terms (the label states the standing
	# value; a press flips it in the room at once and Main
	# persists it via vr_stick_scroll_toggled). ON by
	# default (Chris's ruling): the deliberate-input guard
	# carries the bump fix for everyone; this dial is the
	# player's own off for the VR controllers' wall scroll.
	# FIX166: the row pairs now - STAY IN VR takes its right
	# half (the FIX163 seat law: the panel's stack has no
	# eighth row under the PANELFIT clearance law, so a new
	# dial pairs with an existing full-width row, as WALL
	# MOTION paired with STARS). Both dials take the pair
	# width and the pair label budget (~21 characters at the
	# standing title size - the machined_button title has no
	# never-clip fit), so the standing label shortens by one
	# word: VR STICKS SCROLL: ON/OFF. The full names stand on
	# the desk switch, in the manual, and in each dial's
	# press message.
	_setup_panel_vrsticks_btn = ClickableQuad.new()
	_setup_panel_vrsticks_btn.setup("setup_setting_vr_stick_scroll", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_vrsticks_btn.position = Vector3(-0.515, -1.11, 0.0)
	_setup_panel.add_child(_setup_panel_vrsticks_btn)
	# The stay-in-VR dial (FIX166): STAY IN VR: ON/OFF, the
	# STARS dial's terms (the label states the standing
	# value; a press flips it in the room at once and Main
	# persists it via hold_resident_toggled). ON by default:
	# at the hand-off the launcher stays resident in the
	# room, and the room itself returns when the table
	# exits - no desktop, no fresh boot. OFF is the
	# pre-FIX166 behaviour. Main owns the behaviour; the
	# room holds only the dial's face.
	_setup_panel_hold_btn = ClickableQuad.new()
	_setup_panel_hold_btn.setup("setup_setting_hold_resident", "", placeholder, Vector2(0.98, 0.17))
	_setup_panel_hold_btn.position = Vector3(0.515, -1.11, 0.0)
	_setup_panel.add_child(_setup_panel_hold_btn)
	# ENDGAME (Part B): the panel's buttons wear the machined
	# dress - their focus read is the bevel-lift (lifted
	# gradient + a step toward the eye), not the frame, so
	# the frame is suppressed on every button (the strip's
	# law: the lift IS the highlight). Homes are recorded
	# here, at build, for the lift to rise off.
	for bq: ClickableQuad in [_setup_panel_scan_btn, _setup_panel_dl_btn,
			_setup_panel_wovp_paste_btn, _setup_panel_wovp_test_btn,
			_setup_panel_stars_btn, _setup_panel_motion_btn,
			_setup_panel_ipdb_btn, _setup_panel_back_btn, _setup_panel_watcher_btn,
			_setup_panel_arrows_btn, _setup_panel_vrsticks_btn, _setup_panel_hold_btn]:
		bq.suppress_frame = true
		_setup_btn_home[bq] = bq.position
	if _setup_downloader == null:
		_setup_downloader = VpsDownloader.new()
		add_child(_setup_downloader)
		_setup_downloader.progress.connect(func(text: String) -> void: set_setup_panel_message(text))
		_setup_downloader.finished.connect(_on_setup_panel_download_finished)
	# No face_point here: the holder is oriented in
	# show_setup_panel, once it is inside the tree (the
	# placard's lesson).


## Panel textures - face plus the eight buttons - render
## from current state, generation-guarded like the
## placard's. Renders serialize (the shared factory takes
## one at a time): a state change during a render, or
## inside the 250ms progress throttle, marks pending and
## the follow-up render runs when the live one lands.
func _request_setup_panel_render(immediate: bool) -> void:
	if not _setup_panel_up:
		return
	if _setup_render_in_flight or (not immediate and Time.get_ticks_msec() - _setup_render_msec < 250):
		_setup_render_pending = true
		return
	_setup_render_pending = false
	_setup_render_in_flight = true
	_setup_render_msec = Time.get_ticks_msec()
	_setup_panel_gen += 1
	_fill_setup_panel_textures(_setup_panel_gen)


func _after_setup_render() -> void:
	_setup_render_in_flight = false
	if _setup_render_pending and _setup_panel_up:
		_setup_render_pending = false
		_setup_render_in_flight = true
		_setup_render_msec = Time.get_ticks_msec()
		_setup_panel_gen += 1
		_fill_setup_panel_textures(_setup_panel_gen)


func _fill_setup_panel_textures(gen: int) -> void:
	var face_tex: Texture2D = await _factory.render_texture(
		RoomSpecs.setup_panel_spec(_setup_health, _setup_message), RoomSpecs.SETUP_PANEL_FACE_PX)
	if gen != _setup_panel_gen or not _setup_panel_up or _setup_panel_face == null:
		_after_setup_render()
		return
	# PANEL112: this render's section layout record, read
	# before the button fills below overwrite the factory's
	# face - it pairs with the texture just adopted.
	_setup_face_metrics = _factory.last_section_metrics
	_setup_panel_face.set_texture(face_tex)
	# ENDGAME (Part B): the buttons fill through
	# _fill_setup_button in TWO passes - every button's
	# RESTING dress first (the panel is fully dressed at
	# the fill's standing pace), then every button's
	# LIFTED dress (filed for the focus swaps).
	var dl_busy: bool = _setup_downloader != null and _setup_downloader.is_downloading()
	var btns: Array = [
		[_setup_panel_scan_btn, "SCANNING..." if _setup_scanning else "SCAN LIBRARY", _setup_scanning, Vector2i(672, 116)],
		[_setup_panel_dl_btn, "DOWNLOADING..." if dl_busy else "DOWNLOAD VPS DATABASE", dl_busy, Vector2i(672, 116)],
		[_setup_panel_wovp_paste_btn, "PASTE KEY", false, Vector2i(672, 116)],
		[_setup_panel_wovp_test_btn, "TEST KEY", false, Vector2i(672, 116)],
		[_setup_panel_stars_btn, "STARS: " + _starfield_mode.to_upper(), false, Vector2i(672, 116)],
		[_setup_panel_motion_btn, "WALL MOTION: " + _wall_motion_mode.to_upper(), false, Vector2i(672, 116)],
		[_setup_panel_ipdb_btn, "RE-APPLY IPDB DATA", false, Vector2i(672, 116)],
		[_setup_panel_back_btn, "BACK", true, Vector2i(672, 116)],
		[_setup_panel_watcher_btn, "PINEMHI WATCHER: " + ("ON" if _pinemhi_manage_watcher else "OFF"), false, Vector2i(1372, 116)],
		[_setup_panel_arrows_btn, "EDGE ARROWS: " + ("ON" if _edge_arrows else "OFF"), false, Vector2i(1372, 116)],
		[_setup_panel_vrsticks_btn, "VR STICKS SCROLL: " + ("ON" if _vr_stick_scroll else "OFF"), false, Vector2i(672, 116)],
		[_setup_panel_hold_btn, "STAY IN VR: " + ("ON" if _hold_resident else "OFF"), false, Vector2i(672, 116)],
	]
	for lifted_pass: bool in [false, true]:
		for b: Array in btns:
			if not await _fill_setup_button(gen, b[0], b[1], b[2], b[3], lifted_pass):
				_after_setup_render()
				return
	_after_setup_render()


## ENDGAME (Part B): one panel button's fill - renders
## ONE dress (rest or lifted) at the button's standing
## size, files it in the button's pair, and seats the
## focus-correct dress the pair can offer (see
## _apply_setup_panel_button_dress). Returns false when
## the fill went stale mid-render (generation moved,
## panel closed) - the caller stops, as the fill has.
func _fill_setup_button(gen: int, quad: ClickableQuad, text: String, accent: bool, px: Vector2i, lifted_variant: bool) -> bool:
	if quad == null:
		return true
	var tex: Texture2D = await _factory.render_texture(
		RoomSpecs.panel_button_spec(text, accent, lifted_variant), px)
	if gen != _setup_panel_gen or not _setup_panel_up:
		return false
	var pair: Array = (_setup_btn_tex.get(quad, [null, null]) as Array).duplicate()
	if pair.size() != 2:
		pair = [null, null]
	pair[1 if lifted_variant else 0] = tex
	_setup_btn_tex[quad] = pair
	if quad == _focused and pair[1] != null:
		quad.set_texture(pair[1])
	elif pair[0] != null:
		quad.set_texture(pair[0])
	return true


# ------------------------------------------------------- submit panel

## ROOMSUBMIT: submit a WoVP score without leaving the
## room. The player already submits today without removing
## his headset - double-tap to Virtual Desktop's desktop
## view, website form, double-tap back - and the desk flow
## broke that: it asked him to leave the Tournament Room,
## relaunch to the desk, and work a form there. This panel
## puts the send where he already stands: on the challenge
## whose board he is looking at. No desktop trips, no view
## breaks (the standing VR law), headset never comes off.
##
## The mount is the SETUP panel's: the room's proven
## operations-panel grammar. Same seat (front and centre
## at reading distance), same modal discipline - pick
## snapshot/inert/restore, focus confined to the panel's
## stops, generation-guarded factory renders, B / D-pad
## Right as BACK (never an exit), freed on close, never
## parked. The alternative - a panel riding the drum
## beside the focused board - fights the drum's panel
## pool, swing, pop and fill pipeline, and the verify step
## below needs a surface that stands STILL and BIG.
##
## The command is Y on a focused challenge card
## (_info_focused_card's tournament branch): Y is free in
## the Tournament Room (its flip is refused there -
## GRADFIX7: boards stand open, nothing needs turning) and
## its library meaning is "this card's other business",
## which is exactly what submitting is. The tournie
## plate's controls line names the command itself
## ("Y - SUBMIT A SCORE" - READOUT: the hint's one home;
## it used to ride every standing board).
##
## The panel, top to bottom: the case face (the challenge,
## its deadline, the library standing, the higher-score
## warning with his posted number named); ONE shot standing
## large; the newest screenshots from his screenshots
## folder as a thumb strip; SEND and BACK. FOCUS IS THE
## VERIFY STEP: the focused thumb's shot is the one
## standing large, big enough to read a score and reject a
## blank flicker frame (some tables' LEDs blink by design,
## and a burst of shots holds duds - the pick must be a
## check, not a guess). SEND posts the focused shot
## through Main to WovpClient - the desk's own two-step
## transaction, its refusals, its log (the room's entries
## carry no recorded score: the typed field stays
## desk-only) - and the verdict lands on the face's status
## line in the client's own words.
##
## Every state is honest in words on the face: no key
## saved, folder unset, folder missing, folder empty,
## sending, submitted, refused. No dead panels, no crashes.

func _open_submit_for_focused() -> void:
	if not _tournament or _mode != "wall" or _placard_up or _decl_up or _setup_panel_up or _submit_panel_up:
		return
	if _focused == null or _launching_game_id != "":
		return
	var idx: int = _panels.find(_focused)
	if idx < 0 or idx >= _tournament_rows.size():
		return
	var row: Dictionary = _tournament_rows[idx] as Dictionary
	if str(row.get("kind", "")) != "challenge":
		return
	var ch: WovpChallenge = row["challenge"] as WovpChallenge
	if ch == null:
		return
	show_submit_panel(ch, bool(row.get("owned", false)), bool(row.get("build_owned", false)))


## FIX187 (Part B): the board door - the pad's MENU/START
## button (keyboard: F) in the Tournament Room. One press
## cycles the focused challenge card: front -> full board
## (top 10 + his neighbourhood) -> front, through the
## standing flip machinery (FIX188: the condensed stop
## left the cycle - that board already stands beside the
## card; the threestop NC restores it as the first stop).
## The guards
## are _open_submit_for_focused's own (the wall stands, no
## panel up, a challenge row focused - state and PINemHi
## weekly rows carry no board and refuse). GRADFIX7's
## standing board beside the card is untouched, and the
## submit panel keeps its own input (Y) - this door is the
## ONLY caller _toggle_flip accepts in the Tournament
## Room. Under the noflip NC the door is inert: the
## pre-FIX187 room, where no tournament card ever turned.
func cycle_card_board() -> void:
	if debug_fix187_nc == "noflip":
		return
	if not _tournament or _mode != "wall" or _placard_up or _decl_up or _setup_panel_up or _submit_panel_up:
		return
	if _focused == null or _launching_game_id != "":
		return
	var idx: int = _panels.find(_focused)
	if idx < 0 or idx >= _tournament_rows.size():
		return
	var row: Dictionary = _tournament_rows[idx] as Dictionary
	if str(row.get("kind", "")) != "challenge":
		return
	if row["challenge"] as WovpChallenge == null:
		return
	_toggle_flip(idx, true)


func show_submit_panel(ch: WovpChallenge, owned: bool, build_owned: bool) -> void:
	_rb_stop() ## a fresh panel owes no old read-back
	_submit_challenge = ch
	_submit_challenge_id = ch.challenge_id
	_submit_owned = owned
	_submit_build_owned = build_owned
	_submit_sending = false
	_submit_status = ""
	if not _wovp_has_key:
		_submit_status = "No WoVP key saved - submissions use the same key as the boards. Add it in SETUP."
	# The folder read happens AT OPEN, every open: his
	# shots land minutes before he opens this panel, and a
	# list cached any earlier would lie about the shelf.
	_submit_shots = ShotsFolder.list_shots(_wovp_shots_folder, 6)
	_submit_shots_line = ShotsFolder.panel_line(_wovp_shots_folder)
	_submit_selected_path = ""
	if not _submit_shots.is_empty():
		_submit_selected_path = str((_submit_shots[0] as Dictionary).get("path", ""))
	if _submit_panel == null:
		_build_submit_panel()
	if not _submit_panel_up:
		_pick_snapshot.clear()
		for q: ClickableQuad in _room_pickables():
			_pick_snapshot[q] = q.pick_enabled
		_submit_panel_up = true
		add_child(_submit_panel)
		ClickableQuad.face_point(_submit_panel, EYE)
		_inert_room_quads()
	_refresh_focusables()
	if not _submit_thumb_quads.is_empty():
		_set_focused(_submit_thumb_quads[0]) ## the hook in _set_focused stands its shot large
	elif _submit_send_btn != null:
		_set_focused(_submit_send_btn)
	_request_submit_panel_render(true)


func _build_submit_panel() -> void:
	_submit_panel = Node3D.new()
	_submit_panel.name = "SubmitPanel"
	# SUBMITDIST: the seat is the submit panel's OWN, pushed
	# back from the SETUP family's -1.72 to -2.30 - at -1.72
	# the 1024x532 face plus the photo filled the view
	# ("its in your face", field 2026-11-06). Distance
	# is the only knob: the panel keeps its physical size,
	# and the SETUP panel keeps its own -1.72 seat.
	_submit_panel.position = Vector3(0.0, 1.32, -2.30)
	var placeholder: Texture2D = TextureFactory.make_solid(Color(0.07, 0.07, 0.11))
	# SUBMITPANEL (Part A): the layout inverts - the photo
	# takes the panel and the text drops to a slim strip at
	# the bottom. Chris's law: "Photos should be dominant,
	# that's its sole purpose." The face (1.5x0.78 at the
	# panel's head) shrinks to 1.66x0.40 seated LOW, under
	# the SEND/BACK row; the big view grows to 1.66x1.06
	# (1.118 -> 1.760 m2) and takes the panel's head and
	# middle. The footprint barely moves (top +0.96 /
	# bottom -1.06, was +0.97 / -1.135): the photo's growth
	# is paid for by the face, not by the panel's seat.
	_submit_panel_face = ClickableQuad.new()
	_submit_panel_face.setup("submit_panel_face", "", placeholder, Vector2(1.66, 0.40))
	_submit_panel_face.position = Vector3(0.0, -0.86, 0.0)
	_submit_panel_face.pick_enabled = false
	_submit_panel.add_child(_submit_panel_face)
	_submit_big_quad = ClickableQuad.new()
	# SUBMITNAV: the big view's texture is the native-
	# resolution decode (see _submit_show_shot);
	# SUBMITPANEL grows the surface itself (1.30x0.86 ->
	# 1.66x1.06): together they are the readability fix -
	# this surface's whole job is reading a score off the
	# shot, at a glance, without leaning in.
	_submit_big_quad.setup("submit_photo", "", placeholder, Vector2(1.66, 1.06))
	_submit_big_quad.position = Vector3(0.0, 0.43, 0.0)
	_submit_big_quad.pick_enabled = false
	_submit_panel.add_child(_submit_big_quad)
	_submit_thumb_quads.clear()
	# SUBMITNAV: the strip seats six and centres itself on
	# the panel; SUBMITPANEL seats it directly under the
	# big view at the big view's own pitch discipline (the
	# thumbs grow a touch, 0.22x0.17 -> 0.24x0.18, on the
	# wider panel) - the strip is for browsing; the big
	# view is for reading.
	var tx: float = -0.5 * float(_submit_shots.size() - 1) * 0.265
	for sv: Variant in _submit_shots:
		var shot: Dictionary = sv as Dictionary
		var tq: ClickableQuad = ClickableQuad.new()
		tq.setup("submit_shot", str(shot.get("path", "")), placeholder, Vector2(0.24, 0.18))
		tq.position = Vector3(tx, -0.27, 0.0)
		_submit_panel.add_child(tq)
		_submit_thumb_quads.append(tq)
		tx += 0.265
	_submit_send_btn = ClickableQuad.new()
	_submit_send_btn.setup("submit_send", "", placeholder, Vector2(0.56, 0.15))
	_submit_send_btn.position = Vector3(-0.30, -0.52, 0.0)
	_submit_panel.add_child(_submit_send_btn)
	_submit_back_btn = ClickableQuad.new()
	_submit_back_btn.setup("submit_back", "", placeholder, Vector2(0.56, 0.15))
	_submit_back_btn.position = Vector3(0.30, -0.52, 0.0)
	_submit_panel.add_child(_submit_back_btn)
	# The photos' textures: the thumbs ride the house
	# decode path (TextureFactory.load_art_texture -
	# shared cache, capped at 1024 wide); the big view
	# decodes separately at native resolution when its
	# shot is focused (see _submit_show_shot).
	for tq2: ClickableQuad in _submit_thumb_quads:
		var tex: Texture2D = TextureFactory.load_art_texture(tq2.payload)
		if tex != null:
			tq2.set_texture(tex)
			_fit_photo_quad(tq2, tex)
	# No face_point here: the holder is oriented in
	# show_submit_panel, once it is inside the tree (the
	# SETUP panel's lesson).


## Aspect-fit a photo quad inside its box: the quad is
## built at the box size and scaled down on the long axis,
## so a shot is never stretched - what he reads in the big
## view is the shot as the camera took it. (pulse() tweens
## scale from its standing value, so a press keeps the fit.)
func _fit_photo_quad(q: ClickableQuad, tex: Texture2D) -> void:
	if tex == null or tex.get_height() == 0:
		return
	var box: Vector2 = q.quad_size()
	if box.y == 0.0:
		return
	var aspect: float = float(tex.get_width()) / float(tex.get_height())
	var box_aspect: float = box.x / box.y
	if aspect > box_aspect:
		q.scale = Vector3(1.0, box_aspect / aspect, 1.0)
	else:
		q.scale = Vector3(aspect / box_aspect, 1.0, 1.0)


## The verify step's other half: stand a shot large. The
## one caller door is _set_focused (a thumb taking focus),
## plus the panel's open - so the big view can never
## disagree with the frame the player sees. SUBMITNAV:
## the decode is the photo loader (native resolution),
## not the shared art cache - the cache's 1024 px cap is
## right for card faces and wrong for the one surface
## whose whole job is reading a score off a photo.
func _submit_show_shot(path: String) -> void:
	_submit_selected_path = path
	if _submit_big_quad == null:
		return
	var tex: Texture2D = TextureFactory.load_photo_texture(path)
	if tex != null:
		_submit_big_quad.set_texture(tex)
		_fit_photo_quad(_submit_big_quad, tex)


## SEND: hand the focused shot to Main (the signal route,
## like the SETUP panel's SCAN). With no shot focused -
## folder unset, missing, or empty - the press is answered
## with the state's own words, never a mute panel and
## never a send.
func _submit_panel_send() -> void:
	if _submit_sending or _submit_challenge_id == "":
		return
	if _submit_selected_path == "":
		_submit_status = _submit_shots_line
		_request_submit_panel_render(true)
		return
	_submit_sending = true
	_submit_status = "Sending your photo to WoVP..."
	_request_submit_panel_render(true)
	wovp_submit_requested.emit(_submit_challenge_id, _submit_selected_path)


## Main's answer door for a room submission (the desk's
## verdicts land on the desk's status line; the room's land
## here): the words stand on the panel's status line
## verbatim - a success is the client's "Submitted -
## awaiting validation.", a refusal carries the server's
## own words inside the client's message (the HTTP400
## surfacing law). A verdict for a panel that has closed,
## or for another challenge, is not this panel's to show -
## the log and the desk still carry it.
func set_wovp_submit_result(_ok: bool, message: String, challenge_id: String) -> void:
	if not _submit_panel_up:
		return
	if challenge_id != "" and challenge_id != _submit_challenge_id:
		return
	_submit_sending = false
	_submit_status = message
	if _ok:
		# SUBMITPANEL (Part B): a successful submit arms the
		# read-back - the panel now goes and reads what WoVP
		# actually recorded (see _rb_evaluate). The submit's
		# own words are replaced by the checking line at
		# once: from here the panel's status is the
		# read-back's story, not the send's.
		_rb_start()
	_request_submit_panel_render(true)


## SUBMITPANEL (Part B): arm the read-back for the panel's
## challenge. The first re-read is Main's own post-submit
## fetch (its standing success path); the room only
## watches for it and asks for more if the verdict has
## not landed. Under the NC seam the read-back never arms.
## FIX120: arming snapshots his board state for the
## challenge from the boards as they stand right now.
## This runs inside set_wovp_submit_result, which Main
## calls BEFORE its post-submit re-fetch - the snapshot
## is genuinely the pre-verdict board.
func _rb_start() -> void:
	_rb_stop()
	if debug_submitpanel_nc == "nofetch":
		return
	if _submit_challenge_id == "":
		return
	_rb_active = true
	_rb_challenge_id = _submit_challenge_id
	_rb_start_seq = _wovp_fetch_seq
	_rb_last_seq = _wovp_fetch_seq
	var snap: WovpScoreRow = _rb_his_row()
	if snap != null:
		_rb_snap_has_row = true
		_rb_snap_score = snap.score
		_rb_snap_status = snap.approval_status
	_submit_status = "Checking what WoVP recorded..."


## His row on the read-back's challenge, in the boards as
## they currently stand in the room. Null when he has none
## (or the boards are not live / his id is unknown).
func _rb_his_row() -> WovpScoreRow:
	if not _wovp_live or _wovp_user_id == "" or _rb_challenge_id == "":
		return null
	for cv: Variant in _wovp_challenges:
		var ch: WovpChallenge = cv as WovpChallenge
		if ch != null and ch.challenge_id == _rb_challenge_id:
			return ch.his_row(_wovp_user_id)
	return null


## Stop the read-back (panel closing, a new panel opening,
## or its own verdict). Nothing is owed afterwards.
func _rb_stop() -> void:
	_rb_active = false
	_rb_challenge_id = ""
	_rb_tries = 0
	_rb_next_fetch_msec = 0
	_rb_snap_has_row = false
	_rb_snap_score = 0.0
	_rb_snap_status = -1


## Judge one boards push against the armed read-back.
## Only a push carrying a NEW fetch sequence counts as a
## try - a re-push of the same boards (Main pushes for
## many reasons) must not burn the bounded window. On a
## try: his row ends the read-back with the recorded line
## ONLY when it is the verdict on THIS submission - new
## information against the arm-time snapshot (FIX120):
## no row stood at arm and one stands now, or the row's
## score differs from the snapshot score. A row identical
## to the snapshot is his old standing row and is never
## announced. No qualifying change inside the window:
## the panel closes in honest words - the photo was
## sent; WoVP has not recorded a score for it yet.
## Under the NC seam PVLDS_SUBMITPANEL_NC=stale any row
## found is announced (the pre-fix behaviour), so the
## submitpanel smoke's stale-row leg fails by name.
func _rb_evaluate() -> void:
	if not _rb_active or not _submit_panel_up:
		return
	if _wovp_fetch_seq <= _rb_start_seq or _wovp_fetch_seq == _rb_last_seq:
		return
	_rb_last_seq = _wovp_fetch_seq
	_rb_tries += 1
	_rb_next_fetch_msec = 0
	var row: WovpScoreRow = _rb_his_row()
	var is_verdict: bool = row != null and (debug_submitpanel_nc == "stale" \
		or not _rb_snap_has_row or row.score != _rb_snap_score)
	if is_verdict:
		_submit_status = _rb_recorded_line(row)
		_rb_active = false
		_request_submit_panel_render(true)
		return
	if _rb_tries >= SUBMITPANEL_RB_MAX_TRIES:
		_submit_status = "Sent - WoVP scores the photo on their side; not recorded yet."
		_rb_active = false
		_request_submit_panel_render(true)
		return
	_rb_next_fetch_msec = Time.get_ticks_msec() + SUBMITPANEL_RB_POLL_GAP_MSEC


## The read-back's one line, in the boards' own words for
## the standing: what they recorded, and where it sits in
## WoVP's validation. The approvalStatus vocabulary is
## the site's own (the WOVP spike's FINDINGS): 0 NotSet,
## 1 Submitted, 2 Approved, 3 Pending, 4 Refused,
## 5 Cancelled.
func _rb_recorded_line(row: WovpScoreRow) -> String:
	var line: String = "They recorded: " + WovpChallenge.format_score(row.score)
	if row.approval_status == 2:
		return line + " - Approved."
	if row.approval_status == 4:
		return line + " - Refused."
	if row.approval_status == 5:
		return line + " - Cancelled."
	# isPending, or Submitted (1) / Pending (3) / NotSet
	# (0): the boards' own standing words for a score
	# still in validation.
	return line + " - awaiting validation."


## The read-back's clock: when the next fetch falls due,
## ask for it through the standing refresh door (the rail
## REFRESH's own signal - Main owns the fetch, its
## busy/validate discipline included). Runs every frame;
## costs nothing while unarmed or unscheduled.
func _rb_update() -> void:
	if not _rb_active or _rb_next_fetch_msec == 0:
		return
	if Time.get_ticks_msec() < _rb_next_fetch_msec:
		return
	_rb_next_fetch_msec = 0
	tournament_refresh_requested.emit()


## The panel's BACK: tear it down, hand the room back, and
## land focus on the challenge's card - re-resolved by id,
## because a boards refresh may have rebuilt the wall (and
## renumbered the rows) behind the panel. When the
## challenge no longer stands, the landing is the rail's
## TOURNAMENT stop.
func hide_submit_panel() -> void:
	if not _submit_panel_up:
		return
	var cid: String = _submit_challenge_id
	clear_submit_panel()
	for i: int in range(_tournament_rows.size()):
		var row: Dictionary = _tournament_rows[i] as Dictionary
		if str(row.get("kind", "")) == "challenge":
			var ch: WovpChallenge = row["challenge"] as WovpChallenge
			if ch != null and ch.challenge_id == cid and i < _panels.size():
				_set_focused(_panels[i])
				return
	_land_on_rail_stop("tournament")


## Silent teardown for Main's own routes (a fresh room
## entry): no landing - Main is already driving.
func clear_submit_panel() -> void:
	if not _submit_panel_up:
		return
	_rb_stop() ## SUBMITPANEL: closing the panel stops the read-back, at any moment
	_submit_panel_up = false
	_submit_panel_gen += 1
	_submit_sending = false
	_submit_challenge = null
	_submit_challenge_id = ""
	_submit_shots = []
	_submit_shots_line = ""
	_submit_selected_path = ""
	_submit_status = ""
	if _submit_panel != null:
		# Freed, not parked - the SETUP panel's rule:
		# parked holders orphan their meshes.
		if _submit_panel.get_parent() != null:
			remove_child(_submit_panel)
		_submit_panel.queue_free()
		_submit_panel = null
		_submit_panel_face = null
		_submit_big_quad = null
		_submit_thumb_quads.clear()
		_submit_send_btn = null
		_submit_back_btn = null
	_restore_room_pick_states()
	_set_focused(null)
	_refresh_focusables()


## Panel queries (Main's feeds and the smokes read the
## panel the way the other smokes read their subjects).
func is_submit_panel_up() -> bool:
	return _submit_panel_up


func submit_panel_holder() -> Node3D:
	return _submit_panel


func submit_panel_face_quad() -> ClickableQuad:
	return _submit_panel_face


func submit_big_quad() -> ClickableQuad:
	return _submit_big_quad


func submit_thumb_quads() -> Array:
	return _submit_thumb_quads.duplicate()


func submit_send_quad() -> ClickableQuad:
	return _submit_send_btn


func submit_back_quad() -> ClickableQuad:
	return _submit_back_btn


func submit_panel_message() -> String:
	return _submit_status


func submit_panel_challenge_id() -> String:
	return _submit_challenge_id


func submit_shots() -> Array:
	return _submit_shots.duplicate()


func submit_selected_path() -> String:
	return _submit_selected_path


## The spec the face renders from, standing state and all
## (the smoke's content read - the warning, the case lines,
## the shots line - without reaching into the panel).
func submit_face_spec() -> Dictionary:
	if _submit_challenge == null:
		return {}
	return RoomSpecs.submit_panel_spec(_submit_challenge, _submit_owned, _submit_build_owned,
		_wovp_user_id, int(Time.get_unix_time_from_system()), _submit_status, _submit_shots_line)


# ------------------------------------------------------- submissions panel

## CHECKLIST: the receipt book, reborn where it is used.
## The desk carried his recent submissions as a list
## under its submit form; the form is gone (nobody
## submits from the desk - the room's panel is the one
## submission surface) and the list moves here: a panel
## in the Tournament Room, raised by X - the pad's
## "this room's other business" key, free here exactly
## as Y was (favourites are a library act; X is inert in
## the Tournament Room today). Main composes the lines
## from the same local log the desk read; the records
## store does not move, and the panel writes nothing.
##
## The mount is the SETUP panel's, whole: its seat, its
## face measure, its modal discipline - pick
## snapshot/inert/restore, focus confined to the panel's
## stops (here: the one BACK button), generation-guarded
## factory renders, B / D-pad Right as BACK (never an
## exit), freed on close, never parked.

## Main's feed: the receipt lines, composed from the
## local log. Stored standing (a panel opened later is
## already fed); a panel standing now re-renders.
func set_submission_lines(lines: Array) -> void:
	_submission_lines = lines.duplicate()
	if _submissions_panel_up:
		_request_submissions_render(true)


func submission_lines() -> Array:
	return _submission_lines.duplicate()


## The spec the face renders from (the smoke's content
## read, like submit_face_spec).
func submissions_face_spec() -> Dictionary:
	return RoomSpecs.submissions_panel_spec(_submission_lines)


func show_submissions_panel() -> void:
	if _submissions_panel == null:
		_build_submissions_panel()
	if not _submissions_panel_up:
		_pick_snapshot.clear()
		for q: ClickableQuad in _room_pickables():
			_pick_snapshot[q] = q.pick_enabled
		_submissions_panel_up = true
		add_child(_submissions_panel)
		ClickableQuad.face_point(_submissions_panel, EYE)
		_inert_room_quads()
	_refresh_focusables()
	_set_focused(_submissions_back_btn)
	_request_submissions_render(true)


## The panel's BACK: tear it down, hand the room back,
## and land on the rail's TOURNAMENT stop - the room the
## panel serves (the SETUP panel's landing pattern: the
## stop that owns the surface).
func hide_submissions_panel() -> void:
	if not _submissions_panel_up:
		return
	clear_submissions_panel()
	_land_on_rail_stop("tournament")


## Silent teardown for Main's own routes (a fresh room
## entry): no landing - Main is already driving.
func clear_submissions_panel() -> void:
	if not _submissions_panel_up:
		return
	_submissions_panel_up = false
	_submissions_gen += 1
	if _submissions_panel != null:
		# Freed, not parked - the panels' rule: parked
		# holders orphan their meshes at renderer
		# teardown.
		if _submissions_panel.get_parent() != null:
			remove_child(_submissions_panel)
		_submissions_panel.queue_free()
		_submissions_panel = null
		_submissions_face = null
		_submissions_back_btn = null
		_submissions_btn_tex.clear()
		_submissions_btn_home.clear()
	_restore_room_pick_states()
	_set_focused(null)
	_refresh_focusables()


## Panel queries (Main's feeds and the smokes read the
## panel the way the other smokes read their subjects).
func is_submissions_panel_up() -> bool:
	return _submissions_panel_up


func submissions_panel_holder() -> Node3D:
	return _submissions_panel


func submissions_panel_face_quad() -> ClickableQuad:
	return _submissions_face


func submissions_panel_back_quad() -> ClickableQuad:
	return _submissions_back_btn


func _build_submissions_panel() -> void:
	_submissions_panel = Node3D.new()
	_submissions_panel.name = "SubmissionsPanel"
	# The SETUP panel's seat and face measure (PANELFIT):
	# front and centre at reading distance, the face
	# 2.16x1.505 at the standing texture density, and one
	# full-width BACK row seated under it.
	_submissions_panel.position = Vector3(0.0, 1.32, -2.35)
	var placeholder: Texture2D = TextureFactory.make_solid(Color(0.07, 0.07, 0.11))
	_submissions_face = ClickableQuad.new()
	_submissions_face.setup("submissions_panel_face", "", placeholder, Vector2(2.16, 1.505))
	_submissions_face.position = Vector3(0.0, 0.8925, 0.0)
	_submissions_face.pick_enabled = false
	_submissions_panel.add_child(_submissions_face)
	_submissions_back_btn = ClickableQuad.new()
	_submissions_back_btn.setup("submissions_back", "", placeholder, Vector2(2.01, 0.17))
	_submissions_back_btn.position = Vector3(0.0, 0.0, 0.0)
	_submissions_panel.add_child(_submissions_back_btn)
	# ENDGAME (Part B): the button wears the machined
	# dress - its focus read is the bevel-lift, not the
	# frame, so the frame is suppressed and the home is
	# recorded for the lift to rise off.
	_submissions_back_btn.suppress_frame = true
	_submissions_btn_home[_submissions_back_btn] = _submissions_back_btn.position
	# No face_point here: the holder is oriented in
	# show_submissions_panel, once it is inside the tree
	# (the placard's lesson).


## Panel textures - face plus the one button - render
## from the standing lines, generation-guarded like the
## SETUP panel's: renders serialize through the shared
## factory, a lines change during a render marks
## pending, and the follow-up runs when the live one
## lands.
func _request_submissions_render(immediate: bool) -> void:
	if not _submissions_panel_up:
		return
	if _submissions_render_in_flight or (not immediate and Time.get_ticks_msec() - _submissions_render_msec < 250):
		_submissions_render_pending = true
		return
	_submissions_render_pending = false
	_submissions_render_in_flight = true
	_submissions_render_msec = Time.get_ticks_msec()
	_submissions_gen += 1
	_fill_submissions_textures(_submissions_gen)


func _after_submissions_render() -> void:
	_submissions_render_in_flight = false
	if _submissions_render_pending and _submissions_panel_up:
		_submissions_render_pending = false
		_submissions_render_in_flight = true
		_submissions_render_msec = Time.get_ticks_msec()
		_submissions_gen += 1
		_fill_submissions_textures(_submissions_gen)


func _fill_submissions_textures(gen: int) -> void:
	var face_tex: Texture2D = await _factory.render_texture(
		RoomSpecs.submissions_panel_spec(_submission_lines), Vector2i(1472, 1024))
	if gen != _submissions_gen or not _submissions_panel_up or _submissions_face == null:
		_after_submissions_render()
		return
	_submissions_face.set_texture(face_tex)
	# The button fills in two passes (the SETUP panel's
	# discipline): the RESTING dress, then the LIFTED one.
	for lifted_pass: bool in [false, true]:
		if not await _fill_submissions_button(gen, lifted_pass):
			_after_submissions_render()
			return
	_after_submissions_render()


## One dress of the BACK button (the SETUP panel's
## _fill_setup_button, one-button form): renders it,
## files it in the button's pair, and seats the
## focus-correct dress the pair can offer. Returns false
## when the fill went stale mid-render.
func _fill_submissions_button(gen: int, lifted_variant: bool) -> bool:
	if _submissions_back_btn == null:
		return true
	var tex: Texture2D = await _factory.render_texture(
		RoomSpecs.panel_button_spec("BACK", true, lifted_variant), Vector2i(1372, 116))
	if gen != _submissions_gen or not _submissions_panel_up:
		return false
	var pair: Array = (_submissions_btn_tex.get(_submissions_back_btn, [null, null]) as Array).duplicate()
	if pair.size() != 2:
		pair = [null, null]
	pair[1 if lifted_variant else 0] = tex
	_submissions_btn_tex[_submissions_back_btn] = pair
	if _submissions_back_btn == _focused and pair[1] != null:
		_submissions_back_btn.set_texture(pair[1])
	elif pair[0] != null:
		_submissions_back_btn.set_texture(pair[0])
	return true


## The BACK button's dress follows the focus (the SETUP
## panel's _apply_setup_panel_button_dress, one-button
## form): lifted texture + a step toward the eye while
## focused, resting texture + home seat otherwise.
func _apply_submissions_button_dress() -> void:
	var bq: ClickableQuad = _submissions_back_btn
	if bq == null:
		return
	var lifted: bool = bq == _focused
	var pair: Array = _submissions_btn_tex.get(bq, []) as Array
	if pair.size() == 2:
		var want: Texture2D = pair[1] if lifted else pair[0]
		if want != null and bq.current_texture() != want:
			bq.set_texture(want)
	if _submissions_btn_home.has(bq):
		var home: Vector3 = _submissions_btn_home[bq] as Vector3
		var seat: Vector3 = home + Vector3(0.0, 0.0, SETUP_BTN_LIFT if lifted else 0.0)
		if bq.position != seat:
			bq.position = seat


## Panel textures - face plus the two buttons - render
## from current state, generation-guarded like the SETUP
## panel's: renders serialize through the shared factory,
## a state change during a render marks pending, and the
## follow-up runs when the live one lands.
func _request_submit_panel_render(immediate: bool) -> void:
	if not _submit_panel_up:
		return
	if _submit_render_in_flight or (not immediate and Time.get_ticks_msec() - _submit_render_msec < 250):
		_submit_render_pending = true
		return
	_submit_render_pending = false
	_submit_render_in_flight = true
	_submit_render_msec = Time.get_ticks_msec()
	_submit_panel_gen += 1
	_fill_submit_panel_textures(_submit_panel_gen)


func _after_submit_render() -> void:
	_submit_render_in_flight = false
	if _submit_render_pending and _submit_panel_up:
		_submit_render_pending = false
		_submit_render_in_flight = true
		_submit_render_msec = Time.get_ticks_msec()
		_submit_panel_gen += 1
		_fill_submit_panel_textures(_submit_panel_gen)


func _fill_submit_panel_textures(gen: int) -> void:
	if _submit_challenge == null:
		_after_submit_render()
		return
	var face_tex: Texture2D = await _factory.render_texture(
		submit_face_spec(), Vector2i(1664, 400))
	if gen != _submit_panel_gen or not _submit_panel_up or _submit_panel_face == null:
		_after_submit_render()
		return
	_submit_panel_face.set_texture(face_tex)
	var send_tex: Texture2D = await _factory.render_texture(
		RoomSpecs.button_spec("SENDING..." if _submit_sending else "SEND", true), Vector2i(512, 164))
	if gen != _submit_panel_gen or not _submit_panel_up or _submit_send_btn == null:
		_after_submit_render()
		return
	_submit_send_btn.set_texture(send_tex)
	var back_tex: Texture2D = await _factory.render_texture(
		RoomSpecs.button_spec("BACK", false), Vector2i(512, 124))
	if gen != _submit_panel_gen or not _submit_panel_up or _submit_back_btn == null:
		_after_submit_render()
		return
	_submit_back_btn.set_texture(back_tex)
	_after_submit_render()


# ------------------------------------------------------- launch states

## A launch is in its load wait (Main owns the wait itself): the
## room goes DEAF for the whole wait - no quad picks, the focusable
## set is empty, _activate refuses everything, EXIT and SETUP
## included. The wait is bounded (Main's hand-off cues, its failure
## path, and the 45s cap), so no cancel control is needed, and none
## is offered.
##
## Why deaf, in full (field root cause, 2026-10-21): this room
## listens to the same gamepad the player plays VPX with, and A is
## both "activate the focused quad" here and the player's plunger
## button there. The old wait deliberately kept EXIT pickable and
## parked focus ON it ("EXIT stays live throughout"), so the
## player's first play press during the load fired EXIT: the
## session disarmed silently, VPX kept loading detached, and the
## player later exited to an editor with no watchdog on duty - the
## "never returns to the interface" failure that survived five
## builds because every switch combination left this path open.
func begin_launch(game: GameEntry) -> void:
	_launching_game_id = game.game_id
	_failed_game_id = ""
	_snap_flip_shut() ## the wall freezes for the wait: no card stands turned while the table loads
	_status_note = "Launching %s... controls are locked while the table loads" % game.title
	for q: ClickableQuad in _panels:
		q.pick_enabled = false
	for q: ClickableQuad in _panel_launches:
		if q != null:
			q.pick_enabled = false
	for k: Variant in _rail_quads.keys():
		_rail_quads[k].pick_enabled = false
	var detail_open: bool = _detail != null and _detail.is_open()
	if detail_open:
		_detail.set_launching(true)
	# FIX139: the press's receipt - the LOADING marker stands
	# on the surface the launch came from, this same frame.
	# From the wall, that is the launching panel itself; from
	# the detail, the detail's Play quad carries the state
	# (set_launching, just above) and no wall marker stands.
	_launch_marker_surface = "detail" if detail_open else "wall"
	_refresh_launch_marker()
	_set_focused(null)
	_refresh_focusables()
	# GRADFIX13 (item 2): the wait's LOADING state used to
	# also swap the launching card's plinth texture to
	# "LOADING..." (_swap_launch_textures, deleted with the
	# plinths). The state's standing surfaces are the ones
	# begin_launch already raises: the status banner's note
	# above, and the detail view's own Play quad (detail
	# launches, via set_launching just above) - the strip
	# drops no state.
	_refresh_banner()
	# FIX138: the wait's face is the room itself, at rest -
	# no marquee (abolished FIX131), no warp (abolished here).
	# The room simply sits: wall standing, starfield drifting
	# at its standing rate, the banner's note above - and
	# (FIX139) the launching surface's own LOADING strip at
	# its bottom, the press's receipt. Detail launches wait
	# the same way - the detail panel stands in front of the
	# resting room, its Play quad carrying the word.


## VPX died during the load, with the launcher still resident to
## say so: the failure lands on the wall (banner note, below)
## and browsing resumes. In detail mode the detail view is
## the visible surface - its Play button is restored and the wall
## rebuilds when it closes, as usual.
## GRADFIX13 (item 2): the failed card's plinth used to be
## re-dressed FAILED here (via _failed_game_id's texture
## swaps in the fill paths). With the plinths stripped, the
## failure's standing surface is the banner note -
## _status_note names the game and the reason, and stands
## until the player browses on (the standing clear points).
## _failed_game_id is kept as the record the note derives
## from, no longer as a texture key.
func end_launch_failed(game: GameEntry, reason: String) -> void:
	_launching_game_id = ""
	_refresh_launch_marker() ## FIX139: the wait is over - the marker clears with it; the banner's failure note takes it from here
	_failed_game_id = game.game_id
	_status_note = "Launch failed: %s - %s" % [game.title, reason]
	if _detail != null and _detail.is_open():
		_detail.set_launching(false)
	# GRADFIX14 (item 2): a scan held during the load wait
	# adopts here, as the wait settles back to the wall -
	# the failure's marks are already recorded above, so
	# the adoption's rebuild carries them, and in detail
	# mode the adoption still lands in the data the detail
	# close rebuilds from.
	_adopt_pending_library()
	if _mode == "detail":
		return
	_rebuild_wall()


## FIX166: the table session ended and the RESIDENT room
## resumes - the stay-in-VR hold's return (the watchdog
## signalled through the contract; Main calls here, then
## consumes the return origin, which lands the focus
## where a cold-boot return would have). The failure
## path's unfreeze minus the failure: the wait's marks
## clear (the marker, the banner's note), the detail's
## Play restores if the detail stands open, a scan held
## during the session adopts (the GRADFIX14 act, the
## failure path's own), and the wall rebuilds - which is
## what re-seats the panels and re-derives their pick
## states, exactly as after a failed load. In detail mode
## the rebuild waits for the detail's close, as the
## failure path leaves it.
func end_launch_resumed(game: GameEntry) -> void:
	_launching_game_id = ""
	_refresh_launch_marker() ## FIX139: the wait is over - the marker clears with it
	_status_note = ""
	if _detail != null and _detail.is_open():
		_detail.set_launching(false)
	_adopt_pending_library()
	if _mode == "detail":
		return
	_rebuild_wall()


## FIX139: the LOADING marker's one writer. The marker stands
## on exactly the pooled panel whose game the wait is loading,
## and only when the launch's surface is the wall (a detail
## launch's surface is the detail, whose Play quad carries the
## state instead - see begin_launch). begin_launch and
## end_launch_failed are the only call sites - the two places
## the wait's state changes; a successful hand-off exits the
## process, so no clear is owed there, and a return boot mints
## every marker hidden. Under the NC seam
## (PVLDS_FIX139_NC=nomarker) the marker never stands, so the
## fix139 legs fail by name.
func _refresh_launch_marker() -> void:
	var want: String = _launching_game_id if _launch_marker_surface == "wall" else ""
	if RoomSpecs.fix139_nc == "nomarker":
		want = ""
	# FIX140: the marker stands on the LAUNCHED PANEL - the
	# (game, mode) entry the press was recorded on - not on
	# whichever entry the game happens to hold. A double-duty
	# game's other panel keeps its marker down.
	# FIX141: the entry is the (game, mode, SEAT) entry - a
	# game standing at several rows holds a panel per row,
	# and only the pressed row's panel carries the receipt.
	var want_nodes: Dictionary = {}
	if want != "":
		want_nodes = pool_nodes(want, _launch_panel_mode if _launch_panel_mode != "" else "card", _launch_panel_seat)
	var want_root: ClickableQuad = null
	if not want_nodes.is_empty():
		want_root = want_nodes.get("root") as ClickableQuad
	for key: Variant in _panel_pool.keys():
		var nodes: Dictionary = _panel_pool[key] as Dictionary
		var plate: MeshInstance3D = nodes.get("loading_plate") as MeshInstance3D
		var label: Label3D = nodes.get("loading_label") as Label3D
		if plate == null or label == null:
			continue
		var on: bool = want_root != null and (nodes.get("root") as ClickableQuad) == want_root
		plate.visible = on
		label.visible = on


## FIX139 queries (the fix139 smoke reads the marker the way
## the lockout smoke reads the wait): whose marker stands -
## a game_id, "" when none - and one game's marker label, for
## the seat and text legs.
func launch_marker_game_id() -> String:
	for key: Variant in _panel_pool.keys():
		var nodes: Dictionary = _panel_pool[key] as Dictionary
		var label: Label3D = nodes.get("loading_label") as Label3D
		if label != null and label.visible:
			return str(nodes.get("game_id", ""))
	return ""


func launch_marker_visible_for(game_id: String) -> bool:
	return game_id != "" and launch_marker_game_id() == game_id


## FIX140 query: the panel whose LOADING marker stands for
## this game (null when none) - the fix140 legs judge WHICH
## of a double-duty game's two panels carries the receipt.
func launch_marker_panel(game_id: String) -> ClickableQuad:
	if game_id == "":
		return null
	for key: Variant in _panel_pool.keys():
		var nodes: Dictionary = _panel_pool[key] as Dictionary
		if str(nodes.get("game_id", "")) != game_id:
			continue
		var label: Label3D = nodes.get("loading_label") as Label3D
		if label != null and label.visible:
			return nodes.get("root") as ClickableQuad
	return null


func launch_marker_label(game_id: String) -> Label3D:
	# The standing marker's label first (a double-duty game
	# holds one per mode; the visible one is the receipt the
	# legs judge); then the launch mode's entry, then any.
	var fallback: Label3D = null
	for key: Variant in _panel_pool.keys():
		var nodes: Dictionary = _panel_pool[key] as Dictionary
		if str(nodes.get("game_id", "")) != game_id:
			continue
		var label: Label3D = nodes.get("loading_label") as Label3D
		if label == null:
			continue
		if label.visible:
			return label
		if str(nodes.get("mode", "")) == (_launch_panel_mode if _launch_panel_mode != "" else "card"):
			fallback = label
		elif fallback == null:
			fallback = label
	return fallback


## The wall fade itself: panels, their Launch buttons, the rail,
## and the banner. Change-guarded - the haze pass calls this
## as the centre moves. Each card's fade is multiplied by
## its haze (the background stack's fourth layer): the marquee
## dims the whole wall, the haze dims the far columns further.
## The wall-alpha write counter (the hitchhunt smoke reads
## the deltas across its cruises: the write-on-change law's
## structural proof, immune to harness-box pacing).
func alpha_write_count() -> int:
	return _alpha_write_count


## OPTIMIZE round (item 5): the standing-cost audit's account.
## Totals since boot plus per-second rates over the room's
## accumulated at-rest time (see the counter block at
## _alpha_write_count). Rates read 0.0 until a rest stretch
## has accumulated.
func standing_cost_stats() -> Dictionary:
	var rest_s: float = float(_sc_rest_msec) / 1000.0
	if _sc_rest_since > 0:
		rest_s += float(Time.get_ticks_msec() - _sc_rest_since) / 1000.0
	var denom: float = maxf(rest_s, 0.001)
	return {
		"mimic_evals_total": _sc_mimic_evals,
		"mimic_evals_per_sec_at_rest": float(_sc_mimic_evals) / denom,
		"label_reassign_total": _sc_label_reassign,
		"label_reassign_per_sec_at_rest": float(_sc_label_reassign) / denom,
		"alpha_writes_total": _alpha_write_count,
		"alpha_writes_per_sec_at_rest": float(_alpha_write_count) / denom,
		"face_assigns_total": _sc_face_assigns,
		"noop_face_swaps_total": _sc_noop_face_swaps,
		"noop_face_swaps_per_sec_at_rest": float(_sc_noop_face_swaps) / denom,
		"pop_visits_at_rest_total": _sc_pop_visits_rest,
		"pop_visits_per_sec_at_rest": float(_sc_pop_visits_rest) / denom,
		"rest_seconds": rest_s,
	}


## Grow an alpha cache to index i with the never-written
## stamp (-1: every real alpha is >= 0, so the first pass
## always writes).
func _alpha_cache_ensure(cache: Array[float], i: int) -> void:
	while cache.size() <= i:
		cache.append(-1.0)


func _apply_wall_alpha(a: float) -> void:
	# GRADFIX17 (item 2): the pass runs when the global fade
	# moved OR the haze's centre moved - and then writes
	# only the alphas that actually change (see the state
	# block at _alpha_write_count). The pre-fix law, restored
	# by PVLDS_GF17_NC=hazeall, writes everything on both
	# triggers: that per-column write storm is what the
	# hitchhunt smoke's alpha leg fails against by name.
	var nc_all: bool = debug_gf17_nc == "hazeall"
	var centre_col: int = _grid_coord(_centre_index).x if _centre_index >= 0 and _centre_index < _panels.size() else -1
	if not nc_all and absf(a - _wall_alpha_applied) < 0.002 and centre_col == _alpha_haze_centre:
		return
	_wall_alpha_applied = a
	_alpha_haze_centre = centre_col
	for i: int in range(_panels.size()):
		var want_p: float = a * _haze_for(i)
		_alpha_cache_ensure(_panel_alpha_applied, i)
		if nc_all or absf(want_p - _panel_alpha_applied[i]) >= 0.002:
			_panel_alpha_applied[i] = want_p
			_panels[i].set_content_alpha(want_p)
			_alpha_write_count += 1
	for i2: int in range(_panel_launches.size()):
		if _panel_launches[i2] != null:
			var want_l: float = a * _haze_for(i2)
			_alpha_cache_ensure(_launch_alpha_applied, i2)
			if nc_all or absf(want_l - _launch_alpha_applied[i2]) >= 0.002:
				_launch_alpha_applied[i2] = want_l
				_panel_launches[i2].set_content_alpha(want_l)
				_alpha_write_count += 1
	for bi2: int in range(_board_nodes.size()):
		var bnode3: MeshInstance3D = _board_nodes[bi2] as MeshInstance3D
		if bnode3 != null and bi2 < _board_nodes.size():
			var bmat3: StandardMaterial3D = bnode3.material_override as StandardMaterial3D
			if bmat3 != null:
				var want_b: float = a * _haze_for(bi2)
				_alpha_cache_ensure(_board_alpha_applied, bi2)
				if nc_all or absf(want_b - _board_alpha_applied[bi2]) >= 0.002:
					_board_alpha_applied[bi2] = want_b
					bmat3.albedo_color = Color(1.0, 1.0, 1.0, want_b)
					_alpha_write_count += 1
	for k: Variant in _rail_quads.keys():
		var rq: ClickableQuad = _rail_quads[k] as ClickableQuad
		if rq != null:
			var rkey: String = "rail:" + str(k)
			if nc_all or absf(a - float(_alpha_flat_applied.get(rkey, -1.0))) >= 0.002:
				_alpha_flat_applied[rkey] = a
				rq.set_content_alpha(a)
				_alpha_write_count += 1
	for skey: Variant in _strip_quads.keys():
		var sq: ClickableQuad = _strip_quads[skey] as ClickableQuad
		if sq != null:
			var skey2: String = "strip:" + str(skey)
			if nc_all or absf(a - float(_alpha_flat_applied.get(skey2, -1.0))) >= 0.002:
				_alpha_flat_applied[skey2] = a
				sq.set_content_alpha(a)
				_alpha_write_count += 1
	# The status line fades with the wall, and so do the
	# cards' nameplates (plate + label ride their cards).
	# The plates all share one material, so its alpha is
	# set once, here.
	if _status_label != null:
		if nc_all or absf(a - float(_alpha_flat_applied.get("status", -1.0))) >= 0.002:
			_alpha_flat_applied["status"] = a
			_status_label.modulate = Color(0.92, 0.95, 1.0, a)
			_status_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9 * a)
			_alpha_write_count += 1
	# READOUT: the numbers label and the tournie controls
	# line's second label fade with the wall too.
	if _numbers_label != null:
		if nc_all or absf(a - float(_alpha_flat_applied.get("numbers", -1.0))) >= 0.002:
			_alpha_flat_applied["numbers"] = a
			_numbers_label.modulate = Color(0.78, 0.83, 0.92, a)
			_numbers_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9 * a)
			_alpha_write_count += 1
			# AUTOFIND: the update segment fades with the
			# numbers line it rides (its amber at the same a).
			if _update_label != null:
				_update_label.modulate = Color(RoomSpecs.NUMBER_POP, a)
				_update_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9 * a)
	if _controls_label != null:
		if nc_all or absf(a - float(_alpha_flat_applied.get("controls", -1.0))) >= 0.002:
			_alpha_flat_applied["controls"] = a
			_controls_label.modulate = Color(0.78, 0.83, 0.92, a)
			_controls_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.9 * a)
			_alpha_write_count += 1
	if nc_all or absf(a - float(_alpha_flat_applied.get("plate", -1.0))) >= 0.002:
		_alpha_flat_applied["plate"] = a
		_plate_mat().albedo_color = Color(0.0, 0.0, 0.0, 0.66 * a)
		_alpha_write_count += 1
	# The tournie borders fade with the wall too (GRADFIX8
	# item 4): their materials are shared per type, so the
	# global alpha is set once per type here - the same
	# shared-material terms the nameplates already ride.
	for bk: Variant in _border_mats.keys():
		var bkey2: String = "border:" + str(bk)
		if nc_all or absf(a - float(_alpha_flat_applied.get(bkey2, -1.0))) >= 0.002:
			_alpha_flat_applied[bkey2] = a
			(_border_mats[bk] as ShaderMaterial).set_shader_parameter("global_alpha", clampf(a, 0.0, 1.0))
			_alpha_write_count += 1
	for idx: int in range(_panels.size()):
		if idx < _panel_labels.size() and _panel_labels[idx] != null:
			var la: float = a * _haze_for(idx)
			_alpha_cache_ensure(_label_alpha_applied, idx)
			if nc_all or absf(la - _label_alpha_applied[idx]) >= 0.002:
				_label_alpha_applied[idx] = la
				_panel_labels[idx].modulate = Color(0.96, 0.97, 1.0, la)
				_panel_labels[idx].outline_modulate = Color(0.0, 0.0, 0.0, 0.9 * la)
				_alpha_write_count += 1


## Load-wait queries (the lockout smoke reads the room the way the
## placard smoke reads the placard): is a wait in progress, what
## the banner note says, where focus sits, how many focus stops
## exist, and the rail quads by key.
## FIX166: whether the detail view stands open - Main's
## hold resume reads it to defer the return origin's
## consumption until the detail closes (the origin seats
## wall focus; the detail owns the room while it stands).
func is_detail_open() -> bool:
	return _detail != null and _detail.is_open()


func is_launch_in_wait() -> bool:
	return _launching_game_id != ""


func launch_status_note() -> String:
	return _status_note


func focusable_count() -> int:
	return _focusables.size()


func focused_quad() -> ClickableQuad:
	return _focused


func rail_quad(key: String) -> ClickableQuad:
	var q: Variant = _rail_quads.get(key, null)
	return q as ClickableQuad


## Letter-jump queries (the letters smoke reads the room the
## way the other smokes read theirs): a strip slot by key, the
## standing net ("" when none), and whether a slot is pickable
## in the current view.
func letter_quad(key: String) -> ClickableQuad:
	var q: Variant = _strip_quads.get(key, null)
	return q as ClickableQuad


func active_letter_net() -> String:
	return _letter_net


func strip_slot_pickable(key: String) -> bool:
	var q: ClickableQuad = letter_quad(key)
	return q != null and q.visible and q.pick_enabled


## NEXTROUND (item 1): the colour state the slot's worn face
## was rendered for ("plain" / "dim" / "accent"), or "" when
## the slot has not been dressed yet. The letters smoke's
## strip-colour legs assert the encoding from this record.
func strip_slot_state(key: String) -> String:
	return str(_strip_worn_state.get(key, ""))


## Pop-out queries (the pop shot hook reads the room the way the
## other smokes read theirs): a panel's current pop amount, how
## far it currently sits off its wall-flush position, and the
## panel the shared focus would pop.
func panel_pop_amount(q: ClickableQuad) -> float:
	var idx: int = _panels.find(q)
	if idx < 0:
		return 0.0
	return _panel_pop[idx]


func panel_pop_offset(q: ClickableQuad) -> Vector3:
	var idx: int = _panels.find(q)
	if idx < 0:
		return Vector3.ZERO
	return q.position - _panel_base_pos[idx]


func pop_target() -> ClickableQuad:
	return _pop_target_panel()


## Sizing queries (the shot suites read these): the wall's
## live card size, a panel's recorded art aspect (0 = none),
## and the scale a panel reaches at FULL pop given its art -
## the very numbers _update_pop interpolates toward, so a
## shot can assert the end state without re-deriving it.
func grid_panel_size() -> Vector2:
	return _panel_size


func panel_art_aspect(q: ClickableQuad) -> float:
	var idx: int = _panels.find(q)
	if idx < 0 or idx >= _panel_art_aspect.size():
		return 0.0
	return _panel_art_aspect[idx]


## A panel's full-pop scale: UNIFORM on the dome (DOME5) -
## the flat wall's true-aspect grow is retired; every card
## pops to POP_OUT_SCALE on both axes. The signature stays
## for the shot suites that pin the end state.
func panel_full_pop_scale(q: ClickableQuad) -> Vector2:
	return Vector2(POP_OUT_SCALE, POP_OUT_SCALE)


# ------------------------------------------------------------ power-on mimic

## The power-on's per-frame driver, on _process beside the
## pop and the swing. The performer is chosen from the pop
## target (the room's one shared focus), but only after the
## candidate has RESTED for POWER_SETTLE_SEC - a focus that
## is still travelling (bumper flips, fast stick sweeps)
## never starts a cascade, so the wall stays calm under
## fast navigation. A swing reads as no candidate at
## all; detail, placard, SETUP and launch already null the
## pop target, so every cancel Chris named funnels through
## "the candidate changed (or vanished)": the performer
## restores in the same frame and the new candidate's own
## settle clock starts.
func _update_power(delta: float) -> void:
	var cand: ClickableQuad = _pop_target_panel()
	if _tournament:
		cand = null ## boards are standings, not backglasses: no power-on performance stands on a Tournament panel
	if _swing_active:
		cand = null
	if cand != null and _flip_idx >= 0 and _panels[_flip_idx] == cand and _flip_t > 0.0:
		cand = null ## a turned card shows its back: the power-on performs on fronts only (a flip starting mid-performance restores it - see _toggle_flip)
	if cand != _power_candidate:
		_power_candidate = cand
		_power_candidate_t = 0.0
		if cand != _power_missed:
			_power_missed = null
	else:
		_power_candidate_t += delta
	if _power_panel != null and cand != _power_panel:
		var trigger: String = "focus_moved"
		if _swing_active:
			trigger = "swing"
		elif cand == null:
			trigger = "focus_cleared"
		_restore_power(trigger)
	if _power_panel == null and cand != null and cand != _power_missed and _power_candidate_t >= POWER_SETTLE_SEC:
		_start_power(cand)
	if _power_panel != null and _power_phase == 1:
		_power_t += delta
		_apply_power()
		if _power_t >= POWER_CASCADE_SEC:
			_power_phase = 2
			print("POWER: phase 1->2 game=\"%s\"" % (_power_game.title if _power_game != null else ""))
			_apply_power()


## Start the power-on on a settled card. The mode is chosen
## once, here: a pair card (its flat extraction cached the
## author's On half - GameEntry.pair_on_art) crossfades,
## mode 3; every other card takes the mimic grade, mode 2.
##
## The SUBJECT the performance plays on (the graduation's
## reading of the user's law): the card's resting face is
## the author shot, so the mimic performs on the BACKGLASS
## - the shipped subject from before the shot era. FIX162:
## the subject is the backglass's PREPARED ART TEXTURE (the
## same texture the card's own rest bind wears), never a
## rendered face — the rendered-subject cache is deleted,
## and the badges ride the overlay as uniforms. The window
## fill warms the extraction itself; focus time never
## extracts. A table with NO author shot keeps the shipped
## behavior exactly: its resting face IS the backglass (or
## the embedded/title face), and the performance samples
## the face the card already wears. A shot table with no
## backglass at all has nothing to perform on: the shot
## simply stands (marked missed, like a not-ready face).
## Either way the overlay samples a prepared face texture,
## so no extraction or file work ever happens on focus. A
## card whose face texture is somehow not ready is skipped
## for this focus (marked missed), never retried per frame.
func _start_power(panel: ClickableQuad) -> void:
	var game: GameEntry = _scanner.game_by_id(panel.payload) if _scanner != null else null
	var label: String = game.title if game != null else panel.payload
	var face_tex: Texture2D = panel.current_texture()
	if face_tex == null:
		_power_missed = panel
		print("POWER: start game=\"%s\" skipped (face texture not ready)" % label)
		return
	if face_tex == _placeholder_tex:
		# The panel still wears the wall's placeholder: its
		# face has not streamed in. Starting here would bind
		# the overlay to that dark solid for the whole
		# performance - the boot fault, where focus is
		# restored onto the last-played card at setup, before
		# any face has rendered, and the card stood dark
		# until focus moved (Chris, 2026-10-27). Skip like
		# the not-ready case above; the face's arrival in
		# the window fill clears the missed mark and the
		# performance starts on the real face, no input
		# needed.
		_power_missed = panel
		print("POWER: start game=\"%s\" skipped (face still the placeholder)" % label)
		return
	var on_tex: Texture2D = null
	var subject_substituted: bool = false ## FIX162: a prepared backglass subject replaced the sampled face below (the undressed guard's witness)
	if game != null:
		var on_path: String = game.pair_on_art()
		if on_path != "":
			# FIX162: the crossfade's target is the On half's
			# prepared art texture itself — the badges ride
			# the overlay as uniforms (see the tail below),
			# where the GRADFIX12 per-state rendered cache
			# used to compose them onto a capture.
			on_tex = _power_on_cached(game)
			if on_tex == null:
				_prepare_power_on(panel, game)
				return
	if on_tex != null and game != null and not game.has_shot_face():
		# GRADFIX8 item 2: a pair card's STANDING face is now
		# its lit On half (GameEntry._standing_face), so the
		# panel's own texture no longer holds the unlit glass
		# this crossfade starts from. Perform on the backglass
		# subject instead - the same Off extraction the
		# shot-faced path below uses - so the cascade's first
		# instant is the dark glass exactly as before the fix,
		# and only the resting wall changed. (A shot-faced pair
		# card keeps the shipped shape: its overlay starts from
		# the shot it stands in and crossfades to the On half.)
		var pair_subject: Texture2D = _power_subject_cached(game)
		if pair_subject == null:
			_prepare_power_subject(panel, game)
			return
		face_tex = pair_subject
		subject_substituted = true
	if on_tex == null and game != null and game.has_shot_face():
		# The shot era's subject rule: perform on the
		# backglass, not on the shot the card rests at.
		if game.backglass_source() == "":
			_power_missed = panel
			print("POWER: start game=\"%s\" skipped (author shot stands; no backglass to perform on)" % label)
			return
		var subject: Texture2D = _power_subject_cached(game)
		if subject == null:
			# Not prepared yet: prepare it off the frame
			# path; the preparation retries the start when
			# it lands, if this card still holds the settle.
			_prepare_power_subject(panel, game)
			return
		face_tex = subject
		subject_substituted = true
	if panel.is_shader_faced() and not panel.face_is_dressed() and not subject_substituted:
		# FIX162: the card has not dressed and no subject was
		# substituted above — the sampled "face" is the card's
		# rest standing in for a face that has not landed yet.
		# Skip like the placeholder case at the head; the
		# face's arrival in the fill clears the missed mark
		# and the performance starts on the real face.
		_power_missed = panel
		print("POWER: start game=\"%s\" skipped (face not dressed yet)" % label)
		return
	# FIX162: the overlay's badge set. The subjects are raw
	# art now, so the badges the settled performance must
	# carry are supplied as uniforms from the live truths —
	# unless the subject is a composed title face (its badges
	# are baked into its own texture), or the GRADFIX12 NC
	# stands (PVLDS_GRADFIX12_NC=powerbadge: the badgeless
	# pre-fix performance, against which the xpress smoke's
	# "x-press star:" legs fail by name).
	var badges: Dictionary = {}
	if game != null and OS.get_environment("PVLDS_GRADFIX12_NC") != "powerbadge":
		var art_subject: bool = subject_substituted or on_tex != null
		if not art_subject:
			var pidx: int = _panels.find(panel)
			art_subject = pidx >= 0 and pidx < _panel_art_aspect.size() and _panel_art_aspect[pidx] > 0.0
		if art_subject:
			badges = _card_face_state(game, _store != null and _store.is_favorite(game.game_id), game.is_pup_tagged(), _pinemhi_mark(game))
	_power_panel = panel
	_power_game = game
	_power_t = 0.0
	_power_phase = 1
	_power_pair = on_tex != null
	_power_mode = 3 if _power_pair else 2
	_build_power_overlay(panel, face_tex, on_tex, badges)
	print("POWER: start game=\"%s\" mode=%d %s" % [
		label, _power_mode,
		"pair-crossfade" if _power_pair else "mimic"])
	print("POWER: phase 0->1 game=\"%s\"" % label)
	_apply_power()


## FIX162: the power-on's subject for a shot-faced game:
## its backglass's PREPARED ART TEXTURE (the same texture the
## card's rest bind wears), answered from the decode pipeline
## — never a rendered face. Null while the backglass has not
## been prepared anywhere yet; _prepare_power_subject owns
## the warming. There is no favourite/mark keying any more:
## the badges ride the overlay as uniforms read live at
## build time, so no cached subject can wear a stale badge
## (the GRADFIX12 law, kept by construction instead of by
## cache invalidation). The xpress smoke reads this method
## for its trace, as it did the rendered cache's.
func _power_subject_cached(game: GameEntry) -> Texture2D:
	var path: String = game.backglass_face_path_ready()
	if path == "":
		return null
	return _prepared_face_texture(path)


## FIX162: the pair crossfade's On half as a prepared art
## texture — the settled overlay of a pair card IS this
## texture, with the overlay's badge uniforms over it,
## exactly as the standing card wears its own shader's.
## Null while unprepared.
func _power_on_cached(game: GameEntry) -> Texture2D:
	var path: String = game.pair_on_art()
	if path == "":
		return null
	return _prepared_face_texture(path)


## FIX162: warm a game's pair On texture off the frame path
## (dispatch the decode pump, poll for the prepared texture)
## and, if its card still holds the settle when it lands,
## start the performance then (the subject preparation's
## shape, for the crossfade's target). The poll is bounded;
## a stale preparation just leaves the texture warm.
func _prepare_power_on(panel: ClickableQuad, game: GameEntry) -> void:
	if bool(_power_on_inflight.get(game.game_id, false)):
		return
	var on_path: String = game.pair_on_art()
	if on_path == "":
		return
	_power_on_inflight[game.game_id] = true
	var gen: int = _gen
	_art_pipe_dispatch_one(on_path)
	var waited: int = 0
	var tex: Texture2D = null
	while gen == _gen and waited < 1200:
		tex = _prepared_face_texture(on_path)
		if tex != null:
			break
		await get_tree().process_frame
		waited += 1
	_power_on_inflight.erase(game.game_id)
	if gen != _gen:
		return
	if tex != null and _power_panel == null and _power_candidate == panel and panel != _power_missed:
		_start_power(panel)


## FIX162: warm a game's power-on subject off the frame path
## and, if its card still holds the settle when it lands,
## start the performance then. One preparation per game at
## a time; a stale preparation (focus moved, wall rebuilt)
## just leaves the texture warm for the next visit.
func _prepare_power_subject(panel: ClickableQuad, game: GameEntry) -> void:
	if bool(_power_subject_inflight.get(game.game_id, false)):
		return
	var gen: int = _gen
	# GRADFIX6 items 2+3: the ready probe only - a cold
	# backglass must not extract synchronously on the focus
	# path (the convicted seat-path block). Ask the warmer
	# forward once per game; the candidate machinery
	# re-prepares while focus rests, and the performance
	# starts when the extraction lands.
	var path: String = game.backglass_face_path_ready()
	if path == "" and game.backglass_source() != "":
		if not _power_prefetch_asked.has(game.game_id):
			_power_prefetch_asked[game.game_id] = true
			art_prefetch_requested.emit([game])
		return
	if path == "":
		return
	_power_prefetch_asked.erase(game.game_id)
	_power_subject_inflight[game.game_id] = true
	_art_pipe_dispatch_one(path)
	var waited: int = 0
	var tex: Texture2D = null
	while gen == _gen and waited < 1200:
		tex = _prepared_face_texture(path)
		if tex != null:
			break
		await get_tree().process_frame
		waited += 1
	_power_subject_inflight.erase(game.game_id)
	if gen != _gen:
		return
	if tex != null and _power_panel == null and _power_candidate == panel and panel != _power_missed:
		_start_power(panel)


## Build the mimic's one overlay quad over the performing
## card's face: sized to the WHOLE face (a dome face is
## full-bleed art - the nameplate is 3D furniture riding
## above the overlay, not a band painted into the face), and
## sampling the subject's texture whole. FIX162: the subject
## and the pair On source are PREPARED FACE TEXTURES (exactly
## _panel_face_px, cover-cropped by prepare_face_image), so
## they bind directly — the AtlasTexture windowing the
## rendered faces needed is gone — and the badge set rides
## as uniforms (badges: the _card_face_state dictionary the
## caller resolved, {} for a badgeless performance), drawn
## by the mimic shader's own badge block in the card
## shader's geometry, so the settled overlay and the
## standing card are the same picture.
func _build_power_overlay(panel: ClickableQuad, face_tex: Texture2D, on_tex: Texture2D, badges: Dictionary = {}) -> void:
	var art_rect: Rect2 = Rect2(0.0, 0.0, float(_panel_face_px.x), float(_panel_face_px.y))
	_power_mat = ShaderMaterial.new()
	_power_mat.shader = MIMIC_SHADER
	# The overlay's rung in the card stack (see
	# _make_card_nodes): it grades the FACE, so it draws after
	# the face (-3) and the plate (-2), under the label (0).
	if OS.get_environment("PVLDS_GRAD_NC") != "nofaceorder":
		_power_mat.render_priority = -1
	_power_mat.set_shader_parameter("face_tex", face_tex)
	_power_mat.set_shader_parameter("power", 0.0)
	_power_mat.set_shader_parameter("sweep", 0.0)
	_power_mat.set_shader_parameter("has_pair", 0.0)
	_power_mat.set_shader_parameter("badge_atlas", ClickableQuad.badge_atlas_texture())
	var bmask: int = (1 if bool(badges.get("fav", false)) else 0) \
		| (2 if bool(badges.get("pup", false)) else 0)
	_power_mat.set_shader_parameter("badge_mask", bmask)
	_power_mat.set_shader_parameter("mark_state", int(badges.get("mark", 0)))
	_power_mat.set_shader_parameter("mark_color", badges.get("mark_color", Color(0.28, 0.28, 0.36)) as Color)
	_power_mat.set_shader_parameter("mark_disc", 1.0 if bool(badges.get("mark_disc", false)) else 0.0)
	if on_tex != null:
		_power_mat.set_shader_parameter("on_tex", on_tex)
		_power_mat.set_shader_parameter("has_pair", 1.0)
		_power_mat.set_shader_parameter("pair_mix", 0.0)
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(art_rect.size.x / float(_panel_face_px.x) * _panel_size.x,
		art_rect.size.y / float(_panel_face_px.y) * _panel_size.y)
	_power_overlay = MeshInstance3D.new()
	_power_overlay.mesh = qm
	_power_overlay.material_override = _power_mat
	_power_overlay.position = Vector3(
		(art_rect.get_center().x / float(_panel_face_px.x) - 0.5) * _panel_size.x,
		(0.5 - art_rect.get_center().y / float(_panel_face_px.y)) * _panel_size.y,
		0.006)
	panel.add_child(_power_overlay)


## The cascade's current frame, applied: the mimic's
## uniforms from the cascade clock - the catch envelope,
## the sweep front, and (pair cards) the crossfade. Runs
## only while a cascade is live (and once at its settle) -
## a resting room pays nothing for the effect. At settle
## the overlay STANDS (the settled card is the graded
## face, or the author's On image) until focus leaves.
func _apply_power() -> void:
	if _power_mat == null:
		return
	_sc_mimic_evals += 1 ## OPTIMIZE standing-cost audit (observation only)
	_power_mat.set_shader_parameter("power", mimic_power_at(_power_t))
	_power_mat.set_shader_parameter("sweep", clampf(_power_t / MIMIC_SWEEP_SEC, 0.0, 1.0))
	if _power_pair:
		_power_mat.set_shader_parameter("pair_mix", pair_mix_at(_power_t))


## The catch envelope (pure, so the shots can pin it): the
## mimic prototype's stutter keys, lerped - three catches
## across 0.06-0.27 s, a sag dip to 0.62 at 0.34 s, full by
## 0.48 s, held to the cascade's end.
static func mimic_power_at(t: float) -> float:
	var keys: Array = MIMIC_POWER_KEYS
	if t <= float((keys[0] as Array)[0]):
		return float((keys[0] as Array)[1])
	for i: int in range(1, keys.size()):
		var prev: Array = keys[i - 1] as Array
		var cur: Array = keys[i] as Array
		if t <= float(cur[0]):
			var span: float = float(cur[0]) - float(prev[0])
			var f: float = 0.0 if span <= 0.0 else (t - float(prev[0])) / span
			return lerpf(float(prev[1]), float(cur[1]), f)
	return 1.0


## A pair card's crossfade position at cascade time t
## (pure, like the envelope): the Off picture holds
## through the catch, then a smoothstep crossfade
## completes exactly at the cascade's end.
static func pair_mix_at(t: float) -> float:
	if t <= PAIR_MIX_T0:
		return 0.0
	if t >= POWER_CASCADE_SEC:
		return 1.0
	var f: float = (t - PAIR_MIX_T0) / (POWER_CASCADE_SEC - PAIR_MIX_T0)
	return f * f * (3.0 - 2.0 * f)


## Focus left the performer (or a cancel fired): the
## overlay is freed and the card is its normal still
## again - restore is total because exactly one performer
## ever exists. Every restore logs its trigger (the
## field trap: a cascade that dies early should say what
## killed it).
func _restore_power(trigger: String) -> void:
	print("POWER: restore trigger=%s game=\"%s\"" % [
		trigger, _power_game.title if _power_game != null else ""])
	if _power_overlay != null and is_instance_valid(_power_overlay):
		_power_overlay.queue_free()
	_power_reset_state()


## The power state, cleared WITHOUT touching any nodes -
## for _restore_power (after it has cleaned the live one)
## and for wall rebuilds (where the nodes are dying
## anyway).
func _power_reset_state() -> void:
	_power_panel = null
	_power_candidate = null
	_power_candidate_t = 0.0
	_power_phase = 0
	_power_mode = 0
	_power_pair = false
	_power_t = 0.0
	_power_game = null
	_power_overlay = null
	_power_mat = null


## Power-on queries (the mimic shot reads the effect the
## way the other smokes read theirs): the phase (0 idle,
## 1 cascading, 2 settled lit), the performing panel, the
## mode (2 mimic grade, 3 pair crossfade), the cascade
## clock, whether the performance is a pair crossfade, and
## the standing overlay count - which doubles as the
## swap's structural assertion: a performance is ONE
## quad, and no focus ever builds a layer quad or touches
## a layer cache, because that machinery no longer exists.
func power_phase() -> int:
	return _power_phase


func power_panel() -> ClickableQuad:
	return _power_panel


func power_mode() -> int:
	return _power_mode


func power_time() -> float:
	return _power_t


func power_is_pair() -> bool:
	return _power_pair


func power_overlay_count() -> int:
	return 1 if (_power_overlay != null and is_instance_valid(_power_overlay)) else 0


## Graduation queries (the graduation smoke reads the room's
## Stage B surfaces the way the other smokes read theirs):
## the centred shelf index, the background stack's layers
## (with their parents - the world-lock leg), and the flip's
## standing state (see flip_state).
func centre_index() -> int:
	return _centre_index


func drum_node() -> Node3D:
	return _wall


func background_layers() -> Array:
	var out: Array = []
	for n: Node in [_bg_starfield, _bg_starfield_near, _bg_ring]:
		if n != null:
			out.append(n)
	return out




## The bookend-fin census (GRADFIX8 item 5): how many fin
## nodes stand anywhere in the room's subtree, counted by
## the builder's own node names. The fins are REMOVED
## (Chris's order - no builder, no seating, no gating
## remains), so the honest count is zero in both views;
## the grad and tournament smokes assert exactly that.
func bookend_fin_count() -> int:
	var n: int = 0
	for node: Node in find_children("*", "Node", true, false):
		if node.name == "BookendStart" or node.name == "BookendEnd":
			n += 1
	return n


## The wireframe-shell census (GRADFIX9): how many
## wireframe shell nodes stand anywhere in the room's
## subtree, counted by the builder's own node name. The
## shell is REMOVED (Chris's order, 2026-10-31 - no
## builder, no mesh, no field remains), so the honest
## count is zero in both views; the grad and tournament
## smokes assert exactly that.
func wireframe_shell_count() -> int:
	var n: int = 0
	for node: Node in find_children("*", "Node", true, false):
		if node.name == "WireframeShell":
			n += 1
	return n


## The desk bar's standing measurements (GRADFIX5, the
## Console leg's subject): the rail row's total span and the
## strip's, read off the laid-out quads themselves - plus the
## furniture census (every stop and slot the bar must carry).
func bar_state() -> Dictionary:
	var rail_lo: float = 1.0e9
	var rail_hi: float = -1.0e9
	var rail_bottom: float = 1.0e9
	var rail_tile_h: float = 0.0
	for k: Variant in _rail_quads.keys():
		var q: ClickableQuad = _rail_quads[k] as ClickableQuad
		if q == null:
			continue
		var half: float = q.quad_size().x * 0.5
		rail_lo = minf(rail_lo, q.position.x - half)
		rail_hi = maxf(rail_hi, q.position.x + half)
		rail_bottom = minf(rail_bottom, q.position.y - q.quad_size().y * 0.5)
		rail_tile_h = maxf(rail_tile_h, q.quad_size().y)
	var strip_lo: float = 1.0e9
	var strip_hi: float = -1.0e9
	var strip_top: float = -1.0e9
	var strip_count: int = 0
	for k2: Variant in _strip_quads.keys():
		var sq: ClickableQuad = _strip_quads[k2] as ClickableQuad
		if sq == null or not sq.visible:
			continue
		strip_count += 1
		var shalf: float = sq.quad_size().x * 0.5
		strip_lo = minf(strip_lo, sq.position.x - shalf)
		strip_hi = maxf(strip_hi, sq.position.x + shalf)
		strip_top = maxf(strip_top, sq.position.y + sq.quad_size().y * 0.5)
	# GRADFIX14 (item 1): the machined strip's census - the
	# backing bar's count (1 shipped, 0 under tileboxes),
	# the widest gap between neighbouring sections (0
	# shipped, RAIL_GAP under tileboxes), the sections'
	# order + widths read left to right off the laid-out
	# quads, and the lift census (how many sections stand
	# lifted, the greatest lift, and the focused stop's key).
	var rail_sorted: Array = []
	for k3: Variant in _rail_quads.keys():
		var q3: ClickableQuad = _rail_quads[k3] as ClickableQuad
		if q3 != null:
			rail_sorted.append([q3.position.x, str(k3), q3.quad_size().x])
	rail_sorted.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var rail_keys: Array[String] = []
	var rail_widths: Array[float] = []
	var rail_gap_max: float = 0.0
	for i3: int in range(rail_sorted.size()):
		rail_keys.append(str(rail_sorted[i3][1]))
		rail_widths.append(float(rail_sorted[i3][2]))
		if i3 > 0:
			var prev_right: float = float(rail_sorted[i3 - 1][0]) + float(rail_sorted[i3 - 1][2]) * 0.5
			var this_left: float = float(rail_sorted[i3][0]) - float(rail_sorted[i3][2]) * 0.5
			rail_gap_max = maxf(rail_gap_max, this_left - prev_right)
	var rail_lifted: int = 0
	var rail_lift_max: float = 0.0
	for k4: Variant in _rail_base_pos.keys():
		var off: float = rail_lift_offset(str(k4)).length()
		rail_lift_max = maxf(rail_lift_max, off)
		if off > RAIL_STRIP_LIFT * 0.5:
			rail_lifted += 1
	var rail_lift_target: String = ""
	if _focused != null:
		for k5: Variant in _rail_quads.keys():
			if _rail_quads[k5] == _focused:
				rail_lift_target = str(k5)
	return {
		"rail_span": rail_hi - rail_lo if rail_hi > rail_lo else 0.0,
		"strip_span": strip_hi - strip_lo if strip_hi > strip_lo else 0.0,
		"rail_stops": _rail_quads.size(),
		"rail_bar_count": 1 if _rail_bar != null else 0,
		"rail_gap_max": rail_gap_max,
		"rail_keys": rail_keys,
		"rail_widths": rail_widths,
		"rail_lifted": rail_lifted,
		"rail_lift_max": rail_lift_max,
		"rail_lift_target": rail_lift_target,
		"strip_slots": strip_count,
		# Console pass 2 (GRADFIX6 item 4): the tile height
		# and the vertical air between the rows, read off the
		# laid-out quads like the spans - the grad legs bind
		# both (gap >= 0.050 against GRADFIX5's 0.025, tile
		# height <= 0.120 against GRADFIX5's 0.135).
		"rail_tile_h": rail_tile_h,
		"rail_strip_gap": rail_bottom - strip_top if rail_bottom < 1.0e8 and strip_top > -1.0e8 else 0.0,
		"status_size": (_status_plate.mesh as QuadMesh).size if _status_plate != null and _status_plate.mesh is QuadMesh else Vector2.ZERO,
	}


## One card's title-label AABB in world space (the census
## measures labels against occluders in exactly this form).
func panel_label_world_aabb(idx: int) -> AABB:
	if idx < 0 or idx >= _panel_labels.size() or _panel_labels[idx] == null:
		return AABB()
	var l: Label3D = _panel_labels[idx]
	return l.global_transform * l.get_aabb()


## Travel queries (the nav smoke and the shots read the
## room's travel the way the other smokes read their
## subjects): the drum's yaw DEVIATION from its swing target
## in degrees - 0.0 is exact rest at the centred column -
## and whether a swing is live. (The flat wall's slide seam,
## kept under its name: the quantity it always meant was
## "how far the wall stands from rest".)
func page_slide_yaw_deg() -> float:
	if _wall == null:
		return 0.0
	return rad_to_deg(absf(_drum_yaw - _swing_to))


func page_slide_active() -> bool:
	return _swing_active


## Motion queries (GRADFIX10 items 2+3, the motion smoke
## reads the travel the way the nav smoke reads its
## subjects): the drum's current yaw and its standing
## target, in radians, and one standing board's current
## pop offset (its pair card's pop amount drives it - see
## _update_pop).
func drum_yaw_rad() -> float:
	return _drum_yaw


## The drum's yaw in degrees and whether a swing is live
## (GRADFIX12 item 1: the motion smoke's dense traces sample
## the travel through these, at the pacing the box runs).
func drum_yaw_deg() -> float:
	return rad_to_deg(_drum_yaw)


func swing_active() -> bool:
	return _swing_active


## The drum's standing swing velocity, degrees per second
## (the motion traces read it beside the yaw so a velocity
## spike and an external yaw jump are distinguishable).
func swing_velocity_deg_s() -> float:
	return rad_to_deg(_swing_vel)


func swing_target_rad() -> float:
	return _swing_to


func board_pop_offset(idx: int) -> Vector3:
	if idx < 0 or idx >= _board_nodes.size() or idx >= _board_base_pos.size():
		return Vector3.ZERO
	var node: MeshInstance3D = _board_nodes[idx] as MeshInstance3D
	if node == null:
		return Vector3.ZERO
	return node.position - (_board_base_pos[idx] as Vector3)


func _on_detail_closed() -> void:
	_mode = "wall"
	_detail_seat = "" ## FIX157: the detail is gone; its seat must never leak into a later launch
	# Favorites / recents may have changed in detail: rebuild the wall.
	_recompute_visible()
	_rebuild_wall()


func _unhandled_input(event: InputEvent) -> void:
	if _launching_game_id != "":
		return ## the load wait is deaf: no focus moves, no activation, no detail escape
	if event is InputEventKey:
		var k: InputEventKey = event
		if not k.pressed or k.echo:
			return
		match k.keycode:
			KEY_LEFT:
				_move_focus(Vector2(-1.0, 0.0))
			KEY_RIGHT:
				_move_focus(Vector2(1.0, 0.0))
			KEY_UP:
				_move_focus(Vector2(0.0, -1.0))
			KEY_DOWN:
				_move_focus(Vector2(0.0, 1.0))
			KEY_TAB:
				_cycle_focus(1)
			KEY_Y:
				_info_focused_card() ## keyboard parity with the pad's Y (see _process)
			KEY_X:
				_x_press() ## keyboard parity with the pad's X (see _process)
			KEY_F:
				cycle_card_board() ## FIX187: keyboard parity with the pad's START (MENU) - the tournament board door
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_a_press() ## keyboard parity with the pad's A (see _process)
			KEY_ESCAPE:
				if _mode == "detail":
					_detail.handle_escape()


## Scroll telemetry: the witness closes its file (final
## flush + footer) as the room leaves the tree, so a normal
## exit always lands the complete log.
func _exit_tree() -> void:
	_art_stopping = true
	_gen += 1 # the pipeline pass breaks at its next await; no new face starts
	if _scroll_telemetry_started:
		_scroll_telemetry.close()
		_scroll_telemetry_started = false


## FIX166 BULGE: open a dump window (called at a wall
## rebuild's head while the seam stands): the window runs
## ~2 s of frames and APPENDS to the boot's file (the
## first open of the process truncates it) - the entry
## sequence rebuilds repeatedly, and the streaming window
## is never the last one, so no window may eat another's
## story. Every record carries the rebuild's serial.
func _bulge_dump_open() -> void:
	if not _bulge_dump_booted:
		_bulge_dump_booted = true
		var f: FileAccess = FileAccess.open("user://bulge_dump.jsonl", FileAccess.WRITE)
		if f != null:
			f.close()
	_bulge_dump_serial += 1
	_bulge_dump_until_msec = Time.get_ticks_msec() + 2000
	_bulge_dump_frames = 0
	_bulge_dump_write_frame() ## the head milestone: the wall as the rebuild starts (frames can stall for seconds inside a heavy build - the milestones carry the story even when no frame ticks)


## FIX166 BULGE: one frame of the dump. For every seated
## panel: its grid coord, its own world height (the AABB
## of its mesh, transformed - rotation-proof), and the
## same for every descendant mesh, named by its path
## under the panel. The bulge - one node standing ~2x
## card height while the faces stream in - cannot hide
## in this record: whatever grows, its name and its
## frames are here.
func _bulge_dump_tick() -> void:
	if Time.get_ticks_msec() > _bulge_dump_until_msec:
		_bulge_dump_until_msec = 0
		print("PVLDS BULGE DUMP: window closed (rebuild %d) - %d frames written to user://bulge_dump.jsonl" % [_bulge_dump_serial, _bulge_dump_frames])
		return
	_bulge_dump_write_frame()


## FIX166 BULGE: write one frame of the dump (the per-frame
## tick's body, also called at the rebuild's head and tail
## milestones - see _bulge_dump_open).
func _bulge_dump_write_frame() -> void:
	_bulge_dump_frames += 1
	var f: FileAccess = FileAccess.open("user://bulge_dump.jsonl", FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open("user://bulge_dump.jsonl", FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	for idx: int in range(_panels.size()):
		var p: ClickableQuad = _panels[idx]
		if p == null or not is_instance_valid(p):
			continue
		var coord: Vector2i = _grid_coord(idx)
		var stack: Array = [[p, "panel"]]
		if idx < _panel_launches.size() and _panel_launches[idx] != null and is_instance_valid(_panel_launches[idx]):
			stack.append([_panel_launches[idx], "launch"]) ## the launch quad overlays the same slot - it stands in the census too
		while not stack.is_empty():
			var item: Array = stack.pop_back() as Array
			var nd: Node = item[0] as Node
			var rel: String = str(item[1])
			if nd is ClickableQuad and (nd == p or rel == "launch"):
				# A quad root is an Area3D (no AABB of its
				# own): its transform facts stand instead -
				# quad_size, local scale, the global basis's
				# column lengths, the origin.
				var rq: ClickableQuad = nd as ClickableQuad
				var pgt: Transform3D = rq.global_transform
				var rqs: Vector2 = rq.quad_size()
				var prec: Dictionary = {
					"frame": _bulge_dump_frames,
					"rebuild": _bulge_dump_serial,
					"idx": idx,
					"coord": [coord.x, coord.y],
					"node": rel,
					"quad_size": [rqs.x, rqs.y],
					"scale": [rq.scale.x, rq.scale.y, rq.scale.z],
					"basis": [snappedf(pgt.basis.x.length(), 0.001), snappedf(pgt.basis.y.length(), 0.001), snappedf(pgt.basis.z.length(), 0.001)],
					"origin": [snappedf(pgt.origin.x, 0.001), snappedf(pgt.origin.y, 0.001), snappedf(pgt.origin.z, 0.001)],
					"visible": rq.is_visible_in_tree(),
				}
				f.store_line(JSON.stringify(prec))
			if nd is MeshInstance3D:
				var mi: MeshInstance3D = nd as MeshInstance3D
				var aabb: AABB = mi.get_aabb()
				var gt: Transform3D = mi.global_transform
				var lo: Vector3 = Vector3(INF, INF, INF)
				var hi: Vector3 = Vector3(-INF, -INF, -INF)
				for cx: int in range(2):
					for cy: int in range(2):
						for cz: int in range(2):
							var corner: Vector3 = aabb.position + Vector3(
								aabb.size.x if cx == 1 else 0.0,
								aabb.size.y if cy == 1 else 0.0,
								aabb.size.z if cz == 1 else 0.0)
							var w: Vector3 = gt * corner
							lo = lo.min(w)
							hi = hi.max(w)
				var rec: Dictionary = {
					"frame": _bulge_dump_frames,
					"rebuild": _bulge_dump_serial,
					"idx": idx,
					"coord": [coord.x, coord.y],
					"node": rel,
					"h": snappedf(hi.y - lo.y, 0.001),
					"w": snappedf(hi.x - lo.x, 0.001),
					"y0": snappedf(lo.y, 0.001),
					"y1": snappedf(hi.y, 0.001),
					"visible": mi.is_visible_in_tree(),
				}
				f.store_line(JSON.stringify(rec))
			for ch: Node in nd.get_children():
				stack.append([ch, rel + "/" + ch.name])
	f.close()


func _process(delta: float) -> void:
	var tel_proc_t0: int = Time.get_ticks_usec() ## GRADFIX17 telemetry: this frame's room-side segment clock
	# The flat (non-XR) camera is STATIC at the seated viewpoint - the
	# mouse is a pure pointer there, never a look control. A view that
	# drifts with the cursor makes every click target swim (field
	# finding, round 2). XR head tracking owns the view in XR only.
	# Gamepad: the left stick moves focus, A starts the
	# focused card (selects everywhere else), B goes back in
	# the detail view, Y opens the focused card's info, X
	# toggles the focused card's favorite.
	# D-pad movement is NUKED (GRADFIX10 item 5, Chris's
	# order): "the directional pad left can navigate, which
	# is gonna let the player think they can use right
	# directional, which ends game. nuke directional
	# movement." D-pad Left/Up/Down read NOTHING here - the
	# stick (plus bumpers and the triggers' wall anchors) is
	# the only directional navigation on the pad. Keyboard
	# arrows in _unhandled_input are a separate surface and
	# keep their movement.
	# D-pad Right is NOT a focus direction: it is the BACK button,
	# with exactly two meanings in the whole app (the player's
	# ruling, 2026-10-22 - no hold gesture exists anywhere). In
	# play it is VPX's own Exit Game binding: the press lands in
	# the editor and the watchdog's close duty brings the room
	# back. Here in the room it is BACK: from a filter view its
	# first step is home to the main screen (BACKSTEP, 2026-11-07
	# - _back_step_to_all), and only from the main screen itself
	# does the press quit the app to the desktop - the rail EXIT
	# action, on the pad. B is its twin in the library wall
	# (BACKSTEP: the same step, the same exit, the same arming).
	# The left stick still moves focus in all four directions,
	# right included.
	# The press must also be ARMED (baseline-release arming,
	# field forensics 2026-10-22): a watchdog-relaunched room
	# once exited through this very path with no human press -
	# its controller reconnected mid-relaunch and the button
	# read pressed as the fresh instance polled, manufacturing
	# an edge out of _joy_prev_right's initial false. The exit
	# may fire only on a press edge that occurs AFTER this room
	# instance has observed the button released at least once.
	# A button pressed at the instance's first poll - stuck,
	# reconnect transient, still held from the game - can never
	# fire it, no matter how long it sits pressed; once a
	# released poll is witnessed, fresh presses work at once.
	# During the load wait the room is deaf (see begin_launch): the
	# poll still tracks button state - so a press held through the
	# settle can't resurface as a phantom edge afterwards - but it
	# moves no focus, activates nothing, and escapes nothing. On
	# the SETUP placard the press also does nothing: BACK is the
	# only way off the placard.
	# Scroll telemetry (observation only): start the witness
	# on the room's first visible frame, and snapshot the
	# drum's motion state BEFORE this frame's swing update -
	# the frame record below reads it against the after.
	_telemetry_start_if_needed()
	if _warmup_quad != null:
		# FIX162 (§4.7): the boot warm-up card's watch — it
		# stands until it has certainly been drawn (90
		# frames), then it leaves. FIX177 (the bulge): its
		# commission ends the moment the first wall is
		# BUILT (_gen >= 1 — the real wall, wearing the
		# same shader, is seated); it no longer waits for
		# the fill to drain (wall_ready), and no frame
		# witness rides the build road — the bench's
		# entry stream showed a 90-frame tail still
		# standing at the bulge's full size for the
		# stream's first ~90 frames. The card stands at
		# (0, 1.3, -2.2), 2.2 m from the eye against the
		# wall's 3.6 m, so while a slow rig's faces
		# streamed in it stood in the revealed room dead
		# centre at ~1.6x a wall card's apparent size —
		# the field's bulge, a dark tile over the
		# centre-middle card. Its compile purpose is
		# served across the boot (it draws behind the
		# loading screen from setup() until the build,
		# and the build precedes the reveal). The
		# no-build road keeps the old drawn witness.
		# PVLDS_FIX177_NC=oldlife restores the fill-drain
		# lifetime so the bulge smoke's rendered-extent
		# leg fails by name.
		_warmup_frames += 1
		var warmup_done: bool
		if debug_fix177_nc == "oldlife":
			warmup_done = wall_ready and _warmup_frames > 90
		elif _gen >= 1:
			warmup_done = true
		else:
			warmup_done = wall_ready and _warmup_frames > 90
		if warmup_done:
			_warmup_quad.queue_free()
			_warmup_quad = null
	var telemetry_motion_was_active: bool = _swing_active or _roll_dir != 0 or absf(_swing_vel) > 0.0001
	var telemetry_applied_yaw_before: float = _wall.rotation.y if _wall != null else _drum_yaw
	_update_background(delta) ## the starfield drift (GRADFIX4 item 5d) - its own beat, ungated
	_rb_update() ## SUBMITPANEL: the submit read-back's poll clock - asks Main for the next board fetch when one falls due
	if _bulge_dump_until_msec != 0:
		_bulge_dump_tick() ## FIX166 BULGE: the transform dump's per-frame write (inert unless the seam opened a window)
	if _plates_pending:
		# Nameplates re-derive from the labels' live AABBs
		# until every standing card's plate wears its shaped
		# block (the seat-time AABB reads empty - see
		# _refresh_card_plate).
		_plates_pending = not _refresh_all_card_plates()
	if _setup_render_pending and not _setup_render_in_flight and _setup_panel_up:
		# A throttled progress render whose state stopped
		# changing inside its window: run it now (the clock
		# inside _request_setup_panel_render still applies).
		_request_setup_panel_render(false)
	_update_pop(delta)
	_update_rail_lift(delta)
	_update_swing(delta)
	_update_scroll_arrows()
	# Scroll telemetry (observation only): one frame record
	# per rendered frame in which the drum was moving when
	# the frame began or still is when its swing update has
	# run - target, actual and applied yaw, velocity, and
	# the driver state that produced them.
	if _scroll_telemetry_started and visible and (telemetry_motion_was_active or _swing_active or _roll_dir != 0 \
			or absf(_swing_vel) > 0.0001 or absf((_wall.rotation.y if _wall != null else _drum_yaw) - telemetry_applied_yaw_before) > 0.0000001):
		var frame_fields: Dictionary = _telemetry_context()
		frame_fields["engine_frame"] = Engine.get_process_frames()
		frame_fields["frame_delta_ms"] = delta * 1000.0
		frame_fields["phase"] = "after_swing_update"
		frame_fields["swing_journey"] = _swing_journey
		frame_fields["swing_cols"] = _swing_cols
		frame_fields["swing_duration_s"] = _swing_duration
		_telemetry_record("frame", frame_fields)
	# GRADFIX17 telemetry: the motion half of this frame's
	# room work (background, plates, pop, swing) as one
	# segment - slow frames name it, so a hitch the art
	# seams did not cause still lands in the log with an
	# address.
	var tel_proc_a_ms: float = float(Time.get_ticks_usec() - tel_proc_t0) / 1000.0
	if tel_proc_a_ms >= 10.0:
		_art_event("seg", {"seg": "process_motion", "cost_ms": tel_proc_a_ms, "col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1, "roll_dir": _roll_dir})
	# OPTIMIZE standing-cost audit: accumulate at-rest time
	# (observation only). Rest = no swing, no pop motion in
	# flight, no power cascade, no pipeline pass.
	var sc_resting: bool = not _swing_active and _roll_dir == 0 and _power_phase != 1 and not _art_pipe_busy
	if sc_resting:
		if _sc_rest_since == 0:
			_sc_rest_since = Time.get_ticks_msec()
	elif _sc_rest_since > 0:
		_sc_rest_msec += Time.get_ticks_msec() - _sc_rest_since
		_sc_rest_since = 0
	_update_power(delta)
	# NEVERBLANK NC (clearfirst) only: the deferred real
	# binds land after their clear dwell. Empty in every
	# production run.
	if not _nb_nc_pending.is_empty():
		var nb_still: Array = []
		for nb_ent: Variant in _nb_nc_pending:
			var nb_arr: Array = nb_ent as Array
			var nb_left: int = int(nb_arr[2]) - 1
			if nb_left <= 0:
				(nb_arr[0] as ClickableQuad).set_texture(nb_arr[1] as Texture2D)
			else:
				nb_arr[2] = nb_left
				nb_still.append(nb_arr)
		_nb_nc_pending = nb_still
	var deaf: bool = _launching_game_id != ""
	var telemetry_cooldown_before: float = _joy_cooldown ## scroll telemetry: the poll's before (read-only)
	var telemetry_roll_before_poll: int = _roll_dir ## scroll telemetry: the roll state as this poll began (read-only)
	_joy_cooldown = maxf(0.0, _joy_cooldown - delta)
	_step_rest_timer = maxf(0.0, _step_rest_timer - delta)
	var ax: float = Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	var ay: float = Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)
	# FIX114: the raw axes pass through the per-axis
	# hysteresis (_stick_axis_dir) before they may name a
	# direction - the same thresholds and the same X-before-Y
	# priority as the flat read this replaces, so a clean
	# push, hold, or through-centre reversal steps exactly
	# as it always has, and only a reversal that never
	# centred is refused. The PVLDS_INPUT_NC=flatstick seam
	# restores the flat read so the input smoke's
	# stick-hysteresis legs fail by name.
	var dir: Vector2 = Vector2.ZERO
	if debug_input_nc == "flatstick":
		if ax < -STICK_STEP_THRESHOLD:
			dir = Vector2(-1.0, 0.0)
		elif ax > STICK_STEP_THRESHOLD:
			dir = Vector2(1.0, 0.0)
		elif ay < -STICK_STEP_THRESHOLD:
			dir = Vector2(0.0, -1.0)
		elif ay > STICK_STEP_THRESHOLD:
			dir = Vector2(0.0, 1.0)
	else:
		var sx: int = _stick_axis_dir(ax, _joy_axis_state_x)
		var sy: int = _stick_axis_dir(ay, _joy_axis_state_y)
		if sx != 0:
			dir = Vector2(float(sx), 0.0)
		elif sy != 0:
			dir = Vector2(0.0, float(sy))
	if debug_input_nc == "dpadmove":
		# The GRADFIX10 negative-control seam (harness env
		# PVLDS_INPUT_NC=dpadmove): restores the pre-nuke
		# binding - D-pad Left/Up/Down OR'd into the focus
		# directions - so the input smoke's dpad-nuke legs
		# fail by name. Empty in every real run.
		if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT):
			dir = Vector2(-1.0, 0.0)
		elif Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_UP):
			dir = Vector2(0.0, -1.0)
		elif Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_DOWN):
			dir = Vector2(0.0, 1.0)
	# FIX163: the roll's context law - the roll stands only
	# while its world stands (see _roll_context_stands);
	# anything else ends it through the one exit door, which
	# settles the drum at its nearest column.
	if _roll_dir != 0 and not _roll_context_stands():
		_end_roll()
	# The hold bookkeeping: the poll counts the discrete
	# steps of ONE continuous hold (same direction, stick
	# never released). In the STEPPED gait every step of a
	# hold is a discrete _move_focus step at the repeat
	# cadence - a hold is a train of steps. In the SMOOTH
	# gait the count arms the production roll on the hold's
	# second same-direction step (the branch below). A
	# release or a direction change ends the hold - and the
	# roll with it, through _end_roll (settle-near).
	if dir == Vector2.ZERO:
		if _roll_dir != 0:
			_end_roll() ## FIX163: a release settles the roll at the drum's nearest column (never a bare clear - that was the snap-back's other half)
		_joy_hold_dir = Vector2.ZERO
		_joy_hold_steps = 0
		_joy_hold_msec = 0
		_joy_step_queued = Vector2.ZERO ## a queued hold-repeat dies with the hold
	elif dir != _joy_hold_dir:
		if _roll_dir != 0:
			_end_roll() ## FIX163: a direction change settles the roll first; the new direction's steps proceed below
		_joy_hold_dir = dir
		_joy_hold_steps = 0
		_joy_hold_msec = 0
		_joy_step_queued = Vector2.ZERO ## and with a direction change
	elif dir != Vector2.ZERO:
		_joy_hold_msec += int(delta * 1000.0) ## FIX163: the hold ages only while the same direction stands
	# Scroll telemetry (observation only): this poll's step
	# decision, named as the branches below take it. The
	# locals are written by the branches and read only by
	# the record after them - they steer nothing.
	var telemetry_decision: String = "none"
	var telemetry_decision_source: String = "poll"
	var telemetry_decision_reason: String = "stick_neutral" if dir == Vector2.ZERO else "cooldown_active"
	var telemetry_hold_steps_before_decision: int = _joy_hold_steps
	var telemetry_cooldown_at_poll: float = _joy_cooldown
	if dir != Vector2.ZERO and _joy_cooldown <= 0.0:
		var next_cooldown: float = 0.24 ## OPTIMIZE finish: a queue-wait re-checks sooner (assigned at the block's foot)
		if not deaf:
			if _roll_dir != 0:
				telemetry_decision = "none_discrete_step"
				telemetry_decision_source = "roll"
				telemetry_decision_reason = "roll_owns_hold_travel"
				pass ## FIX163: the roll IS this hold's travel: no discrete step fires under it
			elif _wall_motion_mode == "smooth" and _joy_hold_steps >= 1 and _joy_hold_msec >= 300 and absf(dir.x) > 0.5 \
					and _roll_context_stands():
				# FIX163: the SMOOTH gait - a deliberate hold
				# (second same-direction step decision AND
				# >= 300 ms standing: a tap whose release
				# reaches the poll a frame late must never
				# arm - the tap conviction in the smoothroll
				# smoke) arms the production roll instead of
				# another discrete step (the step still
				# fires: focus steps once, then the roll
				# drive takes focus and centre from the drum).
				telemetry_decision = "begin_roll"
				telemetry_decision_source = "hold_counter"
				telemetry_decision_reason = "second_same_direction_step"
				_roll_dir = 1 if dir.x > 0.0 else -1
				_roll_source = 1
				_move_focus(dir)
				_joy_hold_steps += 1
			elif _joy_step_queued == dir and not _swing_active and _step_rest_timer <= 0.0:
				# OPTIMIZE finish: the queued hold-repeat
				# fires - the drum has landed and rested,
				# and the stick still holds the queued
				# direction (the bookkeeping above cleared
				# the queue on any release or change).
				telemetry_decision = "step"
				telemetry_decision_source = "queued_step"
				telemetry_decision_reason = "queued_repeat_fired_after_landing"
				_joy_step_queued = Vector2.ZERO
				_move_focus(dir)
				_joy_hold_steps += 1
			elif _joy_hold_steps >= 1 and (_swing_active or _step_rest_timer > 0.0):
				# OPTIMIZE finish (the hold-cadence fix): a
				# hold-REPEAT never retargets a flying or
				# just-landed drum - that retarget is what
				# blended the step train into one glide (the
				# journey spring never landed between the
				# poll's 0.24 s retargets). The repeat queues
				# instead, and the poll re-checks shortly.
				telemetry_decision = "step_queued"
				telemetry_decision_source = "poll"
				telemetry_decision_reason = "repeat_waits_for_landing"
				_joy_step_queued = dir
				next_cooldown = STEP_QUEUE_RECHECK_SEC
			else:
				telemetry_decision = "step"
				telemetry_decision_source = "move_focus"
				telemetry_decision_reason = "discrete_step_fired"
				_move_focus(dir)
				_joy_hold_steps += 1
		else:
			telemetry_decision = "suppressed"
			telemetry_decision_source = "poll"
			telemetry_decision_reason = "launch_wait_deaf"
		_joy_cooldown = next_cooldown
	# Scroll telemetry (observation only): the poll record -
	# one per rendered frame, at the product's own cadence,
	# with the raw axes exactly as the poll read them.
	if _scroll_telemetry_started and visible:
		var poll_fields: Dictionary = _telemetry_context()
		poll_fields["engine_frame"] = Engine.get_process_frames()
		poll_fields["frame_delta_ms"] = delta * 1000.0
		poll_fields["joy_axis_x"] = ax
		poll_fields["joy_axis_y"] = ay
		poll_fields["dir_x"] = dir.x
		poll_fields["dir_y"] = dir.y
		poll_fields["deadzone_threshold"] = 0.55
		poll_fields["step_decision"] = telemetry_decision
		poll_fields["step_source"] = telemetry_decision_source
		poll_fields["step_reason"] = telemetry_decision_reason
		poll_fields["cooldown_before_s"] = telemetry_cooldown_before
		poll_fields["cooldown_at_poll_s"] = telemetry_cooldown_at_poll
		poll_fields["cooldown_after_s"] = _joy_cooldown
		poll_fields["repeat_cooldown_s"] = 0.24
		poll_fields["hold_steps_before_decision"] = telemetry_hold_steps_before_decision
		poll_fields["hold_steps_after"] = _joy_hold_steps
		poll_fields["roll_dir_before_poll"] = telemetry_roll_before_poll
		poll_fields["roll_dir_after_poll"] = _roll_dir
		poll_fields["deaf"] = deaf
		_telemetry_record("poll", poll_fields)
	var a_now: bool = Input.is_joy_button_pressed(0, JOY_BUTTON_A)
	if a_now and not _joy_prev_a and _focused != null and not deaf:
		_a_press()
	_joy_prev_a = a_now
	var b_now: bool = Input.is_joy_button_pressed(0, JOY_BUTTON_B)
	if not b_now:
		_joy_b_armed = true ## a witnessed released poll: B's wall BACK counts press edges from here on (the D-pad Right arming law, mirrored for its twin - see _joy_b_armed)
	if b_now and not _joy_prev_b and not deaf:
		if _mode == "detail":
			_detail.handle_escape()
		elif _submit_panel_up:
			hide_submit_panel() ## B is BACK on the submit panel - it never exits the tournament from behind the panel
		elif _submissions_panel_up:
			hide_submissions_panel() ## B is BACK on the submissions panel too
		elif _setup_panel_up:
			hide_setup_panel() ## B is BACK on the SETUP panel too
		elif _decl_up:
			hide_declaration() ## B is BACK on the declaration too (FIX158)
		elif _tournament and _mode == "wall" and debug_b_nc != "nobexit":
			_b_exit_tournament() ## B leaves the Tournament view for Table Select (GRADFIX4 item 4)
		elif _mode == "wall" and not _tournament and not _placard_up and _joy_b_armed \
				and debug_backstep_nc != "nobind":
			# BACKSTEP (Chris, 2026-11-07): B is BACK in the
			# library too - D-pad Right's twin, under the
			# same law: from a filter view the first step
			# home to the ALL wall, from ALL the exit. The
			# branch is armed like the D-pad's (a B held
			# from the game through the watchdog's relaunch
			# manufactures no edge that counts), and on the
			# SETUP placard B stays inert, as the D-pad is.
			if not _back_step_to_all():
				_handle_rail("exit")
	_joy_prev_b = b_now
	# Y: flip the focused card (GRADFIX6 item 1 - Chris's
	# ruling, 2026-10-31; Y's old More Info binding is
	# retired, the detail view lives on the pointer's card
	# click). Edge only, like A and B; the prev-state update
	# runs even while deaf, so a press held through the load
	# wait can't resurface as a phantom flip on the other
	# side. The mode/focus gating lives in
	# _info_focused_card.
	var y_now: bool = Input.is_joy_button_pressed(0, JOY_BUTTON_Y)
	if y_now and not _joy_prev_y and not deaf:
		_info_focused_card()
	_joy_prev_y = y_now
	# X: favorite the focused card (Chris's proposal,
	# 2026-10-25 - flagging a favorite must not cost a trip
	# into the detail view). Same discipline as Y: edge only,
	# the prev-state update runs even while deaf so a press
	# held through the load wait can't resurface as a phantom
	# toggle afterwards; the mode/focus gating lives in
	# _toggle_focused_favorite.
	var x_now: bool = Input.is_joy_button_pressed(0, JOY_BUTTON_X)
	if x_now and not _joy_prev_x and not deaf:
		_x_press() ## CHECKLIST: X's door - favourite in the library, the submissions panel in the Tournament Room
	_joy_prev_x = x_now
	# START (the pad's MENU button): FIX187's board door -
	# cycle the focused tournament challenge card through
	# its board faces (front -> full board -> front since
	# FIX188; the threestop NC restores the condensed
	# middle stop). Same discipline as Y and X: edge
	# only, the prev-state update runs even while deaf; the
	# gating (Tournament Room only, wall standing, a
	# challenge row focused, the noflip NC) lives in
	# cycle_card_board. In the library the button is inert.
	var start_now: bool = Input.is_joy_button_pressed(0, JOY_BUTTON_START)
	if start_now and not _joy_prev_start and not deaf:
		cycle_card_board()
	_joy_prev_start = start_now
	# Bumpers (LB/RB): the unified travel grammar's step
	# (GRADFIX14 item 3): wall focus = page travel, the
	# section slide (Chris's banked note, 2026-10-23; his
	# clarification, 2026-10-24: "my intention for bumpers
	# was for the entire section to shift left or right,
	# one page to other"); rail focus = one rail stop;
	# strip focus = one strip slot; tournament block = one
	# card column. One step per fresh press - edge only, no
	# held repeat - and the dispatch + gating (load wait,
	# placard, detail view) lives in _bumper_page.
	# The prev-state updates run even while gated, so a bumper
	# held through a gated stretch can't resurface as a phantom
	# edge on the other side.
	var lb_now: bool = Input.is_joy_button_pressed(0, JOY_BUTTON_LEFT_SHOULDER)
	var rb_now: bool = Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER)
	if lb_now and not _joy_prev_lb:
		_bumper_page(-1)
	elif rb_now and not _joy_prev_rb:
		_bumper_page(1)
	_joy_prev_lb = lb_now
	_joy_prev_rb = rb_now
	# Triggers (LT/RT): the focused zone's anchors
	# (GRADFIX10 item 4 - Chris: "the bumpers move left/right
	# one slot. I'm thinking triggers should cycle between
	# left middle right of the entire board"; GRADFIX14
	# item 3 extends the hop to every zone: wall columns,
	# rail stops, strip pickable slots, the tournament
	# block's own columns). An analog axis has no button
	# edge, so
	# the edge is manufactured: the trigger reads DOWN once
	# its value crosses TRIGGER_PRESS_THRESHOLD, a step fires
	# only on the up->down crossing, and it cannot fire again
	# until the value falls back below the threshold (release
	# re-arming - a held trigger never auto-repeats). The
	# prev-state updates run even while deaf, like the
	# bumpers', so a trigger held through the load wait can't
	# resurface as a phantom step afterwards. The landing
	# law lives in _trigger_anchor.
	var lt_down: bool = Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT) > TRIGGER_PRESS_THRESHOLD
	var rt_down: bool = Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > TRIGGER_PRESS_THRESHOLD
	if debug_input_nc != "notrig" and not deaf:
		if lt_down and not _joy_prev_lt:
			_trigger_anchor(-1)
		elif rt_down and not _joy_prev_rt:
			_trigger_anchor(1)
	_joy_prev_lt = lt_down
	_joy_prev_rt = rt_down
	var right_now: bool = Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT)
	if not right_now:
		_joy_right_armed = true ## a witnessed released poll: fresh press edges count from here on
	if right_now and not _joy_prev_right and _joy_right_armed and not deaf:
		if _submit_panel_up:
			hide_submit_panel() ## on the submit panel D-pad Right is BACK - it never exits
		elif _submissions_panel_up:
			hide_submissions_panel() ## on the submissions panel D-pad Right is BACK too
		elif _setup_panel_up:
			hide_setup_panel() ## on the SETUP panel the BACK button goes back - it never exits
		elif _decl_up:
			hide_declaration() ## on the declaration D-pad Right is BACK too (FIX158)
		elif not _placard_up:
			# BACKSTEP: the press is BACK - from a filter
			# view its first step is home to the main
			# screen; the exit runs only when no step was
			# taken (the ALL wall, the detail view, the
			# Tournament Room - their chains untouched).
			if not _back_step_to_all():
				_handle_rail("exit")
	_joy_prev_right = right_now
	# GRADFIX17 telemetry: the whole _process as one segment
	# (see process_motion above) - the poll half's cost is
	# the difference, and a slow poll names itself here when
	# the motion half was cheap.
	var tel_proc_all_ms: float = float(Time.get_ticks_usec() - tel_proc_t0) / 1000.0
	if tel_proc_all_ms >= 10.0:
		_art_event("seg", {"seg": "process_all", "cost_ms": tel_proc_all_ms, "col": _grid_coord(_centre_index).x if _centre_index >= 0 else -1, "roll_dir": _roll_dir})


func _cycle_focus(step: int) -> void:
	if _focusables.is_empty():
		return
	var idx: int = _focusables.find(_focused)
	idx = (idx + step) % _focusables.size()
	_set_focused(_focusables[idx])


## The control rail's focus stops in their left-to-right build
## order (see _build_rail's defs). page_label builds too but is
## not pickable, so it is not a stop. Sideways travel along the
## rail walks THIS order and nothing else.
const RAIL_FOCUS_ORDER: Array[String] = [
	"filter:all", "filter:vr", "filter:favorites", "filter:recents", "filter:new",
	"sort", "tournament", "wovp_refresh", "desk", "exit",
] ## GRADFIX8 (item 6): no page_prev/page_next - the pager stops are removed (Chris's order); the readout between them was never a stop and stays a readout. GRADFIX11: filter:new joins the walk after filter:recents, matching its seat in _build_rail's defs (Chris's order).


func _is_rail_quad(q: ClickableQuad) -> bool:
	return q != null and _rail_quads.values().has(q)


func _is_strip_quad(q: ClickableQuad) -> bool:
	return q != null and _strip_quads.values().has(q)


## A quad's navigation country: 0 the wall, 1 the rail, 2 the
## strip. Sideways travel never crosses countries (the rail's
## law, extended to the strip when the letter-jump round gave
## the rail a second row). Vertically the ladder is strict:
## the grid steps DOWN to the rail and the strip steps UP to
## it - neither may step past the rail to the other, however
## the projection scores it (the strip's first build let a
## bottom-row DOWN land on a letter, skipping the rail the
## player's DOWN contract promises).
func _focus_country(q: ClickableQuad) -> int:
	if _is_rail_quad(q):
		return 1
	if _is_strip_quad(q):
		return 2
	return 0


## The order the strip's sideways walk visits its slots:
## the ONE list (_strip_slot_keys) - the same order the
## layout draws and the eye sees. The row CLAMPS at both
## ends (the rail's law, kept): a step past either end
## leaves focus where it stands, so every pickable slot is
## reachable by holding one direction from wherever the
## strip is entered. The NC value "striporder" permutes
## this to the pre-fix fiction ("#" first, THE last - the
## order the walk believed before the strip-order fix) so
## the letters smoke's full-strip-walk legs fail by name.
func _strip_walk_order() -> Array:
	if debug_focus_nc == "striporder":
		var perm: Array = ["#"]
		for i: int in range(26):
			perm.append(String.chr(65 + i))
		perm.append("THE")
		return perm
	var out: Array = []
	out.assign(_strip_slot_keys())
	return out


## The next focus stop along the focused quad's own row - the
## rail in RAIL_FOCUS_ORDER, the strip in its layout order -
## skipping stops that are not focusable right now (the
## strip's greyed letters among them). Null at the row's end -
## focus stays put there.
func _rail_focus_neighbour(step: int) -> ClickableQuad:
	if _focused == null:
		return null
	var quads: Dictionary = _rail_quads
	var order: Array = []
	order.assign(RAIL_FOCUS_ORDER)
	if _is_strip_quad(_focused):
		quads = _strip_quads
		order = _strip_walk_order()
	var idx: int = -1
	for i: int in range(order.size()):
		var cand: ClickableQuad = quads.get(str(order[i])) as ClickableQuad
		if cand != null and cand == _focused:
			idx = i
			break
	if idx < 0:
		return null
	var j: int = idx + step
	while j >= 0 and j < order.size():
		var q: ClickableQuad = quads.get(str(order[j])) as ClickableQuad
		if q != null and q.pick_enabled and _focusables.has(q):
			return q
		j += step
	return null


## The trap NC (GRADFIX3 item 3): PVLDS_TOURN_NC=trap
## restores the shipped descent - DOWN from the bottom of a
## column falls through to the screen-projection walk
## instead of taking the deterministic descent edge. Its
## scope is stated plainly: on this box's mono desk camera
## the shipped projection still lands on the bar, so the
## tournament smoke's descent legs pass under the NC too -
## the trap is a headset-camera condition (the walk scored
## through the XR camera's unprojection) that no mono
## camera here reproduces. What the NC restores is the
## DEPENDENCE; the fix removes it, which is the strongest
## statement the evidence supports. Empty in every real
## run.
func _descent_legacy() -> bool:
	return OS.get_environment("PVLDS_TOURN_NC") == "trap"


## The oldseat NC (PVLDS_TOURN_NC=oldseat): the pre-GRADFIX2
## Tournament behaviour's surviving half - the focus walk in
## the Tournament Room used projection scoring instead of
## the drum's grid step. (Its other half - the old standing
## board borrowing the slot right of the centred challenge,
## hiding its card - died with that board in GRADFIX6 and
## stays dead: GRADFIX7's standing boards seat in their own
## pair slots by the layout law, and the tournament smoke's
## no-borrow legs guard those seats.) Empty in every real
## run.
func _tournament_legacy() -> bool:
	return OS.get_environment("PVLDS_TOURN_NC") == "oldseat"


## The descent to the bar (GRADFIX3 item 3): DOWN from the
## bottom of a card column lands on the desk bar - the rail
## stop nearest the card in CAMERA SPACE (the camera's own
## sideways axis), a projection-free measure that holds for
## the headset's camera exactly as for the desk's: which
## stop is "under where you are" is a fact about the room,
## not about a viewport. The bar is always reachable from
## the cards by this edge, in every view that has cards -
## the exit legs judge it from every tournament challenge.
func _descend_to_bar() -> void:
	var cam: Camera3D = _active_camera()
	var from_x: float = 0.0
	if cam != null and _focused != null:
		from_x = (cam.global_transform.affine_inverse() * _focused.global_position).x
	var best: ClickableQuad = null
	var best_d: float = INF
	for key: String in RAIL_FOCUS_ORDER:
		var q: ClickableQuad = _rail_quads.get(key) as ClickableQuad
		if q == null or not q.pick_enabled or not _focusables.has(q):
			continue
		var d: float = 0.0
		if cam != null:
			d = absf((cam.global_transform.affine_inverse() * q.global_position).x - from_x)
		if best == null or d < best_d - 0.001:
			best_d = d
			best = q
	if best != null:
		_set_focused(best)


## The panel standing in a column whose band is nearest a
## preferred band, or -1 when the column holds no panel
## (the trigger anchors' landing shape, shared): at a
## partial column the nearest band takes the landing -
## never a neighbouring column.
func _panel_in_column(col: int, pref_band: int) -> int:
	var best: int = -1
	var best_d: int = 999999
	for i: int in range(_panels.size()):
		var c: Vector2i = _grid_coord(i)
		if c.x != col:
			continue
		var d: int = absi(c.y - pref_band)
		if d < best_d:
			best_d = d
			best = i
	return best


## THE VERTICAL WALL LAW (GRADFIX13 item 4 - the mirror of
## the browsing half of the focus law "picks move the wall,
## never the focus", which INTENT (2026-11-09) narrowed to
## browsing and strip presses): a purely vertical focus
## change between the rail
## and the card rows - either direction - NEVER changes the
## drum's seated column. Chris's field report: "when down
## in filter bar, and you bump straight up to table rows,
## it advances the wall one slot to right."
##
## The convicted mechanism: the DESCENT (rows -> rail) has
## been a deterministic graph edge since GRADFIX3
## (_descend_to_bar), but the ASCENT (rail -> rows) had no
## edge of its own - UP from a rail stop fell through to
## the screen-projection walk at the bottom of _move_focus,
## which scores every focusable by its unprojected screen
## position. The rail's stops are spread ~80 degrees of
## azimuth at their near seat while the wall's columns
## pitch 13.5 degrees on the far drum, so a stop's screen
## projection commonly sits under the card one column off
## the seated centre (a stop right of screen centre scores
## the centre+1 column's bottom card best). Focus landed
## there, and _follow_centre - doing exactly its job -
## re-seated the drum on the focused card's column: the
## wall advanced one slot right, on a press that asked
## only to go up. The descent never did this because it
## never passes through the projection walk; the ascent
## was asymmetric with it.
##
## THE ASCENT LANDING RULE (deterministic, projection-
## free, the descent's mirror): UP from any rail stop
## lands on the CENTRE column's card on the centre band -
## the column is the drum's seated centre column (the
## column of _centre_index, the centre the bookkeeping
## committed, even mid-swing) and the band is that centre
## card's own band. There is no remembered "last band":
## the row landed on is the band the wall currently
## declares as its centre, which is the band focus stood
## on when it descended (focus moves the centre), and a
## strip -> rail -> rows climb after other browsing lands
## on the standing centre's band for the same reason. At a
## shelf edge, where the centre column stands PARTIAL and
## holds no card on the centre band, the landing is that
## column's card nearest the centre band (_panel_in_
## column) - the column never yields to a neighbour.
## Because the landing IS the centre card (or its partial-
## column stand-in in the same column), _follow_centre
## finds the centre already standing where focus landed:
## the drum does not move, in either dial position, at
## any pacing. The NC value "oldascent" skips this edge
## and restores the projection ascent for the harness.
func _ascend_to_rows() -> void:
	if _panels.is_empty() or _centre_index < 0 or _centre_index >= _panels.size():
		return
	var centre_coord: Vector2i = _grid_coord(_centre_index)
	var idx: int = _panel_in_column(centre_coord.x, centre_coord.y)
	if idx >= 0:
		_set_focused(_panels[idx])


## A sideways step in the Tournament Room (GRADFIX7 item
## 2): land on the NEAREST CARD COLUMN in that direction -
## board columns are skipped, the ends clamp (no card that
## way = stay). Within the nearest card column, the same
## band wins; an unpaired column's lone card takes the step
## from either band.
func _tourn_side_step(pidx: int, step: int) -> int:
	var cur: Vector2i = _grid_coord(pidx)
	var best_col: int = -1
	for i: int in range(_visible_games.size()):
		var c: Vector2i = _grid_coord(i)
		if step > 0 and c.x <= cur.x:
			continue
		if step < 0 and c.x >= cur.x:
			continue
		if best_col < 0 or absi(c.x - cur.x) < absi(best_col - cur.x):
			best_col = c.x
	if best_col < 0:
		return pidx
	var best: int = pidx
	var best_band_dist: int = 1 << 30
	for i2: int in range(_visible_games.size()):
		var c2: Vector2i = _grid_coord(i2)
		if c2.x != best_col:
			continue
		var bd: int = absi(c2.y - cur.y)
		if bd < best_band_dist:
			best_band_dist = bd
			best = i2
	return best


## SUBMITNAV: the submit panel's own focus graph. While
## the panel stands, _move_focus routes here (see its head
## for the conviction). The panel's whole geography is two
## rows - the shot strip over the SEND/BACK action row -
## so the edges are the geography: sideways walks a row
## (the strip by its order, clamped at its ends; the
## action row swaps its two stops), DOWN from any shot is
## the one-step road to SEND, UP from the action row
## returns to the SELECTED shot's thumb (focus is the
## selection, so the selected thumb is the one whose shot
## stands large), and the remaining directions stay put.
## Drawn focus == real focus holds by construction: every
## landing goes through _set_focused.
func _submit_move_focus(dir: Vector2) -> void:
	var horizontal: bool = absf(dir.x) > 0.5
	var ti: int = _submit_thumb_quads.find(_focused)
	if ti >= 0:
		if horizontal:
			var nt: int = clampi(ti + (1 if dir.x > 0.0 else -1), 0, _submit_thumb_quads.size() - 1)
			if nt != ti:
				_set_focused(_submit_thumb_quads[nt])
		elif dir.y > 0.5:
			if _submit_send_btn != null:
				_set_focused(_submit_send_btn)
		return
	if _focused == _submit_send_btn or _focused == _submit_back_btn:
		if horizontal:
			var other: ClickableQuad = _submit_back_btn if _focused == _submit_send_btn else _submit_send_btn
			if other != null:
				_set_focused(other)
		elif dir.y < -0.5:
			for tq: ClickableQuad in _submit_thumb_quads:
				if tq.payload == _submit_selected_path:
					_set_focused(tq)
					return
			if not _submit_thumb_quads.is_empty():
				_set_focused(_submit_thumb_quads[0])


## FIX164: the SETUP panel's focus graph (the SUBMITNAV
## cure, mirrored): the panel is a ladder of rows in
## layout order -
##   [SCAN | DOWNLOAD]  [PASTE | TEST]  [STARS | MOTION]
##   [IPDB | BACK]      [WATCHER]       [ARROWS]
##   [VRSTICKS | STAY IN VR]
## (FIX166: the last row is a pair - STAY IN VR paired
## with VR STICKS under the panel's no-eighth-row law, so
## the ladder's rows no longer sort pairs-over-fulls; the
## law below is stated per ROW, not per kind.)
## LEFT/RIGHT inside a pair swaps partners; on a full-width
## row it stays (no wrap, no jump). DOWN/UP move one row:
## pair -> pair keeps the side; pair -> full-width lands
## on the rung; full-width -> pair lands on the REMEMBERED
## side (_setup_last_side, tracked in _set_focused, seeded
## LEFT at panel open) - crossing between the pair block
## and the rungs, in either direction, returns you to the
## column you came from; full-width -> full-width walks
## the rungs. The ladder's ends stay. Rows are built from
## the panel's button vars in layout order, never screen
## positions, so the view can never enter the equation.
## Drawn focus == real focus holds by construction: every
## landing goes through _set_focused.
func _setup_move_focus(dir: Vector2) -> void:
	var rows: Array = [
		[_setup_panel_scan_btn, _setup_panel_dl_btn],
		[_setup_panel_wovp_paste_btn, _setup_panel_wovp_test_btn],
		[_setup_panel_stars_btn, _setup_panel_motion_btn],
		[_setup_panel_ipdb_btn, _setup_panel_back_btn],
		[_setup_panel_watcher_btn],
		[_setup_panel_arrows_btn],
		[_setup_panel_vrsticks_btn, _setup_panel_hold_btn],
	]
	var horizontal: bool = absf(dir.x) > 0.5
	# Locate the standing focus: its row, and its side when
	# the row is a pair.
	var row: int = -1
	var side: int = -1
	for r: int in range(rows.size()):
		var seats: Array = rows[r] as Array
		for s: int in range(seats.size()):
			if seats[s] != null and seats[s] == _focused:
				row = r
				side = s
	if row < 0:
		return ## focus stands outside the ladder (cannot happen while the panel owns the room); stay
	if horizontal:
		var seats: Array = rows[row] as Array
		if seats.size() == 2 and side >= 0:
			var partner: ClickableQuad = seats[1 - side] as ClickableQuad
			if partner != null:
				_set_focused(partner)
		return
	var step: int = 0
	if dir.y > 0.5:
		step = 1 ## DOWN
	elif dir.y < -0.5:
		step = -1 ## UP
	if step == 0:
		return
	var target: int = row + step
	if target < 0 or target >= rows.size():
		return ## the ladder's ends stay
	var tseats: Array = rows[target] as Array
	var landing: ClickableQuad = null
	if tseats.size() == 2:
		# A pair row: the standing side when we stand on a
		# pair, the remembered side when we cross from a
		# rung (a rung's only seat records side 0, which is
		# not a side at all - the standing row's size is
		# what tells a pair from a rung). One rule for both
		# crossings: down into the bottom pair, up out of
		# the top rung alike.
		var use_side: int = side if (rows[row] as Array).size() == 2 else _setup_last_side
		landing = tseats[use_side] as ClickableQuad
	elif not tseats.is_empty():
		landing = tseats[0] as ClickableQuad
	if landing != null:
		_set_focused(landing)


## FIX164: the detail view's focus graph, derived at move
## time from the layout the view itself constructed - the
## standing clickables' local positions and sizes, the very
## numbers DetailView._rebuild assigns (no second map that
## can drift, and no camera: the projection walk's view
## dependence is what convicted it here). The law:
## - Stops are the pick-enabled clickables (the big art and
##   the info block are display surfaces, pick_enabled =
##   false - never landing targets, exactly as the walk
##   treated them). The seated first stop (the art, seated
##   by the _move_focus head's law) departs by the same law
##   from its own position and span.
## - LEFT/RIGHT: the candidate's centre must stand strictly
##   on that side AND its centre height must ride the
##   current stop's own vertical span - a visual row.
##   UP/DOWN: strictly above/below (the view's local +y is
##   up; the step's dir.y arrives screen-signed, so UP
##   seeks +y) AND the candidate's centre must ride the
##   current stop's horizontal span - a visual column. The
##   nearest centre wins; ties go to the earlier stop in
##   get_clickables() order. No candidate: stay.
## - A focus left naming a quad the view has since rebuilt
##   away (DetailView._rebuild recreates every quad on a
##   selection or a favourite toggle) is re-seated on the
##   view's first stop - the _move_focus head's own law -
##   and the step goes no further. Without this, the
##   play-once / make-default stops that a selection MAKES
##   APPEAR could never be reached by the pad at all.
func _detail_move_focus(dir: Vector2) -> void:
	if _detail == null:
		return
	var stops: Array[ClickableQuad] = _detail.get_clickables()
	if _focused == null or not is_instance_valid(_focused) or not stops.has(_focused):
		_refresh_focusables()
		if not _focusables.is_empty():
			_set_focused(_focusables[0])
		return
	var horizontal: bool = absf(dir.x) > 0.5
	var from_centre: Vector2 = Vector2(_focused.position.x, _focused.position.y)
	var from_size: Vector2 = _focused.quad_size()
	var best: ClickableQuad = null
	var best_dist: float = INF
	for q: ClickableQuad in stops:
		if q == _focused or not q.visible or not q.pick_enabled:
			continue
		var centre: Vector2 = Vector2(q.position.x, q.position.y)
		var delta: Vector2 = centre - from_centre
		if horizontal:
			if absf(delta.x) < 0.001 or signf(delta.x) != signf(dir.x):
				continue
			if centre.y < from_centre.y - from_size.y * 0.5 or centre.y > from_centre.y + from_size.y * 0.5:
				continue
		else:
			# The view's local +y is up; the step arrives
			# screen-signed (UP is dir.y < 0).
			if dir.y < 0.0:
				if delta.y < 0.001:
					continue
			elif delta.y > -0.001:
				continue
			if centre.x < from_centre.x - from_size.x * 0.5 or centre.x > from_centre.x + from_size.x * 0.5:
				continue
		var dist: float = delta.length()
		if dist < best_dist:
			best_dist = dist
			best = q
	if best != null:
		_set_focused(best)


func _move_focus(dir: Vector2) -> void:
	# FIX164: a rebuild behind the focus (the detail view
	# rebuilds every quad on a selection or a favourite
	# toggle) leaves _focused naming a freed quad and
	# _focusables holding its freed siblings - the head
	# below would re-seat the first of those corpses and
	# the stick would die on it. Refresh first, so the
	# re-seat lands on a standing quad; the null is local
	# to this call (the head re-seats before returning).
	# The test is is_instance_valid alone, never a null
	# comparison: a freed instance compares == null in
	# Godot 4, so a "!= null" guard reads the corpse as
	# absent and the refresh never runs - the exact trap
	# this block exists to disarm (convicted by the
	# detailnav smoke's post-selection legs).
	if not is_instance_valid(_focused):
		_refresh_focusables()
		_focused = null
	if _focusables.is_empty():
		return
	if _focused == null or not _focusables.has(_focused):
		_set_focused(_focusables[0])
		return
	# SUBMITNAV: while the submit panel stands, its focus
	# moves on the graph edges above, never the projection
	# walk at this function's foot. The walk convicted in
	# the field (Chris, 2026-11-08): the action row sits
	# 0.28 m under the shot row while the neighbour shot
	# sits 0.29 m across, so a DOWN step's projection score
	# (distance + 2x the sideways offset) prefers the
	# neighbour - and from the row's middle, the harness
	# reproduction showed, it prefers BACK, the one stop
	# that leaves the panel. The NC seam (PVLDS_SUBMITNAV_
	# NC=oldwalk) skips the edges so the submitnav smoke's
	# one-step legs fail by name.
	if _submit_panel_up and debug_submitnav_nc != "oldwalk":
		_submit_move_focus(dir)
		return
	# FIX164: while the SETUP panel stands, its focus moves
	# on the ladder edges above, never the projection walk -
	# the walk's scoring convicted on this panel in step 0
	# (a near diagonal beats the straight pair crossing:
	# IPDB -RIGHT-> WATCHER over BACK). The NC seam
	# (PVLDS_SETUPNAV_NC=oldwalk) skips the edges so the
	# panelnav smoke's crossing and ladder legs fail by
	# name.
	if _setup_panel_up and debug_setupnav_nc != "oldwalk":
		_setup_move_focus(dir)
		return
	# FIX164: the detail view moves on its layout graph the
	# same way - the census found it riding the walk with
	# 8+ stops, focus seating on the first stick step and
	# the walk's scoring carrying it from there (step 0's
	# probe: art -> row -> play -> back -> fav, by
	# projection, not geography). The NC seam
	# (PVLDS_DETAILNAV_NC=oldwalk) skips the graph so the
	# detailnav smoke's geography legs fail by name.
	if _mode == "detail" and debug_detailnav_nc != "oldwalk":
		_detail_move_focus(dir)
		return
	# The drum's own stepping (DOME5's navigation): while a
	# CARD holds focus, a sideways step moves one COLUMN along
	# the shelf and a vertical step moves one BAND - grid
	# steps on the index, not projection steps across a
	# curved wall (the projection walk below would score a
	# neighbour two columns away over the adjacent card at
	# the sphere's edge). DOWN from the bottom of a column
	# is the one exit, and since GRADFIX3 it is a graph edge
	# of its own (the descent to the bar, _descend_to_bar):
	# the shipped room let it fall through to the projection
	# walk - the focus graph's only view-dependent edge -
	# and in the headset that edge is the one that died
	# ("cant't exit tournie screen, cant get back down to
	# bar once up top", the user's field report); every
	# projection-independent step worked there, as here. The
	# centre follows focus (see _update_pop), so the drum
	# swings under every step.
	var pidx: int = _panels.find(_focused)
	if pidx >= 0 and _mode == "wall" and (not _tournament or not _tournament_legacy()):
		var coord: Vector2i = _grid_coord(pidx)
		if _tournament:
			# GRADFIX7 item 2: the pair grid's own stepping -
			# sideways lands on the nearest CARD column (board
			# columns skipped, ends clamp); vertical steps run
			# within the card's own column, and DOWN off a
			# column's bottom card is the descent to the bar,
			# exactly as in the library.
			if absf(dir.x) > 0.5:
				var tnidx: int = _tourn_side_step(pidx, 1 if dir.x > 0.0 else -1)
				if tnidx != pidx and tnidx < _panels.size():
					_set_focused(_panels[tnidx])
				return
			if absf(dir.y) > 0.5 and dir.y < 0.0:
				if coord.y > TOURN_BAND0:
					var up_idx: int = _raw_index(coord.x, coord.y - 1)
					if up_idx >= 0 and up_idx < _panels.size():
						_set_focused(_panels[up_idx])
				return
			if absf(dir.y) > 0.5 and dir.y > 0.0:
				if coord.y < TOURN_BAND0 + TOURN_BAND_COUNT - 1:
					var dn_idx: int = _raw_index(coord.x, coord.y + 1)
					if dn_idx >= 0 and dn_idx < _panels.size():
						_set_focused(_panels[dn_idx])
						return
				if not _descent_legacy():
					_descend_to_bar()
				return
		if absf(dir.x) > 0.5:
			var ncol: int = clampi(coord.x + (1 if dir.x > 0.0 else -1), 0, _columns - 1)
			var nidx: int = _index_at(ncol, coord.y)
			if nidx != pidx and nidx < _panels.size():
				_set_focused(_panels[nidx])
			return
		if absf(dir.y) > 0.5 and dir.y < 0.0 and coord.y > 0:
			_set_focused(_panels[_index_at(coord.x, coord.y - 1)])
			return
		if absf(dir.y) > 0.5 and dir.y > 0.0:
			var below: int = _index_at(coord.x, coord.y + 1) if coord.y < 2 else pidx
			if below != pidx:
				_set_focused(_panels[below])
				return
			if not _descent_legacy():
				# The bottom of the column: the descent
				# to the bar (GRADFIX3 item 3) - a graph
				# edge of its own (see _descend_to_bar),
				# not a fall through to the projection
				# walk below.
				_descend_to_bar()
				return
			# The trap NC (PVLDS_TOURN_NC=trap) restores
			# the shipped behaviour: the descent falls
			# through to the projection walk - the one
			# view-dependent edge in the focus graph,
			# and the one the field convicted ("cant't
			# exit tournie screen, cant get back down to
			# bar once up top").
	# The ascent to the rows (GRADFIX13 item 4): UP from a
	# rail stop is a graph edge of its own - the vertical
	# wall law's edge (see _ascend_to_rows) - never a fall
	# through to the projection walk below, whose scoring
	# lands one column off centre and drags the drum with
	# it. The strip's UP is a different edge (strip -> rail,
	# one rung only) and keeps the walk below, whose country
	# rules already bar it from reaching the grid.
	if absf(dir.y) > 0.5 and dir.y < 0.0 and _is_rail_quad(_focused) and _mode == "wall" \
			and debug_gf13_nc != "oldascent":
		_ascend_to_rows()
		return
	# The rail is its own navigation country (Chris's field
	# report, 2026-10-24): a sideways step along the control rail
	# used to be scored against every quad in the room, and the
	# nearest "sideways" quad was as often a bottom-row card as
	# the next placard - filter, up to a title, next filter, up
	# to a title. Sideways travel with the rail focused walks
	# the rail's own order; the card grid is entered from the
	# rail only by stepping UP, and DOWN from the grid's bottom
	# row returns to the rail. A sideways step anywhere else
	# never lands on the rail either.
	var horizontal: bool = absf(dir.x) > 0.5
	if horizontal and (_is_rail_quad(_focused) or _is_strip_quad(_focused)):
		var step: int = 1 if dir.x > 0.0 else -1
		var nq: ClickableQuad = _rail_focus_neighbour(step)
		if nq != null:
			_set_focused(nq)
		return
	var cam: Camera3D = _active_camera()
	if cam == null:
		return
	var from: Vector2 = cam.unproject_position(_focused.global_position)
	var focused_country: int = _focus_country(_focused)
	var best: ClickableQuad = null
	var best_score: float = INF
	for q: ClickableQuad in _focusables:
		if q == _focused or not q.pick_enabled:
			continue
		if horizontal and _focus_country(q) != focused_country:
			continue ## a sideways step never crosses between wall, rail and strip
		if not horizontal and focused_country == 0 and dir.y > 0.5 and _focus_country(q) == 2:
			continue ## the grid steps DOWN to the rail, never past it to the strip (the rail's entry law, one row further)
		if not horizontal and focused_country == 2 and dir.y < -0.5 and _focus_country(q) == 0:
			continue ## the strip steps UP to the rail, never past it to the grid
		var p: Vector2 = cam.unproject_position(q.global_position)
		var delta_v: Vector2 = p - from
		if delta_v.length() < 4.0:
			continue
		if delta_v.dot(dir) <= 2.0:
			continue
		var perp: Vector2 = Vector2(-dir.y, dir.x)
		var score: float = delta_v.length() + absf(delta_v.dot(perp)) * 2.0
		if score < best_score:
			best_score = score
			best = q
	if best != null:
		_set_focused(best)
