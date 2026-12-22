extends SceneTree

var OUT_DIR: String = OS.get_user_data_dir().path_join("live_verify")

var _stage: int = 0
var _frames: int = 0
var _fps_samples: Array[float] = []
var _main_inst: Node = null
var _world_ctrl: Node = null
var _deployed_hub: bool = false
var _hub_select_verified: bool = false
var _failures: Array[String] = []


func _init() -> void:
	print("[LIVE_VERIFY] Starting D3D12 visual & FPS verification...")
	var mk_err: Error = DirAccess.make_dir_recursive_absolute(OUT_DIR)
	if mk_err != OK and mk_err != ERR_ALREADY_EXISTS:
		_failures.append("Failed to create OUT_DIR '%s' (err=%d)" % [OUT_DIR, int(mk_err)])
	call_deferred("_load_main_menu")


func _load_main_menu() -> void:
	var ps: PackedScene = ResourceLoader.load("res://scenes/ui/MainMenu.tscn")
	_main_inst = ps.instantiate()
	root.add_child(_main_inst)
	current_scene = _main_inst
	_stage = 0
	_frames = 0


func _save_shot(filename: String) -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var vp: Viewport = root
	var img: Image = vp.get_texture().get_image()
	var full_path: String = OUT_DIR.path_join(filename)
	var err: Error = img.save_png(full_path)
	if err != OK:
		_failures.append("Failed to save screenshot '%s' (err=%d)" % [full_path, int(err)])
	print("[LIVE_VERIFY] Saved %s (%dx%d, err=%d)" % [full_path, img.get_width(), img.get_height(), int(err)])


func _switch_to(res_path: String, next_stage: int) -> void:
	if _main_inst != null and is_instance_valid(_main_inst):
		_main_inst.queue_free()
	_main_inst = null
	var ps: PackedScene = ResourceLoader.load(res_path)
	_main_inst = ps.instantiate()
	root.add_child(_main_inst)
	current_scene = _main_inst
	_stage = next_stage
	_frames = 0


