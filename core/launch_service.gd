class_name LaunchService
extends RefCounted

## The hand-off choreographer (design section 3). UI-independent: the
## faces ask for a launch or an exit; this class does the contract,
## the state, the spawns, and nothing else.
##
## Choreography:
##   boot        checkin() - arm the contract, stamp the launcher's
##               identity, make sure a watchdog is on duty.
##   Play        perform_launch() - persist state, write the session
##               contract (state "loading"), ensure the watchdog,
##               spawn VPX THROUGH the watchdog binary's
##               supervised spawn mode (FIX143: VPX must run with
##               its own folder as its working directory - Godot's
##               OS.create_process cannot set a child's, and the
##               inherited one is FIX142's rank-1 suspect for
##               script-started B2S dying under our launches;
##               FIX148: the helper's birth itself is plain -
##               no detach flags, SDL variable scrubbed).
##               The launcher then STAYS RESIDENT
##               in the room while the table loads (M2 fix round: the
##               instant-exit choreography left the player staring
##               at a desktop/void for VPX's whole ~20s load; the
##               competing launcher keeps its room up, and so do we).
##               The caller watches for the hand-off point and then
##               calls mark_live() and quits completely - absence
##               during PLAY is still the fix; only the load is
##               covered. If VPX dies during the load, the caller
##               calls fail_launch() and stays in the room.
##   Exit        disarm(reason) - the player who wants out stays
##               out; the watchdog reads armed=false and stands
##               down. Every caller names itself in the reason: a
##               silent disarm once dismissed whole sessions from
##               under a loading table, and the log line that finally
##               caught it could only say "player Exit".
##
## The watchdog is a separate tiny native process (watchdog/ in the
## repo). It is located beside the launcher executable first, then via
## the PVLDS_WATCHDOG_PATH environment override, then in the repo's
## watchdog/build/ for editor runs.

## RENAMES (1.1.1): the shipped watchdog carries the product
## name now - LaunchPinWatchdog.exe beside LaunchPin.exe. The
## dev-tree fallback in resolve_watchdog_path() still accepts
## the old build name inside watchdog/build/ (the Go build's
## output name is internal and unchanged).
const WATCHDOG_EXE_BASE: String = "LaunchPinWatchdog"
const WATCHDOG_DEV_EXE_BASE: String = "pvlds_watchdog"
const WATCHDOG_LOCK_NAME: String = "pvlds_watchdog.lock"
## FIX143: the watchdog binary's one-shot spawn mode word
## (watchdog/spawn_mode.go) - argv[1] where a normal run
## carries the contract path.
const SPAWN_MODE_ARG: String = "pvlds-spawn"


static func watchdog_lock_path_absolute() -> String:
	return WatchdogContract.contract_dir_absolute().path_join(WATCHDOG_LOCK_NAME)


static func launcher_path() -> String:
	return OS.get_executable_path()


static func launcher_args() -> Array[String]:
	var args: Array[String] = []
	if OS.has_feature("editor"):
		# Editor runs: relaunching reopens the project in the editor.
		# (The real hand-off is exercised by the exported build, whose
		# executable path needs no arguments at all.)
		args.append("--path")
		args.append(ProjectSettings.globalize_path("res://"))
	return args


static func resolve_watchdog_path() -> String:
	if OS.has_environment("PVLDS_WATCHDOG_PATH"):
		var env_path: String = OS.get_environment("PVLDS_WATCHDOG_PATH")
		if env_path != "" and FileAccess.file_exists(env_path):
			return env_path
	# Suffix order is platform-first: on Linux the Windows .exe also
	# sits in watchdog/build, and exec'ing it "succeeds" as a shell
	# script that dies on the MZ header (seen in the M2 boot smoke).
	# (Built with appends, not a ternary of literals - the ternary's
	# untyped Array cannot land in an Array[String].)
	var suffixes: Array[String] = []
	if OS.has_feature("windows"):
		suffixes.append(".exe")
		suffixes.append("")
	else:
		suffixes.append("")
		suffixes.append(".exe")
	var beside_dir: String = OS.get_executable_path().get_base_dir()
	for suffix: String in suffixes:
		var beside: String = beside_dir.path_join(WATCHDOG_EXE_BASE + suffix)
		if FileAccess.file_exists(beside):
			return beside
	var dev_dir: String = ProjectSettings.globalize_path("res://watchdog/build")
	# The dev tree holds the Go build under its own name (and
	# a staged copy under the shipped name, when one exists):
	# try the shipped name first, then the build's.
	for base: String in [WATCHDOG_EXE_BASE, WATCHDOG_DEV_EXE_BASE]:
		for suffix: String in suffixes:
			var dev: String = dev_dir.path_join(base + suffix)
			if FileAccess.file_exists(dev):
				return dev
	return ""


