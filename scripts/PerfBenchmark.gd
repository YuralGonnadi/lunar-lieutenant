extends SceneTree

## Repeatable headless performance benchmark for Lunar Lieutenant.
## Measures C++ simulation, GDExtension bridge marshalling, and full MainScene frame loop.
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://scripts/PerfBenchmark.gd

var _ran: bool = false


func _create_bridge() -> Node:
	var bridge: Node = ClassDB.instantiate("LLSimBridge")
	var data_dir: String = ProjectSettings.globalize_path("res://data")
	if not bridge.load_data(data_dir):
		bridge.load_data("data")
	return bridge


func _make_8p_config(seed_val: int, biome_id: int) -> Dictionary:
	var players: Array = []
	for i in range(8):
		players.append({
			"name": "BOT %d" % (i + 1),
			"kind": 1,
			"faction_id": i % 6,
			"color_id": i % 8,
			"team": i,
			"bot_skill": 2 + i,
		})
	return {
		"seed": seed_val,
		"biome_id": biome_id,
		"map_type": biome_id % 5,
		"world_size": 144.0,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"treaty_rounds": 0,
		"fog_enabled": true,
		"enable_5e_units": true,
		"geothermal_vents": false,
		"players": players,
	}


func _bench_terrain_gen(bridge: Node) -> float:
	var t0: int = Time.get_ticks_usec()
	for b in range(15):
		bridge.start_match(_make_8p_config(40812 + b, b))
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("[PERF] 1_terrain_gen_15_planets_ms = %.3f" % ms)
	return ms


func _bench_8p_bot_match(bridge: Node) -> Dictionary:
	bridge.start_match(_make_8p_config(77701, 0))
	var bot_us: int = 0
	var step_us: int = 0
	var turns: int = 0
	var steps: int = 0
	var t_all0: int = Time.get_ticks_usec()
	for _t in range(40):
		var st: Dictionary = bridge.get_match_state()
		if int(st.get("phase", 0)) == 3:
			break
		var cur_p: int = int(st.get("current_turn_player", 0))
		var tb0: int = Time.get_ticks_usec()
		var cmd: Dictionary = bridge.choose_bot_command(cur_p)
		bot_us += Time.get_ticks_usec() - tb0
		if cmd.is_empty():
			cmd = {"seq": turns + 1, "player_id": cur_p, "kind": 1}
		if not bridge.execute_command(cmd):
			bridge.execute_command({"seq": turns + 1, "player_id": cur_p, "kind": 1})
		turns += 1
		var ts0: int = Time.get_ticks_usec()
		for _s in range(240):
			bridge.step_sim(1.0 / 60.0)
			steps += 1
			var pst: Dictionary = bridge.get_match_state()
			var ph: int = int(pst.get("phase", 0))
			if ph == 0 or ph == 3:
				break
		step_us += Time.get_ticks_usec() - ts0
	var total_ms: float = float(Time.get_ticks_usec() - t_all0) / 1000.0
	var bot_ms: float = float(bot_us) / 1000.0
	var step_ms: float = float(step_us) / 1000.0
	var ents: Array = bridge.get_entities()
	var h: int = bridge.compute_state_hash()
	print("[PERF] 2_bot_match_total_ms = %.3f (bot_ai_ms=%.3f, sim_step_ms=%.3f, turns=%d, steps=%d, entities=%d, hash=%d)" % [
		total_ms, bot_ms, step_ms, turns, steps, ents.size(), h
	])
	return {
		"total_ms": total_ms,
		"bot_ms": bot_ms,
		"step_ms": step_ms,
		"entities": ents.size(),
		"hash": h,
	}