func _process(_delta: float) -> bool:
	_frames += 1

	# Stage 0: MainMenu
	if _stage == 0:
		if _frames == 25:
			_save_shot("live_main_menu.png")
			_switch_to("res://scenes/ui/MatchSetup.tscn", 1)
		return false

	# Stage 1: MatchSetup
	if _stage == 1:
		if _frames == 25:
			_save_shot("live_match_setup.png")
			# Configure deterministic match via static GameSession class
			GameSession.set_match_config({
				"seed": 40812,
				"biome_id": 0,
				"map_type": 0,
				"world_size": 144.0,
				"wind_mode": 0,
				"turn_time_sec": 60,
				"treaty_rounds": 0,
				"fog_enabled": true,
				"players": [
					{"name": "COMMANDER 1", "kind": 0, "faction_id": 0, "color_id": 0, "team": 0, "bot_skill": 1},
					{"name": "BOT ALPHA", "kind": 1, "faction_id": 1, "color_id": 1, "team": 1, "bot_skill": 1},
					{"name": "SLOT 3", "kind": 2, "faction_id": 2, "color_id": 2, "team": 2, "bot_skill": 1},
					{"name": "SLOT 4", "kind": 2, "faction_id": 3, "color_id": 3, "team": 3, "bot_skill": 1},
				]
			})
			_switch_to("res://scenes/MainScene.tscn", 2)
		return false

	# Stage 2: MainScene — verify hub selection, deploy Hub to spawn real ConduitTube+ConduitClamp pipes!
	if _stage == 2:
		if _frames == 10:
			_world_ctrl = _main_inst.get_node_or_null("WorldController")
			if _world_ctrl == null:
				_world_ctrl = _main_inst
			# Test stuck-hub regression: select Hub (type 18), confirm WorldController keeps 18 (NOT 1 Bomb!)
			if _world_ctrl.has_method("_on_hud_unit_selected"):
				_world_ctrl._on_hud_unit_selected(18)
				var sel_t: int = int(_world_ctrl.get("_selected_unit_type"))
				var lm: bool = bool(_world_ctrl.get("_launch_mode"))
				print("[LIVE_VERIFY] Hub selection test: selected_unit_type=%d launch_mode=%s" % [sel_t, str(lm)])
				_hub_select_verified = (sel_t == 18 and lm)

				# Find an unblocked angle and deploy a Hub via sim so real energy pipes appear!
				var sim: Node = _world_ctrl.get("sim")
				var lid: int = int(_world_ctrl.get("_selected_launcher_id"))
				if sim != null and lid >= 0:
					for ai in range(16):
						var ang: float = float(ai) * (TAU / 16.0)
						var blk: Dictionary = sim.check_aim_block(lid, 18, ang, 0.55)
						if not bool(blk.get("blocked", false)):
							var ok: bool = sim.execute_command({
								"player_id": 0,
								"kind": 0,
								"launcher_id": lid,
								"unit_type": 18,
								"angle_rad": ang,
								"power01": 0.55,
							})
							if ok:
								_deployed_hub = true
								print("[LIVE_VERIFY] Deployed Hub (type 18) at angle=%.2f to create energy pipe" % ang)
								break
		if _frames >= 15 and _frames < 110 and _deployed_hub:
			# Advance sim quickly so the Hub lands and builds its energy pipe!
			var sim: Node = _world_ctrl.get("sim")
			if sim != null:
				var ms: Dictionary = sim.get_match_state()
				if int(ms.get("phase", 0)) != 0:
					sim.step_sim(0.05)
				else:
					# Wait until it's player 0's turn again (or bot finishes)
					var cur_p: int = int(ms.get("current_turn_player", 0))
					if cur_p == 0:
						_stage = 3
						_frames = 0
						print("[LIVE_VERIFY] Hub landed & player 0 turn active! Entities=%d" % sim.get_entities().size())
		elif _frames >= 120:
			_stage = 3
			_frames = 0
		return false

	# Stage 3: Measure steady-state FPS over 90 frames, then capture Gameplay + Pipes screenshot!
	if _stage == 3:
		if _frames == 10:
			# Ensure not in launch mode for overview screenshot, zoomed in slightly so pipes & clamps are crystal clear
			if _world_ctrl != null and _world_ctrl.has_method("_on_launch_cancelled"):
				_world_ctrl._on_launch_cancelled()
			var cam: Node = _world_ctrl.get("camera") if _world_ctrl != null else null
			if cam != null:
				cam.set("target_distance", 28.0)
		if _frames >= 20 and _frames <= 100:
			var fps: float = Performance.get_monitor(Performance.TIME_FPS)
			if fps > 0.0:
				_fps_samples.append(fps)
		if _frames == 105:
			var avg_fps: float = 0.0
			var min_fps: float = 9999.0
			var max_fps: float = 0.0
			for f in _fps_samples:
				avg_fps += f
				min_fps = minf(min_fps, f)
				max_fps = maxf(max_fps, f)
			if not _fps_samples.is_empty():
				avg_fps /= float(_fps_samples.size())
			var draw_calls: float = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			var prims: float = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
			var cpu_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			var win_sz: Vector2i = DisplayServer.window_get_size()
			var scr_sz: Vector2i = DisplayServer.screen_get_size()
			print("[LIVE_VERIFY] RESOLUTION: window=%s screen=%s" % [str(win_sz), str(scr_sz)])
			print("[LIVE_VERIFY] PERF: avg_fps=%.1f min_fps=%.1f max_fps=%.1f cpu_ms=%.2f draw_calls=%.0f primitives=%.0f" % [avg_fps, min_fps, max_fps, cpu_ms, draw_calls, prims])
			print("[LIVE_VERIFY] HUB_SELECT_VERIFIED=%s" % str(_hub_select_verified))
			_save_shot("live_gameplay_pipes.png")
			# Now enter Launch Mode (selecting Missile or Hub) for Launch Mode HUD screenshot
			if _world_ctrl != null and _world_ctrl.has_method("_on_hud_unit_selected"):
				_world_ctrl._on_hud_unit_selected(1)
			_stage = 4
			_frames = 0
		return false

	# Stage 4: Capture Launch Mode screenshot (confirm NO trajectory arc + horizontal LAUNCH POWER METER + HOLD TO LAUNCH)
	if _stage == 4:
		if _frames == 12:
			_save_shot("live_launch_mode.png")
			if not _hub_select_verified:
				_failures.append("Hub selection regression check failed")
			if not _deployed_hub:
				_failures.append("Failed to deploy Hub during live verification")
			if _failures.is_empty():
				print("[LIVE_VERIFY] COMPLETE (0 failures)")
				quit(0)
			else:
				for fmsg in _failures:
					printerr("[LIVE_VERIFY FAIL] " + fmsg)
				quit(1)
			return true
		return false

	return false