## FIX184: the lock file's pid, parsed — and NOTHING
## judged from it. The old is_watchdog_running()
## trusted a live pid as proof of a watchdog; the
## lock is removed only on a clean return, so a
## crash/kill/shutdown leftover whose pid Windows
## later recycled onto any other process read as
## "running" and suppressed the watchdog for a
## whole run. GDScript has no process-image API, so
## the launcher cannot apply the law (alive AND the
## image is the watchdog's exe) itself — the
## watchdog applies it at its own start
## (watchdog/lock_logic.go), and ensure_watchdog
## below defers to that judgement. This probe
## remains for the harness: 0 = no lock file, or
## nothing parsable in it.
static func watchdog_lock_pid() -> int:
	var lock_abs: String = LaunchService.watchdog_lock_path_absolute()
	if not FileAccess.file_exists(lock_abs):
		return 0
	return maxi(0, FileAccess.get_file_as_string(lock_abs).strip_edges().to_int())


func spawn_watchdog() -> int:
	var exe: String = LaunchService.resolve_watchdog_path()
	if exe == "":
		push_warning("PVLDS: watchdog executable not found; hand-off return will not be watched.")
		return -1
	var args: Array[String] = [WatchdogContract.contract_path_absolute()]
	return OS.create_process(exe, args)


## FIX143: the working directory a game spawn must carry -
## the VPX exe's own folder, the directory a plain VPX launch
## runs from. Pure; the fix143 smoke asserts the spawned
## child observes exactly this directory.
static func game_working_dir(exe_path: String) -> String:
	return exe_path.get_base_dir()


## The pid file the FIX143 spawn helper writes the game's
## pid into (beside the contract; the helper is told the path
## on its command line). Deleted before every spawn and read
## once - it is a per-launch fact, never a standing record.
const SPAWN_PID_FILE_NAME: String = "pvlds_spawn_pid.txt"
## How long perform_launch waits for the helper to report
## the game's pid. A healthy start reports in well under a
## second; the bound exists so a wedged helper fails the
## launch in words instead of hanging the Play press.
const SPAWN_REPORT_TIMEOUT_MSEC: int = 10000


static func spawn_pid_path_absolute() -> String:
	return WatchdogContract.contract_dir_absolute().path_join(SPAWN_PID_FILE_NAME)