func _bench_water_and_fog_steps(bridge: Node) -> float:
	# Re-run cratering + water flow + projectile flight in an 8-player fog match
	bridge.start_match(_make_8p_config(91919, 1))
	# Launch 3E Missile from P0 to trigger flight fog + crater + water flow
	var lid: int = -1
	for e in bridge.get_entities():
		if int(e.get("owner_id", -1)) == 0 and int(e.get("type", -1)) == 0:
			lid = int(e.get("id", -1))
			break
	if lid >= 0:
		bridge.execute_command({
			"seq": 1,
			"player_id": 0,
			"kind": 0,
			"launcher_id": lid,
			"unit_type": 5, # Missile
			"angle_rad": 0.4,
			"power01": 0.55,
		})
	var t0: int = Time.get_ticks_usec()
	for _i in range(300):
		bridge.step_sim(1.0 / 60.0)
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	var h: int = bridge.compute_state_hash()
	print("[PERF] 3_flight_water_fog_300steps_ms = %.3f (hash=%d)" % [ms, h])
	return ms


func _bench_bridge_marshalling(bridge: Node) -> Dictionary:
	# Build a populated 8-player match first
	bridge.start_match(_make_8p_config(77701, 0))
	for t in range(32):
		var st: Dictionary = bridge.get_match_state()
		if int(st.get("phase", 0)) == 3:
			break
		var cur_p: int = int(st.get("current_turn_player", 0))
		var cmd: Dictionary = bridge.choose_bot_command(cur_p)
		if cmd.is_empty() or not bridge.execute_command(cmd):
			bridge.execute_command({"seq": t + 1, "player_id": cur_p, "kind": 1})
		for _s in range(180):
			bridge.step_sim(1.0 / 60.0)
			if int(bridge.get_match_state().get("phase", 0)) == 0:
				break
	var st_now: Dictionary = bridge.get_match_state()
	var cur_p: int = int(st_now.get("current_turn_player", 0))
	var valid_l: Array = bridge.get_valid_launchers(cur_p)
	var lid: int = int(valid_l[0]) if not valid_l.is_empty() else 1
	var ent_count: int = bridge.get_entities().size()

	var t0: int = Time.get_ticks_usec()
	for _i in range(200):
		var _m: Dictionary = bridge.get_match_state()
		var _e: Array = bridge.get_entities()
		var _p: Array = bridge.get_projectiles()
		var _pl: Array = bridge.get_players()
	var dict_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0

	var t1: int = Time.get_ticks_usec()
	for _i in range(200):
		var _blk: Dictionary = bridge.check_aim_block(lid, 18, 0.75, 0.62)
	var aim_ms: float = float(Time.get_ticks_usec() - t1) / 1000.0

	var t2: int = Time.get_ticks_usec()
	for _i in range(50):
		var _hf: Image = bridge.get_height_fog_image(cur_p)
		var _liq: Image = bridge.get_liquid_image()
	var img_ms: float = float(Time.get_ticks_usec() - t2) / 1000.0

	var t3: int = Time.get_ticks_usec()
	for _i in range(200):
		var _h: int = bridge.compute_state_hash()
	var hash_ms: float = float(Time.get_ticks_usec() - t3) / 1000.0

	var total_ms: float = dict_ms + aim_ms + img_ms + hash_ms
	print("[PERF] 4_bridge_total_ms = %.3f (dicts_200x=%.3f, aim_200x=%.3f, imgs_50x=%.3f, hash_200x=%.3f, ents=%d)" % [
		total_ms, dict_ms, aim_ms, img_ms, hash_ms, ent_count
	])
	return {"total_ms": total_ms, "dict_ms": dict_ms, "aim_ms": aim_ms, "img_ms": img_ms, "hash_ms": hash_ms}