## FIX143: spawn the game so it runs with game_working_dir()
## as its working directory. The spawn is assisted by the
## watchdog binary's spawn mode (watchdog/spawn_mode.go):
## its supervised start leaf starts VPX inside the VPX
## folder - and the helper then SUPERVISES, living exactly
## as long as the game does.
##
## Why the supervision: Main's load wait judges the load by
## OS.is_process_running on the pid perform_launch returns,
## and Godot's is_process_running only believes the
## launcher's OWN children - a live foreign pid reads dead
## (bench-convicted in this round: a spawn-and-exit helper
## left the load wait calling a live VPX dead inside its
## grace). So this returns TWO pids:
##   pid       the helper's - a true child of the launcher,
##             alive exactly while the game is. Main's load
##             wait reads it, as it read the game's before.
##   game_pid  the game's own, reported by the helper
##             through the pid file and polled for here (a
##             healthy start reports in well under a second).
##             perform_launch writes it into the contract,
##             where the resident watchdog's duties aim.
## A helper that dies without reporting, or never reports,
## fails the launch with the reason - like the old pid<0.
##
## Fallbacks, both loud: no watchdog exe resolves -> the
## plain OS.create_process spawn (the pre-FIX143 shape, cwd
## inherited; both pids the game's) with a warning, so a
## missing helper degrades to yesterday's behaviour instead
## of a dead Play button.
##
## NC seam: PVLDS_FIX143_NC=inherited forces the plain spawn
## (the pre-fix shape); the fix143 smoke's cwd leg must fail
## by name under it.
##
## FIX148: the helper's side of the spawn is now the plain
## recipe on every axis (watchdog/spawn_mode.go): no detach
## flags, and the game's environment scrubbed of the SDL
## variable the launcher sets for itself. The FIX145 diag
## seams are gone - nothing on either side consults
## pvlds_diag.txt any more, and this helper road is the one
## and only product spawn shape (the fix148 smoke pins it,
## diag file present and hostile included).
static func spawn_game(plan: LaunchPlan) -> Dictionary:
	if OS.get_environment("PVLDS_FIX143_NC") == "inherited":
		var nc_pid: int = OS.create_process(plan.exe_path, plan.args)
		if nc_pid < 0:
			return {"pid": -1, "game_pid": -1, "error": "the spawn returned no pid"}
		return {"pid": nc_pid, "game_pid": nc_pid, "error": ""}
	var helper: String = LaunchService.resolve_watchdog_path()
	if helper == "":
		push_warning("PVLDS: watchdog executable not found; spawning VPX without the working-directory fix (FIX143).")
		var plain_pid: int = OS.create_process(plan.exe_path, plan.args)
		if plain_pid < 0:
			return {"pid": -1, "game_pid": -1, "error": "the spawn returned no pid"}
		return {"pid": plain_pid, "game_pid": plain_pid, "error": ""}
	var pid_path: String = LaunchService.spawn_pid_path_absolute()
	if FileAccess.file_exists(pid_path):
		DirAccess.remove_absolute(pid_path)
	var shim_args: Array[String] = [SPAWN_MODE_ARG, LaunchService.game_working_dir(plan.exe_path), pid_path, plan.exe_path]
	shim_args.append_array(plan.args)
	var shim_pid: int = OS.create_process(helper, shim_args)
	if shim_pid < 0:
		return {"pid": -1, "game_pid": -1, "error": "the spawn helper could not be started"}
	var waited: int = 0
	while waited < SPAWN_REPORT_TIMEOUT_MSEC:
		if FileAccess.file_exists(pid_path):
			var game_pid: int = FileAccess.get_file_as_string(pid_path).strip_edges().to_int()
			if game_pid > 0:
				DirAccess.remove_absolute(pid_path)
				return {"pid": shim_pid, "game_pid": game_pid, "error": ""}
		if not OS.is_process_running(shim_pid):
			return {"pid": -1, "game_pid": -1, "error": "the spawn helper exited without starting the game"}
		OS.delay_msec(25)
		waited += 25
	OS.kill(shim_pid)
	return {"pid": -1, "game_pid": -1, "error": "the spawn helper never reported the game's pid"}


## Make sure a watchdog is on duty; returns true when a spawn
## was made (the spawn itself then proves the duty — see
## below). FIX184: this used to skip the spawn whenever the
## lock named a live pid. That judgement is no longer the
## launcher's to make: GDScript cannot read the pid's
## process image, and a live pid alone proves nothing (a
## stale lock's recycled pid suppressed the watchdog for a
## whole run). So every ensure spawns, and the spawned
## watchdog judges the lock with the image evidence only
## it can see: a genuine watchdog on duty -> the spawn
## stands down at its own lock check, having written
## nothing and started no duty (no twin can persist); a
## dead, absent or stranger-held lock -> the spawn takes
## the watch (a live watchdog is never displaced: its
## image always matches its own exe). The cost is one
## short-lived spawn per ensure whose stand-down line
## lands in the watchdog log — the receipt that the
## check ran.
func ensure_watchdog() -> bool:
	return spawn_watchdog() > 0


## Boot duty. A launcher boot is a fresh intent to play, so the
## contract is (re)armed - Exit is the only disarm, and it quits the
## app in the same breath; the next manual boot re-arms. A boot that
## finds a live session in the contract is the watchdog's relaunch:
## the session is consumed (state restore reads StateStore, not the
## contract), the watch goes back to idle.
func checkin(config: PvldsConfig) -> WatchdogContract:
	var c: WatchdogContract = WatchdogContract.load_from_disk()
	c.armed = true
	c.disarm_reason = "" ## a fresh arm buries the last dismissal's reason
	c.focus_herding = config.focus_herding
	# FIX117: mirror the focus actuation controls the same way.
	c.focus_actuation_rung = config.focus_actuation_rung
	c.focus_actuation_probe = config.focus_actuation_probe
	# PINEMHI2 (Part B): mirror the watcher-management toggle +
	# the resolved folder for the watchdog. The watchdog-owned
	# pid/state are NOT touched here - they loaded from disk
	# with the contract and save back out as they were.
	c.pinemhi_manage = config.pinemhi_manage_watcher if config != null else false
	c.pinemhi_folder = PinemhiScores.resolve_folder(config) if config != null else ""
	# HOLD-EXIT: mirror the hold toggle the same way, and bury
	# the last session's fired stamp - a fresh arm starts clean.
	c.hold_exit_enabled = config.hold_exit_enabled if config != null else true
	c.hold_exit_fired_unix = 0
	# FIX166: mirror the stay-in-VR toggle the same way, and
	# bury the last session's return stamp - a fresh arm
	# starts clean (the return_signalled_unix exception: the
	# watchdog owns the stamp; an arm clears it).
	c.hold_resident = config.hold_resident if config != null else false
	c.return_signalled_unix = 0
	c.launcher_path = LaunchService.launcher_path()
	c.launcher_args = LaunchService.launcher_args()
	c.launcher_pid = OS.get_process_id()
	c.last_checkin_unix = int(Time.get_unix_time_from_system())
	if c.session_state == "loading" or c.session_state == "live" or c.session_state == "failed":
		c.session_state = "returned"
	c.game_pid = 0
	c.game_window_seen_unix = 0
	c.runtime_seen_unix = 0
	# FIX155: a boot consumes whatever session stood in
	# the contract - the consumed session's name feed
	# goes with it (a boot never inherits a table name).
	c.game_table_path = ""
	# FIX180: the same for the bridge card's art feed -
	# a boot never inherits a table's art either.
	c.game_card_art_path = ""
	c.save_to_disk()
	ensure_watchdog()
	return c


## FIX180: the bridge card's image file - ONE file beside
## the contract, overwritten by every launch that has art.
## The bridge (a native process) names it through the
## contract, so the field that names it must carry the
## ABSOLUTE path; the save below goes through the user://
## spelling of the same file.
const BRIDGE_CARD_FILE_NAME: String = "pvlds_bridge_card.png"

## FIX181: the bridge card's preparation scale, against
## the wall face's own size (RoomView.CARD_FACE_PX,
## 496x864): the bridge copy is prepared at 2x in each
## dimension (992x1728), the card being ~1.9x the wall
## card's size at half the viewing distance.
const BRIDGE_CARD_FACE_SCALE: int = 2


static func bridge_card_path_absolute() -> String:
	return WatchdogContract.contract_dir_absolute().path_join(BRIDGE_CARD_FILE_NAME)