func _bench_live_scene_frames() -> Dictionary:
	# Configure an 8-player match (P0 human, P1..P7 bots) and load MainScene.tscn
	var cfg: Dictionary = _make_8p_config(77701, 0)
	cfg["players"][0]["kind"] = 0
	GameSession.set_match_config(cfg)

	var ps: PackedScene = ResourceLoader.load("res://scenes/MainScene.tscn")
	var inst: Node = ps.instantiate()
	root.add_child(inst)

	var wc: Node = inst.get_node_or_null("WorldController")
	if wc == null:
		wc = inst
	var sim: Node = wc.get("sim")
	var cam: Node = wc.get("camera")
	var tlc: Node = wc.get("terrain_ctrl")
	var hud: Node = wc.get("hud")

	# Populate board with ~32 bot turns so there are many units, hubs, shields, and tethers!
	for t in range(32):
		var st: Dictionary = sim.get_match_state()
		if int(st.get("phase", 0)) == 3:
			break
		var cur_p: int = int(st.get("current_turn_player", 0))
		var cmd: Dictionary = sim.choose_bot_command(cur_p)
		if cmd.is_empty() or not sim.execute_command(cmd):
			sim.execute_command({"seq": t + 1, "player_id": cur_p, "kind": 1})
		for _s in range(180):
			sim.step_sim(1.0 / 60.0)
			if int(sim.get_match_state().get("phase", 0)) == 0:
				break

	# Advance until it's Player 0's turn so we can test human aiming idle loop
	for _guard in range(16):
		var st: Dictionary = sim.get_match_state()
		if int(st.get("current_turn_player", 0)) == 0 and int(st.get("phase", 0)) == 0:
			break
		var cur_p: int = int(st.get("current_turn_player", 0))
		sim.execute_command({"seq": 100 + _guard, "player_id": cur_p, "kind": 1})
		sim.step_sim(1.0 / 60.0)

	# Select Hub (18) in launch mode and warm up 10 frames so camera settles
	if wc.has_method("_on_hud_unit_selected"):
		wc._on_hud_unit_selected(18)
	for _w in range(15):
		if cam != null:
			cam._process(1.0 / 60.0)
		wc._process(1.0 / 120.0)
		if tlc != null:
			tlc._process(1.0 / 120.0)
		if hud != null:
			hud._process(1.0 / 120.0)

	var ent_count: int = sim.get_entities().size()

	# 5a: Measure 180 frames at 120 FPS (idle / aiming steady state)
	var t0: int = Time.get_ticks_usec()
	for _f in range(180):
		if cam != null:
			cam._process(1.0 / 120.0)
		wc._process(1.0 / 120.0)
		if tlc != null:
			tlc._process(1.0 / 120.0)
		if hud != null:
			hud._process(1.0 / 120.0)
	var idle_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0

	# 5b: Launch a Missile to enter ProjectileFlight + WaterFlow and measure 120 frames at 120 FPS
	var lid: int = int(wc.get("_selected_launcher_id"))
	if lid >= 0:
		sim.execute_command({
			"seq": 500,
			"player_id": 0,
			"kind": 0,
			"launcher_id": lid,
			"unit_type": 5,
			"angle_rad": 0.5,
			"power01": 0.58,
		})
	var t1: int = Time.get_ticks_usec()
	for _f in range(120):
		if cam != null:
			cam._process(1.0 / 120.0)
		wc._process(1.0 / 120.0)
		if tlc != null:
			tlc._process(1.0 / 120.0)
		if hud != null:
			hud._process(1.0 / 120.0)
	var active_ms: float = float(Time.get_ticks_usec() - t1) / 1000.0

	print("[PERF] 5a_scene_idle_180f_ms = %.3f (%.3f ms/frame, ents=%d)" % [idle_ms, idle_ms / 180.0, ent_count])
	print("[PERF] 5b_scene_active_120f_ms = %.3f (%.3f ms/frame)" % [active_ms, active_ms / 120.0])

	inst.free()
	return {"idle_ms": idle_ms, "active_ms": active_ms}


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("=== LUNAR LIEUTENANT PERF BENCHMARK ===")
	var bridge: Node = _create_bridge()
	var b1: float = _bench_terrain_gen(bridge)
	var b2: Dictionary = _bench_8p_bot_match(bridge)
	var b3: float = _bench_water_and_fog_steps(bridge)
	var b4: Dictionary = _bench_bridge_marshalling(bridge)
	bridge.free()
	var b5: Dictionary = _bench_live_scene_frames()
	var grand_total: float = b1 + float(b2["total_ms"]) + b3 + float(b4["total_ms"]) + float(b5["idle_ms"]) + float(b5["active_ms"])
	print("[PERF] GRAND_TOTAL_MS = %.3f" % grand_total)
	print("=== PERF_BENCHMARK_DONE ===")
	quit(0)
	return true