## FIX180: the launched game's bridge-card art, as an
## absolute path for the contract's game_card_art_path -
## or "" when the game has no art to show.
##
## Why a write-out (the brief's road (c)): the prepared
## face - TextureFactory.prepare_face_image's cover-crop
## - exists only in memory (the room's pump holds it
## for its texture upload; no file anywhere keeps it),
## and the cached files that DO exist are the wrong
## shape for a contract the bridge reads: the
## author-shot cache serves only shot-faced games,
## and a side image can be WebP (outside the bridge's
## PNG/JPG/BMP decode set), multi-megapixel, or
## landscape. So the face is resolved through the ONE
## resolver the wall itself uses - GameEntry.face_path()
## (the author shot first, then the standing chain,
## with the pair backglass's ON-half mapping) - loaded,
## run through the ONE preparation the wall faces get
## (prepare_face_image), and saved as a PNG beside the
## contract. The bridge card then wears exactly the
## portrait the wall card wears, in a format it always
## decodes.
##
## FIX181: the bridge copy is prepared at its OWN size
## - BRIDGE_CARD_FACE_SCALE x the wall face's (992x1728)
## - because the bridge card stands ~1.9x the wall card
## in each dimension at half the distance, and the
## wall's 496x864 read low-res on it (Chris, field).
## The wall faces are untouched - they keep CARD_FACE_PX
## and the same preparation.
##
## FIX183: the native cap FIX181 rode along is GONE.
## The author shots are small (Earthshaker's best is
## 562x1000, others 340x626), so the capped prep handed
## the bridge a small picture and the GPU stretched it
## over the 1.2x2.09 m card - still low-res in the
## field. The preparation is now the standing one:
## prepare_face_image cover-crops and Lanczos-resizes
## to exactly 992x1728, upscaling a smaller source in
## the prep instead of leaving the stretch to the GPU.
## When art exists, the written PNG is always exactly
## 992x1728.
##
## Every failure answers "" (the plain dark card):
## art is a dressing on the launch, never a reason for
## one to fail. A game with no art also answers "" -
## and since the field then names nothing, a previous
## launch's file standing beside the contract is never
## referenced and can never show.
static func bridge_card_art_for(game: GameEntry) -> String:
	if game == null:
		return ""
	var face: String = game.face_path()
	if face == "":
		return ""
	var img: Image = Image.new()
	if img.load(face) != OK or img.is_empty():
		return ""
	var prepared: Image = TextureFactory.prepare_face_image(img, RoomView.CARD_FACE_PX * BRIDGE_CARD_FACE_SCALE)
	if prepared == null or prepared.is_empty():
		return ""
	if prepared.save_png("user://".path_join(BRIDGE_CARD_FILE_NAME)) != OK:
		return ""
	return LaunchService.bridge_card_path_absolute()


## Play. On success (result["ok"]) VPX is spawned and loading; the
## session is in the "loading" state and the launcher stays resident
## until the hand-off (mark_live) or the failure (fail_launch).
## (FIX152's cold spawn - the contract as a launch order the
## watchdog fired after the launcher quit - was removed in
## FIX155: the direct spawn below is the only road again, and
## the B2S name feed rides the arm as game_table_path.)
func perform_launch(config: PvldsConfig, state: StateStore, game: GameEntry, build: TableBuild) -> Dictionary:
	var plan: LaunchPlan = LaunchPlan.build_plan(config, game, build)
	if not plan.valid:
		return {"ok": false, "error": plan.error, "plan": plan}
	if not FileAccess.file_exists(plan.exe_path):
		return {"ok": false, "error": "VPX executable not found: %s" % plan.exe_path, "plan": plan}
	# State first: if anything below fails, the player still lands
	# back at the table they tried to play.
	state.touch_recent(game.game_id)
	state.set_last_played(game.game_id, build.file_path)
	state.save_to_disk()
	# The session contract, written BEFORE the spawn: if VPX dies
	# instantly, the watchdog still knows a session existed.
	var c: WatchdogContract = WatchdogContract.load_from_disk()
	c.armed = true
	c.disarm_reason = ""
	c.focus_herding = config.focus_herding
	# FIX117: the actuation mirror, same as checkin.
	c.focus_actuation_rung = config.focus_actuation_rung
	c.focus_actuation_probe = config.focus_actuation_probe
	# PINEMHI2 (Part B): the same mirror as checkin (the
	# watchdog-owned pid/state ride through untouched).
	c.pinemhi_manage = config.pinemhi_manage_watcher
	c.pinemhi_folder = PinemhiScores.resolve_folder(config)
	# HOLD-EXIT: the same mirror + a clean fired stamp for the
	# new session (checkin above does the same at boot).
	c.hold_exit_enabled = config.hold_exit_enabled
	c.hold_exit_fired_unix = 0
	# FIX166: the same mirror + a clean return stamp for the
	# new session (checkin above does the same at boot).
	c.hold_resident = config.hold_resident
	c.return_signalled_unix = 0
	c.session_id += 1
	c.session_state = "loading"
	c.game_exe_path = plan.exe_path
	# FIX155: the B2S name feed rides every arm - the
	# launched table's path, from which the watchdog
	# derives the stem for its name window (the contract
	# is saved below, before the spawn, so the window is
	# up before VPX's script initialises).
	c.game_table_path = plan.table_path
	# FIX180: the bridge card's art feed rides the same
	# arm - the launched game's prepared face, written
	# out beside the contract by bridge_card_art_for
	# (below) BEFORE this save, hence before the spawn:
	# the watchdog's take-up tick reads it when it
	# requests the load stand, and its exit holds copy
	# it again (the session's game is the same at both
	# ends). "" when the game has no art - the card
	# then stands plain dark, as it always has.
	c.game_card_art_path = LaunchService.bridge_card_art_for(game)
	c.game_pid = 0
	c.game_window_seen_unix = 0
	c.runtime_seen_unix = 0
	c.game_started_unix = int(Time.get_unix_time_from_system())
	c.launcher_path = LaunchService.launcher_path()
	c.launcher_args = LaunchService.launcher_args()
	c.launcher_pid = OS.get_process_id()
	c.last_checkin_unix = int(Time.get_unix_time_from_system())
	c.save_to_disk()
	ensure_watchdog()
	# FIX143: the assisted spawn - VPX runs with its own
	# folder as its working directory (spawn_game above).
	# The contract takes the GAME's pid (the watchdog's
	# duties aim at it); the returned "pid" is the spawn
	# helper's - the child Main's load wait watches, alive
	# exactly while the game is.
	var spawned: Dictionary = LaunchService.spawn_game(plan)
	var pid: int = int(spawned.get("pid", -1))
	if pid < 0:
		c.session_state = "idle"
		c.save_to_disk()
		var why: String = str(spawned.get("error", ""))
		var err: String = "Could not start %s" % plan.exe_path
		if why != "":
			err += " (%s)" % why
		return {"ok": false, "error": err, "plan": plan}
	c.game_pid = int(spawned.get("game_pid", pid))
	c.save_to_disk()
	return {"ok": true, "error": "", "plan": plan, "pid": pid, "session_id": c.session_id}


## The hand-off point: the table is up and the launcher is about to
## exit. From here the watchdog's live rule owns the session - when
## VPX dies, it relaunches the launcher exactly once. (FIX149/150's
## hand-off gate rode this save with its release word until FIX155
## removed the gate; the save is the state change alone again.)
func mark_live() -> void:
	var c: WatchdogContract = WatchdogContract.load_from_disk()
	if c.session_state == "loading":
		c.session_state = "live"
		c.save_to_disk()


## VPX died while it was still loading and the launcher is resident
## to say so. Terminal for this session: the watchdog reads "failed"
## as inactive and never relaunches for it.
func fail_launch() -> void:
	var c: WatchdogContract = WatchdogContract.load_from_disk()
	if c.session_state == "loading":
		c.session_state = "failed"
		c.game_pid = 0
		c.save_to_disk()


## Exit to desktop: disarm, then the caller quits. The watchdog sees
## armed=false on its next poll and stands down for good. The caller
## names itself in `reason`; the name is printed here, written into
## the contract, and read back out by the watchdog's stand-down log
## line, so a dismissal always confesses who ordered it.
func disarm(reason: String) -> void:
	var c: WatchdogContract = WatchdogContract.load_from_disk()
	c.armed = false
	c.disarm_reason = reason
	c.session_state = "idle"
	c.game_pid = 0
	c.save_to_disk()
	print("PVLDS DISARM: ", reason)
