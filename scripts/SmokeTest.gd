extends SceneTree

## Automated headless smoke test for Lunar Lieutenant (Godot 4.5.1).
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path <project_dir> --script res://scripts/SmokeTest.gd

var _failures: Array[String] = []


func _fail(msg: String) -> void:
	_failures.append(msg)
	printerr("[SMOKE FAIL] " + msg)


func _pass(msg: String) -> void:
	print("[SMOKE OK]   " + msg)


func _make_match_config(seed_val: int, biome_id: int, world_size: float = 144.0) -> Dictionary:
	return {
		"seed": seed_val,
		"biome_id": biome_id,
		"map_type": biome_id % 5,
		"world_size": world_size,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"treaty_rounds": 0,
		"fog_enabled": true,
		"players": [
			{"name": "ALPHA BOT", "kind": 1, "faction_id": 0, "color_id": 0, "team": 0, "bot_skill": 1},
			{"name": "OMEGA BOT", "kind": 1, "faction_id": 1, "color_id": 1, "team": 1, "bot_skill": 1},
			{"name": "SLOT 3", "kind": 2, "faction_id": 2, "color_id": 2, "team": 2, "bot_skill": 1},
			{"name": "SLOT 4", "kind": 2, "faction_id": 3, "color_id": 3, "team": 3, "bot_skill": 1},
		]
	}


func _create_bridge() -> Node:
	if not ClassDB.class_exists("LLSimBridge"):
		_fail("GDExtension class LLSimBridge is not registered in ClassDB")
		return null
	var bridge: Node = ClassDB.instantiate("LLSimBridge")
	if bridge == null:
		_fail("Failed to instantiate LLSimBridge")
		return null
	var data_dir: String = ProjectSettings.globalize_path("res://data")
	if not bridge.load_data(data_dir):
		if not bridge.load_data("data"):
			_fail("LLSimBridge.load_data failed for both '%s' and 'data'" % data_dir)
	return bridge


func _advance_bot_turns(bridge: Node, num_turns: int) -> int:
	var executed: int = 0
	for _t in range(num_turns):
		var st: Dictionary = bridge.get_match_state()
		if int(st.get("phase", 0)) == 3:
			break
		var cur_p: int = int(st.get("current_turn_player", 0))
		var cmd: Dictionary = bridge.choose_bot_command(cur_p)
		if cmd.is_empty():
			cmd = {"seq": executed + 1, "player_id": cur_p, "kind": 1}
		if bridge.execute_command(cmd):
			executed += 1
		else:
			if bridge.execute_command({"seq": executed + 1, "player_id": cur_p, "kind": 1}):
				executed += 1
			else:
				_fail("_advance_bot_turns: fallback EndTurn failed for player %d (phase=%d)" % [cur_p, int(st.get("phase", 0))])
				break
		for _step in range(80):
			bridge.step_sim(0.05)
			var pst: Dictionary = bridge.get_match_state()
			var phase: int = int(pst.get("phase", 0))
			if phase == 0 or phase == 3:
				break
	return executed


func _check_sim_and_biomes() -> void:
	var bridge: Node = _create_bridge()
	if bridge == null:
		return

	var defs: Array = bridge.get_unit_defs()
	if defs.size() < 29:
		_fail("Expected >= 29 unit defs, got %d" % defs.size())
	else:
		_pass("LLSimBridge loaded %d unit defs" % defs.size())

	var cap_checked: bool = false
	var mine_checked: bool = false
	var emp_checked: bool = false
	var leech_checked: bool = false
	var rh_checked: bool = false
	var cl_checked: bool = false
	var c1: int = 0
	var c3: int = 0
	var c5: int = 0
	var c7: int = 0
	for d in defs:
		var utype: int = int(d.get("type", -1))
		var ucost: int = int(d.get("cost", -1))
		var ubuild: bool = bool(d.get("buildable", false))
		if utype == 22:
			cap_checked = true
			if ucost != 5 or ubuild:
				_fail("Capacitor must be stowed at cost=5 & buildable=false, got cost=%s buildable=%s" % [str(ucost), str(ubuild)])
			else:
				_pass("Capacitor stowed verified (cost=5, buildable=false)")
		elif utype == 25:
			leech_checked = true
			if ucost != 5 or ubuild:
				_fail("Leech (type=25) must be stowed at cost=5 & buildable=false by default, got cost=%s buildable=%s" % [str(ucost), str(ubuild)])
			else:
				_pass("Leech 5E stowed by default verified (cost=5, buildable=false)")
		elif utype == 27:
			rh_checked = true
			if ucost != 10 or ubuild:
				_fail("Redundancy Hub (type=27) must be cost=10 & buildable=false by default, got cost=%s buildable=%s" % [str(ucost), str(ubuild)])
			else:
				_pass("Redundancy Hub 10E stowed by default verified (cost=10, buildable=false)")
		elif utype == 28:
			cl_checked = true
			if ucost != 1 or ubuild:
				_fail("Connection Line (type=28) must be cost=1 & buildable=false by default, got cost=%s buildable=%s" % [str(ucost), str(ubuild)])
			else:
				_pass("Connection Line 1E stowed by default verified (cost=1, buildable=false)")
		elif utype == 6:
			mine_checked = true
			if ucost != 3 or not ubuild:
				_fail("Mine (type=6) must be cost=3 & buildable=true, got cost=%s buildable=%s" % [str(ucost), str(ubuild)])
			else:
				_pass("Mine 3E verified (cost=3, buildable=true)")
		elif utype == 10:
			emp_checked = true
			var br: float = float(d.get("blast_radius", 0.0))
			if absf(br - 13.5) > 0.05:
				_fail("EMP (type=10) blast_radius must be 13.5 (0.75x), got %f" % br)
			else:
				_pass("EMP 0.75x blast_radius verified (13.5u)")
		if ubuild and utype != 0:
			if ucost == 1:
				c1 += 1
			elif ucost == 3:
				c3 += 1
			elif ucost == 5:
				c5 += 1
			elif ucost == 7:
				c7 += 1
	if not cap_checked:
		_fail("Capacitor (type=22) missing from get_unit_defs()")
	if not leech_checked:
		_fail("Leech (type=25) missing from get_unit_defs()")
	if not rh_checked:
		_fail("Redundancy Hub (type=27) missing from get_unit_defs()")
	if not cl_checked:
		_fail("Connection Line (type=28) missing from get_unit_defs()")
	if not mine_checked:
		_fail("Mine (type=6) missing from get_unit_defs()")
	if not emp_checked:
		_fail("EMP (type=9) missing from get_unit_defs()")
	if c1 != 9 or c3 != 7 or c5 != 0 or c7 != 8:
		_fail("Unexpected buildable deck counts: 1E=%d 3E=%d 5E=%d 7E=%d (expected 9/7/0/8)" % [c1, c3, c5, c7])
	else:
		_pass("Deck tier counts verified (1E=9, 3E=7, 5E=0, 7E=8)")

	for biome_id in range(15):
		var cfg: Dictionary = _make_match_config(40812 + biome_id * 101, biome_id, 144.0)
		bridge.start_match(cfg)

		var ws: float = float(bridge.get_world_size())
		if absf(ws - 144.0) > 0.01:
			_fail("Biome %d: expected world_size 144.0, got %f" % [biome_id, ws])

		var entities: Array = bridge.get_entities()
		if entities.size() < 2:
			_fail("Biome %d: expected >= 2 starting entities, got %d" % [biome_id, entities.size()])

		var hf: Image = bridge.get_height_fog_image()
		if hf == null or hf.get_width() != 128 or hf.get_height() != 128 or hf.get_format() != Image.FORMAT_RGBAF:
			_fail("Biome %d: invalid height_fog_image" % biome_id)
		else:
			var max_h: float = -99.0
			for gy in range(0, 128):
				for gx in range(0, 128):
					max_h = maxf(max_h, hf.get_pixel(gx, gy).r)
			if max_h < 4.0:
				_fail("Biome %d: expected tall mountain peak >= 4.0u, got %.2f" % [biome_id, max_h])

		var liq: Image = bridge.get_liquid_image()
		if liq == null or liq.get_width() != 128 or liq.get_height() != 128 or liq.get_format() != Image.FORMAT_RGBAF:
			_fail("Biome %d: invalid liquid_image" % biome_id)

		if not bridge.is_terrain_dirty():
			_fail("Biome %d: expected terrain_dirty == true right after start_match" % biome_id)
		bridge.clear_terrain_dirty()
		if bridge.is_terrain_dirty():
			_fail("Biome %d: clear_terrain_dirty() did not clear flag" % biome_id)

		if biome_id == 0 and entities.size() > 0:
			var core_id: int = int(entities[0].get("id", 0))
			var aim_res: Dictionary = bridge.check_aim_block(core_id, 18, 0.5, 0.5)
			if not aim_res.has("blocked"):
				_fail("check_aim_block missing 'blocked' key")
			var cap_ok: bool = bridge.execute_command({
				"seq": 999,
				"player_id": 0,
				"kind": 0,
				"launcher_id": core_id,
				"unit_type": 22,
				"angle_rad": 0.2,
				"power01": 0.5
			})
			if cap_ok:
				_fail("execute_command allowed Capacitor (type=22) launch!")

		var turns_run: int = _advance_bot_turns(bridge, 2)
		var h: int = int(bridge.compute_state_hash())
		if turns_run < 1 or h == 0:
			_fail("Biome %d: simulation failed to advance (turns=%d, hash=%d)" % [biome_id, turns_run, h])

	_pass("All 15 planets (0..14) simulated cleanly with tall mountains (>= 4.0u) & valid height/fog/liquid images")
	bridge.free()


func _check_determinism() -> void:
	var sim_a: Node = _create_bridge()
	var sim_b: Node = _create_bridge()
	if sim_a == null or sim_b == null:
		if sim_a != null:
			sim_a.free()
		if sim_b != null:
			sim_b.free()
		return

	var cfg: Dictionary = _make_match_config(777123, 2, 144.0)
	sim_a.start_match(cfg)
	sim_b.start_match(cfg)

	var h0_a: int = int(sim_a.compute_state_hash())
	var h0_b: int = int(sim_b.compute_state_hash())
	if h0_a != h0_b:
		_fail("Initial hash mismatch: %d vs %d" % [h0_a, h0_b])

	_advance_bot_turns(sim_a, 6)
	_advance_bot_turns(sim_b, 6)

	var h1_a: int = int(sim_a.compute_state_hash())
	var h1_b: int = int(sim_b.compute_state_hash())
	if h1_a != h1_b:
		_fail("Post-match determinism hash mismatch: %d vs %d" % [h1_a, h1_b])
	elif h1_a == h0_a:
		_fail("State hash did not change after 6 bot turns (%d)" % h1_a)
	else:
		_pass("Determinism verified across 2 independent runs (init=%d -> final=%d)" % [h0_a, h1_a])

	sim_a.free()
	sim_b.free()


func _load_and_check_scene(res_path: String) -> bool:
	if not ResourceLoader.exists(res_path):
		_fail("Scene missing: %s" % res_path)
		return false
	var res: Resource = ResourceLoader.load(res_path)
	if res == null or not (res is PackedScene):
		_fail("Failed to load PackedScene: %s" % res_path)
		return false
	var ps: PackedScene = res as PackedScene
	if not ps.can_instantiate():
		_fail("PackedScene cannot instantiate: %s" % res_path)
		return false
	var inst: Node = ps.instantiate()
	if inst == null:
		_fail("PackedScene.instantiate() returned null: %s" % res_path)
		return false
	inst.free()
	return true


func _check_scenes() -> void:
	var core_scenes: Array[String] = [
		"res://scenes/ui/MainMenu.tscn",
		"res://scenes/ui/MatchSetup.tscn",
		"res://scenes/ui/OnlineLobby.tscn",
		"res://scenes/MainScene.tscn",
		"res://scenes/ui/HUD.tscn",
		"res://scenes/world/PlanetaryWorld.tscn",
	]
	var core_ok: int = 0
	for p in core_scenes:
		if _load_and_check_scene(p):
			core_ok += 1
	if core_ok == core_scenes.size():
		_pass("All %d core UI/World scenes loaded & instantiated cleanly" % core_ok)

	# Verify _ready() runs cleanly in SceneTree for standalone UI scenes
	var ready_ui_scenes: Array[String] = [
		"res://scenes/ui/HUD.tscn",
		"res://scenes/ui/OnlineLobby.tscn",
	]
	var ready_ok: int = 0
	for upath in ready_ui_scenes:
		var ps := ResourceLoader.load(upath) as PackedScene
		if ps != null:
			var inst: Node = ps.instantiate()
			if inst != null:
				root.add_child(inst)
				if inst.is_node_ready():
					ready_ok += 1
				else:
					_fail("Scene failed _ready() in SceneTree: %s" % upath)
				root.remove_child(inst)
				inst.free()
	if ready_ok == ready_ui_scenes.size():
		_pass("Standalone UI scenes (%d) passed SceneTree _ready() check" % ready_ok)

	var dir: DirAccess = DirAccess.open("res://scenes/units")
	if dir == null:
		_fail("Cannot open res://scenes/units directory")
		return
	var unit_scenes: Array[String] = []
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir():
			var clean_name: String = fname
			if clean_name.ends_with(".remap"):
				clean_name = clean_name.trim_suffix(".remap")
			if clean_name.ends_with(".tscn"):
				var full_path: String = "res://scenes/units/" + clean_name
				if not unit_scenes.has(full_path):
					unit_scenes.append(full_path)
		fname = dir.get_next()
	dir.list_dir_end()
	unit_scenes.sort()

	if unit_scenes.size() < 60:
		_fail("Expected >= 60 unit scenes in res://scenes/units, found %d" % unit_scenes.size())
	var unit_ok: int = 0
	for up in unit_scenes:
		if _load_and_check_scene(up):
			unit_ok += 1
	if unit_ok == unit_scenes.size() and unit_ok > 0:
		_pass("All %d unit scenes in res://scenes/units/ loaded & instantiated cleanly" % unit_ok)


func _wrap_delta_2d(a: Vector2, b: Vector2, ws: float) -> Vector2:
	var dx: float = b.x - a.x
	var dz: float = b.y - a.y
	if dx > ws * 0.5:
		dx -= ws
	elif dx < -ws * 0.5:
		dx += ws
	if dz > ws * 0.5:
		dz -= ws
	elif dz < -ws * 0.5:
		dz += ws
	return Vector2(dx, dz)


func _find_entity_by_id(bridge: Node, eid: int) -> Dictionary:
	for e in bridge.get_entities():
		if int(e.get("id", -1)) == eid:
			return e
	return {}


func _step_until_aim(bridge: Node, max_steps: int = 240, dt: float = 0.025) -> Dictionary:
	var obs := {
		"saw_aa_proj": false,
		"aa_init_vel": Vector3.ZERO,
		"aa_max_horiz_speed": 0.0,
		"saw_aa_beam": false,
		"notices": [],
	}
	var seen_aa_ids: Dictionary = {}
	for _i in range(max_steps):
		bridge.step_sim(dt)
		for b in bridge.get_beams():
			obs["saw_aa_beam"] = true
		for p in bridge.get_projectiles():
			if bool(p.get("is_aa_interceptor", false)):
				obs["saw_aa_proj"] = true
				var pid: int = int(p.get("id", -1))
				var v: Vector3 = p.get("vel", Vector3.ZERO)
				if not seen_aa_ids.has(pid):
					seen_aa_ids[pid] = true
					obs["aa_init_vel"] = v
				var hspd: float = Vector2(v.x, v.z).length()
				if hspd > float(obs["aa_max_horiz_speed"]):
					obs["aa_max_horiz_speed"] = hspd
		var ms: Dictionary = bridge.get_match_state()
		var n: String = str(ms.get("last_event_notice", ""))
		if not n.is_empty() and not (obs["notices"] as Array).has(n):
			(obs["notices"] as Array).append(n)
		var phase: int = int(ms.get("phase", 0))
		if phase == 0 or phase == 3:
			break
	return obs


func _wait_for_player_turn(bridge: Node, target_pid: int, max_passes: int = 12) -> bool:
	for _k in range(max_passes):
		var ms: Dictionary = bridge.get_match_state()
		if int(ms.get("phase", 0)) == 3:
			return false
		var cur: int = int(ms.get("current_turn_player", -1))
		if cur == target_pid:
			return true
		bridge.execute_command({"player_id": cur, "kind": 1})
		_step_until_aim(bridge, 40, 0.05)
	return int(bridge.get_match_state().get("current_turn_player", -1)) == target_pid


func _stockpile_energy(bridge: Node, target_energy: int) -> void:
	for _r in range(30):
		var ps: Array = bridge.get_players()
		if ps.size() >= 2 and int(ps[0].get("energy", 0)) >= target_energy and int(ps[1].get("energy", 0)) >= target_energy:
			return
		var cur: int = int(bridge.get_match_state().get("current_turn_player", 0))
		bridge.execute_command({"player_id": cur, "kind": 1})
		_step_until_aim(bridge, 40, 0.05)


func _find_shot_to_target(bridge: Node, launcher_id: int, unit_type: int, target_xz: Vector2, ws: float, exact_tol: float = 2.0) -> Dictionary:
	var l_ent: Dictionary = _find_entity_by_id(bridge, launcher_id)
	var l_pos: Vector2 = l_ent.get("pos_xz", Vector2.ZERO)
	var d_vec: Vector2 = _wrap_delta_2d(l_pos, target_xz, ws)
	var base_ang: float = atan2(d_vec.y, d_vec.x)
	var best := {"ok": false, "angle": base_ang, "power": 0.5, "dist": 9999.0}
	for pi in range(10, 101, 1):
		var pow01: float = float(pi) / 100.0
		var arc: Array = bridge.preview_arc(launcher_id, unit_type, base_ang, pow01, 48)
		if arc.is_empty():
			continue
		var end3: Vector3 = arc[arc.size() - 1]
		var end2 := Vector2(end3.x, end3.z)
		var dist: float = _wrap_delta_2d(end2, target_xz, ws).length()
		if dist < float(best["dist"]):
			best["dist"] = dist
			best["angle"] = base_ang
			best["power"] = pow01
			best["ok"] = (dist <= exact_tol)
	return best


func _launch_and_find_new_entity(bridge: Node, pid: int, launcher_id: int, unit_type: int, angle: float, power: float) -> Dictionary:
	var before_ids: Dictionary = {}
	for e in bridge.get_entities():
		before_ids[int(e.get("id", -1))] = true
	if not _wait_for_player_turn(bridge, pid):
		return {}
	var ok: bool = bridge.execute_command({
		"player_id": pid,
		"kind": 0,
		"launcher_id": launcher_id,
		"unit_type": unit_type,
		"angle_rad": angle,
		"power01": power,
	})
	if not ok:
		return {}
	_step_until_aim(bridge, 260, 0.025)
	for e in bridge.get_entities():
		var eid: int = int(e.get("id", -1))
		if not before_ids.has(eid) and bool(e.get("alive", false)) and int(e.get("type", -1)) == unit_type:
			return e
	return {}


func _setup_close_skirmish(bridge: Node, enable_5e: bool = false) -> Dictionary:
	# 2-player zero-wind flat-ish skirmish; walk P0 and P1 hubs closer so they are well within weapon range
	var cfg := {
		"seed": int(OS.get_environment("LL_SKIRMISH_SEED")) if OS.has_environment("LL_SKIRMISH_SEED") else 40818,
		"biome_id": 0,
		"map_type": 0,
		"world_size": 144.0,
		"wind_mode": 0,
		"turn_time_sec": 0,
		"treaty_rounds": 0,
		"fog_enabled": false,
		"enable_5e_units": enable_5e,
		"players": [
			{"name": "P0", "kind": 0, "faction_id": 0, "color_id": 0, "team": 0, "bot_skill": 1},
			{"name": "P1", "kind": 0, "faction_id": 1, "color_id": 1, "team": 1, "bot_skill": 1},
			{"name": "OFF1", "kind": 2, "faction_id": 2, "color_id": 2, "team": 2, "bot_skill": 1},
			{"name": "OFF2", "kind": 2, "faction_id": 3, "color_id": 3, "team": 3, "bot_skill": 1},
		]
	}
	bridge.start_match(cfg)
	_stockpile_energy(bridge, 40)
	var ws: float = float(bridge.get_world_size())
	var ps: Array = bridge.get_players()
	var p0_id: int = int(ps[0].get("core_entity_id", -1))
	var p1_id: int = int(ps[1].get("core_entity_id", -1))

	# Step P0 hub chain toward P1 until distance is ~24..30u
	for _hop in range(8):
		var e0: Dictionary = _find_entity_by_id(bridge, p0_id)
		var e1: Dictionary = _find_entity_by_id(bridge, p1_id)
		var dvec: Vector2 = _wrap_delta_2d(e0.get("pos_xz", Vector2.ZERO), e1.get("pos_xz", Vector2.ZERO), ws)
		if dvec.length() <= 32.0:
			break
		var ang: float = atan2(dvec.y, dvec.x)
		var deployed: Dictionary = {}
		for a_off in [0.0, 0.25, -0.25, 0.5, -0.5, 0.75, -0.75, 1.0, -1.0]:
			for pw in [0.88, 0.80, 0.72, 0.65, 0.58, 0.50]:
				_stockpile_energy(bridge, 40)
				var blk: Dictionary = bridge.check_aim_block(p0_id, 18, ang + a_off, pw)
				if bool(blk.get("blocked", false)):
					continue
				deployed = _launch_and_find_new_entity(bridge, 0, p0_id, 18, ang + a_off, pw)
				if not deployed.is_empty():
					break
			if not deployed.is_empty():
				break
		if deployed.is_empty():
			break
		p0_id = int(deployed.get("id", p0_id))

	return {"p0_hub": p0_id, "p1_core": p1_id, "ws": ws}


func _check_emp_and_shield_rules() -> void:
	var bridge: Node = _create_bridge()
	if bridge == null:
		return
	var sk: Dictionary = _setup_close_skirmish(bridge)
	var p0_hub: int = int(sk["p0_hub"])
	var p1_core: int = int(sk["p1_core"])
	var ws: float = float(sk["ws"])

	var e0: Dictionary = _find_entity_by_id(bridge, p0_hub)
	var e1: Dictionary = _find_entity_by_id(bridge, p1_core)
	var d_p1_to_p0: Vector2 = _wrap_delta_2d(e1.get("pos_xz", Vector2.ZERO), e0.get("pos_xz", Vector2.ZERO), ws)
	var ang_toward_p0: float = atan2(d_p1_to_p0.y, d_p1_to_p0.x)

	# P1 deploys a Shield (type 16) near P1 core, keeping Shield outside 14.5u from p0_hub (so p0_hub is not inside the 10.5u dome!)
	var e0_pos_init: Vector2 = e0.get("pos_xz", Vector2.ZERO)
	var shield_ent: Dictionary = {}
	for a_off in [0.0, 0.6, -0.6, 1.2, -1.2, 2.0, -2.0, PI]:
		for pw in [0.22, 0.32, 0.42, 0.52]:
			var blk: Dictionary = bridge.check_aim_block(p1_core, 16, ang_toward_p0 + a_off, pw)
			if bool(blk.get("blocked", false)):
				continue
			var par_arc: Array = bridge.preview_arc(p1_core, 16, ang_toward_p0 + a_off, pw, 32)
			if par_arc.is_empty():
				continue
			var pend: Vector3 = par_arc[par_arc.size() - 1]
			var d_from_p0: float = _wrap_delta_2d(e0_pos_init, Vector2(pend.x, pend.z), ws).length()
			if d_from_p0 < 14.5 or d_from_p0 > 24.5:
				continue
			shield_ent = _launch_and_find_new_entity(bridge, 1, p1_core, 16, ang_toward_p0 + a_off, pw)
			if not shield_ent.is_empty():
				break
		if not shield_ent.is_empty():
			break
	if shield_ent.is_empty():
		_fail("EMP+Shield test setup: failed to deploy P1 Shield")
		bridge.free()
		return

	var sh_id: int = int(shield_ent.get("id", -1))
	var sh_pos: Vector2 = shield_ent.get("pos_xz", Vector2.ZERO)
	var sh_hp_init: int = int(shield_ent.get("hp", 0))

	# 1. Direct EMP (type 10) hit into enemy Shield dome -> fries EMP with ZERO HP loss, Shield NOT deleted, emp_turns == 0
	var direct_shot: Dictionary = _find_shot_to_target(bridge, p0_hub, 10, sh_pos, ws, 4.0)
	if not bool(direct_shot["ok"]):
		_fail("EMP+Shield test: could not aim direct EMP at Shield (dist=%f)" % float(direct_shot["dist"]))
		bridge.free()
		return
	_wait_for_player_turn(bridge, 0)
	var fired_direct: bool = bridge.execute_command({
		"player_id": 0, "kind": 0, "launcher_id": p0_hub, "unit_type": 10,
		"angle_rad": float(direct_shot["angle"]), "power01": float(direct_shot["power"]),
	})
	if not fired_direct:
		_fail("EMP+Shield test: failed to fire direct EMP")
		bridge.free()
		return
	var obs_direct: Dictionary = _step_until_aim(bridge, 260, 0.025)
	var sh_after_direct: Dictionary = _find_entity_by_id(bridge, sh_id)
	if not bool(sh_after_direct.get("alive", false)):
		_fail("EMP+Shield bug: direct EMP deleted enemy Shield!")
	elif int(sh_after_direct.get("hp", -1)) != sh_hp_init:
		_fail("EMP+Shield bug: direct EMP damaged Shield HP (%d -> %d)" % [sh_hp_init, int(sh_after_direct.get("hp", -1))])
	elif int(sh_after_direct.get("emp_turns", -1)) != 0:
		_fail("EMP+Shield bug: direct EMP hit into dome should be fried (emp_turns=%d)" % int(sh_after_direct.get("emp_turns", -1)))
	elif not (obs_direct["notices"] as Array).has("EMP FRIED BY ENEMY SHIELD"):
		_fail("EMP+Shield test: expected 'EMP FRIED BY ENEMY SHIELD' notice, got %s" % str(obs_direct["notices"]))
	else:
		_pass("Direct EMP into Shield dome fried cleanly (0 HP loss, Shield alive & active)")

	# 2. Near-miss EMP landing OUTSIDE Shield dome (~12.0u away, within 13.5u EMP radius)
	var e0_pos: Vector2 = _find_entity_by_id(bridge, p0_hub).get("pos_xz", Vector2.ZERO)
	var dir_to_sh: Vector2 = _wrap_delta_2d(e0_pos, sh_pos, ws).normalized()
	var perp := Vector2(-dir_to_sh.y, dir_to_sh.x)
	var near_shot := {"ok": false}
	for offset_vec in [
		-dir_to_sh * 12.3,
		(-dir_to_sh + perp * 0.4).normalized() * 12.3,
		(-dir_to_sh - perp * 0.4).normalized() * 12.3,
		perp * 12.6,
		-perp * 12.6,
	]:
		var aim_pt := Vector2(fposmod(sh_pos.x + offset_vec.x, ws), fposmod(sh_pos.y + offset_vec.y, ws))
		var cand: Dictionary = _find_shot_to_target(bridge, p0_hub, 10, aim_pt, ws, 1.5)
		if bool(cand["ok"]):
			# Make sure landing spot is outside 10.5u dome and inside 13.5u EMP radius
			var arc: Array = bridge.preview_arc(p0_hub, 10, float(cand["angle"]), float(cand["power"]), 64)
			if not arc.is_empty():
				var end3: Vector3 = arc[arc.size() - 1]
				var dist_to_sh: float = _wrap_delta_2d(Vector2(end3.x, end3.z), sh_pos, ws).length()
				if dist_to_sh >= 11.7 and dist_to_sh <= 13.0:
					near_shot = cand
					break
	if not bool(near_shot["ok"]):
		_fail("EMP+Shield test: could not find near-miss EMP landing point 11.7..13.0u from Shield")
		bridge.free()
		return

	_wait_for_player_turn(bridge, 0)
	var fired_near: bool = bridge.execute_command({
		"player_id": 0, "kind": 0, "launcher_id": p0_hub, "unit_type": 10,
		"angle_rad": float(near_shot["angle"]), "power01": float(near_shot["power"]),
	})
	if not fired_near:
		_fail("EMP+Shield test: failed to fire near-miss EMP")
		bridge.free()
		return
	var obs_near: Dictionary = _step_until_aim(bridge, 260, 0.025)
	var sh_after_near: Dictionary = _find_entity_by_id(bridge, sh_id)
	if not bool(sh_after_near.get("alive", false)):
		_fail("EMP+Shield bug: near-miss EMP deleted Shield!")
	elif int(sh_after_near.get("hp", -1)) != sh_hp_init:
		_fail("EMP+Shield bug: near-miss EMP damaged Shield HP (%d -> %d)" % [sh_hp_init, int(sh_after_near.get("hp", -1))])
	elif int(sh_after_near.get("emp_turns", 0)) < 1:
		_fail("EMP+Shield bug: near-miss EMP within 13.5u failed to EMP-disable Shield (emp_turns=%d, notices=%s)" % [int(sh_after_near.get("emp_turns", 0)), str(obs_near["notices"])])
	else:
		_pass("Near-miss EMP outside dome disabled Shield for 1 turn with 0 HP loss (never deleted)")

	# 3. Verify weapon fired while Shield is EMPed passes through unblocked and damages Shield
	var bomb_shot: Dictionary = _find_shot_to_target(bridge, p0_hub, 1, sh_pos, ws, 2.5)
	if bool(bomb_shot["ok"]):
		_wait_for_player_turn(bridge, 0)
		if bridge.execute_command({
			"player_id": 0, "kind": 0, "launcher_id": p0_hub, "unit_type": 1,
			"angle_rad": float(bomb_shot["angle"]), "power01": float(bomb_shot["power"]),
		}):
			var obs_bomb: Dictionary = _step_until_aim(bridge, 260, 0.025)
			if (obs_bomb["notices"] as Array).has("INTERCEPTED BY ENEMY SHIELD"):
				_fail("EMP+Shield bug: EMP-disabled Shield still intercepted incoming Bomb!")
			else:
				_pass("EMP-disabled Shield allowed incoming Bomb through unblocked")
	bridge.free()


func _check_aa_interceptor_rules() -> void:
	var bridge: Node = _create_bridge()
	if bridge == null:
		return
	var sk: Dictionary = _setup_close_skirmish(bridge)
	var p0_hub: int = int(sk["p0_hub"])
	var p1_core: int = int(sk["p1_core"])
	var ws: float = float(sk["ws"])

	var e0: Dictionary = _find_entity_by_id(bridge, p0_hub)
	var e1: Dictionary = _find_entity_by_id(bridge, p1_core)
	var d_p1_to_p0: Vector2 = _wrap_delta_2d(e1.get("pos_xz", Vector2.ZERO), e0.get("pos_xz", Vector2.ZERO), ws)
	var ang_toward_p0: float = atan2(d_p1_to_p0.y, d_p1_to_p0.x)

	# P1 deploys an Anti-Air (Flak, type 8) near P1 core, keeping AA at 17..25u from p0_hub (outside 15u AA ring so bait shots can skim edge!)
	var e0_aa_init: Vector2 = e0.get("pos_xz", Vector2.ZERO)
	var aa_ent: Dictionary = {}
	for a_off in [0.0, 0.5, -0.5, 1.0, -1.0, 1.8, -1.8, PI]:
		for pw in [0.14, 0.22, 0.30, 0.38]:
			var blk: Dictionary = bridge.check_aim_block(p1_core, 8, ang_toward_p0 + a_off, pw)
			if bool(blk.get("blocked", false)):
				continue
			var par_arc: Array = bridge.preview_arc(p1_core, 8, ang_toward_p0 + a_off, pw, 32)
			if par_arc.is_empty():
				continue
			var pend: Vector3 = par_arc[par_arc.size() - 1]
			var d_from_p0: float = _wrap_delta_2d(e0_aa_init, Vector2(pend.x, pend.z), ws).length()
			if d_from_p0 < 17.5 or d_from_p0 > 25.0:
				continue
			aa_ent = _launch_and_find_new_entity(bridge, 1, p1_core, 8, ang_toward_p0 + a_off, pw)
			if not aa_ent.is_empty():
				break
		if not aa_ent.is_empty():
			break
	if aa_ent.is_empty():
		_fail("AA test setup: failed to deploy P1 Anti-Air (Flak)")
		bridge.free()
		return

	var aa_id: int = int(aa_ent.get("id", -1))
	var aa_pos: Vector2 = aa_ent.get("pos_xz", Vector2.ZERO)

	# Case 1: High Bomb lob passing right over AA -> AA fires straight-up 34 u/s interceptor, curves 90deg, intercepts mid-air, ZERO beams!
	var bomb_shot: Dictionary = _find_shot_to_target(bridge, p0_hub, 1, aa_pos, ws, 3.0)
	if not bool(bomb_shot["ok"]):
		_fail("AA test: could not aim Bomb at AA (dist=%f)" % float(bomb_shot["dist"]))
		bridge.free()
		return
	_wait_for_player_turn(bridge, 0)
	if not bridge.execute_command({
		"player_id": 0, "kind": 0, "launcher_id": p0_hub, "unit_type": 1,
		"angle_rad": float(bomb_shot["angle"]), "power01": float(bomb_shot["power"]),
	}):
		_fail("AA test: failed to fire Bomb")
		bridge.free()
		return
	var obs_aa: Dictionary = _step_until_aim(bridge, 260, 0.02)
	var init_v: Vector3 = obs_aa["aa_init_vel"]
	if bool(obs_aa["saw_aa_beam"]):
		_fail("AA bug: AA emitted a laser beam instead of interceptor projectile!")
	elif not bool(obs_aa["saw_aa_proj"]):
		_fail("AA bug: AA did not launch an interceptor projectile!")
	elif init_v.y < 33.0 or Vector2(init_v.x, init_v.z).length() > 0.1:
		_fail("AA bug: AA interceptor must launch straight up at ~34 u/s, got vel=%s" % str(init_v))
	elif float(obs_aa["aa_max_horiz_speed"]) < 10.0:
		_fail("AA bug: AA interceptor did not curve horizontally toward target (max_hspd=%f)" % float(obs_aa["aa_max_horiz_speed"]))
	elif not (obs_aa["notices"] as Array).has("INTERCEPTED BY ANTI-AIR"):
		_fail("AA bug: AA interceptor failed to intercept Bomb lob (notices=%s)" % str(obs_aa["notices"]))
	else:
		_pass("AA interceptor verified: 0 beams, straight-up 34u/s -> 90deg curve (hspd=%.1f) -> intercepted Bomb" % float(obs_aa["aa_max_horiz_speed"]))

	# Reset AA cooldown (2 turns for P0)
	for _k in range(3):
		_wait_for_player_turn(bridge, 0)
		var aa_now: Dictionary = _find_entity_by_id(bridge, aa_id)
		if int(aa_now.get("aa_cooldown_cycles", 0)) == 0:
			break
		bridge.execute_command({"player_id": 0, "kind": 1})
		_step_until_aim(bridge, 40, 0.05)

	# Case 2: Bait / fast-edge shot -> sweeps angles/powers from p0_hub to find a Bomb arc that clips the outer 15u AA ring right before impact, triggering AA launch & cooldown yet still hitting ground!
	var e0_pos: Vector2 = _find_entity_by_id(bridge, p0_hub).get("pos_xz", Vector2.ZERO)
	var aa_y: float = float(_find_entity_by_id(bridge, aa_id).get("y", 0.0))
	var dir_to_aa: Vector2 = _wrap_delta_2d(e0_pos, aa_pos, ws).normalized()
	var base_aa_ang: float = atan2(dir_to_aa.y, dir_to_aa.x)
	var edge_shot := {"ok": false}
	var best_score: float = 9999.0
	for side_sign in [1.0, -1.0]:
		for ai in range(0, 42):
			var cand_ang: float = base_aa_ang + side_sign * float(ai) * 0.035
			for pi in range(10, 101, 2):
				var cand_pow: float = float(pi) / 100.0
				var blk: Dictionary = bridge.check_aim_block(p0_hub, 1, cand_ang, cand_pow)
				if bool(blk.get("blocked", false)):
					continue
				var arc: Array = bridge.preview_arc(p0_hub, 1, cand_ang, cand_pow, 64)
				if arc.is_empty():
					continue
				var inside_count: int = 0
				var min_d: float = 9999.0
				for pt3 in arc:
					var d_aa: float = _wrap_delta_2d(Vector2(pt3.x, pt3.z), aa_pos, ws).length()
					min_d = minf(min_d, d_aa)
					if d_aa <= 15.0 and pt3.y > aa_y + 0.75:
						inside_count += 1
				if inside_count >= 2 and inside_count <= 6:
					var score: float = float(inside_count) * 10.0 + (15.0 - min_d)
					if score < best_score:
						best_score = score
						edge_shot = {"ok": true, "angle": cand_ang, "power": cand_pow}
	if bool(edge_shot["ok"]):
		_wait_for_player_turn(bridge, 0)
		if bridge.execute_command({
			"player_id": 0, "kind": 0, "launcher_id": p0_hub, "unit_type": 1,
			"angle_rad": float(edge_shot["angle"]), "power01": float(edge_shot["power"]),
		}):
			var obs_bait: Dictionary = _step_until_aim(bridge, 260, 0.02)
			var aa_after_bait: Dictionary = _find_entity_by_id(bridge, aa_id)
			if bool(obs_bait["saw_aa_proj"]) and not (obs_bait["notices"] as Array).has("INTERCEPTED BY ANTI-AIR") and int(aa_after_bait.get("aa_cooldown_cycles", 0)) > 0:
				_pass("AA bait/slip-through verified: edge shot triggered AA interceptor & cooldown yet still impacted ground")
			else:
				_fail("AA bait test unexpected result: saw_aa=%s notices=%s cd=%d" % [str(obs_bait["saw_aa_proj"]), str(obs_bait["notices"]), int(aa_after_bait.get("aa_cooldown_cycles", 0))])
	else:
		_fail("AA bait test: could not find edge shot skimming 13.6..14.85u from AA")
	bridge.free()


func _check_steep_slope_rejection() -> void:
	var bridge: Node = _create_bridge()
	if bridge == null:
		return
	var ws: float = 144.0
	var core_id: int = -1
	var best_steep := {"ok": false, "ang": 0.0, "pow": 0.5, "relief": 0.0}
	for bid in [3, 1, 6, 0]:
		var cfg: Dictionary = _make_match_config(71000, bid, ws)
		cfg["wind_mode"] = 0
		cfg["turn_time_sec"] = 0
		cfg["treaty_rounds"] = 0
		bridge.start_match(cfg)
		_stockpile_energy(bridge, 40)
		core_id = int((bridge.get_players()[0] as Dictionary).get("core_entity_id", -1))
		if core_id < 0:
			continue
		best_steep = {"ok": false, "ang": 0.0, "pow": 0.5, "relief": 0.0}
		for ai in range(0, 72):
			var ang: float = float(ai) * (TAU / 72.0)
			for pi in range(20, 101, 5):
				var pw: float = float(pi) / 100.0
				var blk: Dictionary = bridge.check_aim_block(core_id, 18, ang, pw)
				if bool(blk.get("blocked", false)):
					continue
				var arc: Array = bridge.preview_arc(core_id, 18, ang, pw, 48)
				if arc.size() < 2:
					continue
				var end3: Vector3 = arc[arc.size() - 1]
				var hc: float = float(bridge.get_terrain_height(end3.x, end3.z))
				if float(bridge.get_liquid_surface(end3.x, end3.z)) > hc + 0.05:
					continue
				var h_min: float = hc
				var h_max: float = hc
				for sx in [-1.05, 1.05]:
					for sz in [-1.05, 1.05]:
						var hn: float = float(bridge.get_terrain_height(end3.x + sx, end3.z + sz))
						h_min = minf(h_min, hn)
						h_max = maxf(h_max, hn)
				var relief: float = h_max - h_min
				if relief > 1.85 and relief > float(best_steep["relief"]):
					best_steep = {"ok": true, "ang": ang, "pow": pw, "relief": relief}
		if bool(best_steep["ok"]):
			break

	if not bool(best_steep["ok"]):
		_fail("Steep slope test: could not find dry cliff target with relief > 1.85u")
		bridge.free()
		return

	var before_count: int = bridge.get_entities().size()
	if not _wait_for_player_turn(bridge, 0):
		_fail("Steep slope test: P0 turn timeout")
		bridge.free()
		return
	var launched: bool = bridge.execute_command({
		"player_id": 0, "kind": 0, "launcher_id": core_id, "unit_type": 18,
		"angle_rad": float(best_steep["ang"]), "power01": float(best_steep["pow"]),
	})
	if not launched:
		_fail("Steep slope test: launch rejected unexpectedly before flight")
		bridge.free()
		return
	var obs: Dictionary = _step_until_aim(bridge, 260, 0.025)
	var after_count: int = bridge.get_entities().size()
	var notices: Array = obs.get("notices", [])
	if after_count > before_count:
		_fail("Steep slope bug: structure placed on cliff relief=%.2fu (entities %d->%d)" % [float(best_steep["relief"]), before_count, after_count])
	elif not notices.has("TERRAIN TOO STEEP - DEPLOYMENT FAILED"):
		_fail("Steep slope test: expected TERRAIN TOO STEEP notice, got %s" % str(notices))
	else:
		_pass("Steep slope rejection verified (relief=%.2fu blocked cleanly)" % float(best_steep["relief"]))
	bridge.free()


func _check_astra_regressions() -> void:
	# 1. GameData::load failure honesty + load_data_from_json (.pck safe)
	var b_data: Node = ClassDB.instantiate("LLSimBridge")
	if b_data == null:
		_fail("Astra regressions: failed to instantiate LLSimBridge")
		return
	var missing_ok: bool = b_data.load_data("nonexistent_dir_xyz_99999")
	if missing_ok:
		_fail("GameData::load returned true for missing directory")
	else:
		_pass("GameData::load honestly returns false on missing directory")
	var fac_txt: String = FileAccess.get_file_as_string("res://data/factions.json")
	var uni_txt: String = FileAccess.get_file_as_string("res://data/units.json")
	if not b_data.load_data_from_json(fac_txt, uni_txt):
		_fail("LLSimBridge.load_data_from_json failed on res://data/*.json")
	else:
		_pass("LLSimBridge.load_data_from_json loaded factions.json + units.json cleanly")

	# 2. Cluster Bomb description says 3 (not 5) + spawns 3 sub-pellets
	var cluster_desc_ok: bool = false
	for d in b_data.get_unit_defs():
		if int(d.get("type", -1)) == 7:
			var desc: String = String(d.get("description", ""))
			if desc.find("3") >= 0 and desc.find("5 scouting") < 0:
				cluster_desc_ok = true
			else:
				_fail("Cluster Bomb description mismatch: '%s'" % desc)
	if cluster_desc_ok:
		_pass("Cluster Bomb description accurately states 3 pellets")

	var cfg_cl: Dictionary = _make_match_config(42111, 0, 144.0)
	cfg_cl["wind_mode"] = 0
	cfg_cl["turn_time_sec"] = 0
	b_data.start_match(cfg_cl)
	var p0_core: int = int((b_data.get_players()[0] as Dictionary).get("core_entity_id", -1))
	var max_alive_pellets: int = 0
	if p0_core >= 0 and b_data.execute_command({
		"player_id": 0, "kind": 0, "launcher_id": p0_core, "unit_type": 7, "angle_rad": 0.4, "power01": 0.65,
	}):
		for _st in range(180):
			b_data.step_sim(1.0 / 60.0)
			var alive_pellets: int = 0
			for pr in b_data.get_projectiles():
				if bool(pr.get("alive", false)) and bool(pr.get("is_cluster_pellet", false)):
					alive_pellets += 1
			max_alive_pellets = maxi(max_alive_pellets, alive_pellets)
			if int(b_data.get_match_state().get("phase", 0)) == 0:
				break
	if max_alive_pellets == 3:
		_pass("Cluster Bomb split verified: spawned exactly 3 live sub-pellets")
	else:
		_fail("Cluster Bomb split expected max 3 live sub-pellets, observed %d" % max_alive_pellets)
	b_data.free()

	# 3. Fixed-timestep 60Hz accumulator determinism across mismatched render FPS (60Hz vs 144Hz)
	var sim_60: Node = _create_bridge()
	var sim_144: Node = _create_bridge()
	if sim_60 != null and sim_144 != null:
		var cfg_det: Dictionary = _make_match_config(91919, 2, 144.0)
		cfg_det["wind_mode"] = 1
		sim_60.start_match(cfg_det)
		sim_144.start_match(cfg_det)
		var core60: int = int((sim_60.get_players()[0] as Dictionary).get("core_entity_id", -1))
		var core144: int = int((sim_144.get_players()[0] as Dictionary).get("core_entity_id", -1))
		sim_60.execute_command({"player_id": 0, "kind": 0, "launcher_id": core60, "unit_type": 1, "angle_rad": 1.1, "power01": 0.55})
		sim_144.execute_command({"player_id": 0, "kind": 0, "launcher_id": core144, "unit_type": 1, "angle_rad": 1.1, "power01": 0.55})
		const FIXED_DT: float = 1.0 / 60.0
		var acc60: float = 0.0
		var acc144: float = 0.0
		var steps60: int = 0
		var steps144: int = 0
		# Advance 3.0 seconds of simulated wall time at 60 FPS vs 144 FPS
		for _f in range(180):
			acc60 += 1.0 / 60.0
			while acc60 >= FIXED_DT - 0.000001:
				sim_60.step_sim(FIXED_DT)
				acc60 -= FIXED_DT
				steps60 += 1
		for _f in range(432):
			acc144 += 1.0 / 144.0
			while acc144 >= FIXED_DT - 0.000001:
				sim_144.step_sim(FIXED_DT)
				acc144 -= FIXED_DT
				steps144 += 1
		while steps144 < steps60:
			sim_144.step_sim(FIXED_DT)
			steps144 += 1
		var h60: int = int(sim_60.compute_state_hash())
		var h144: int = int(sim_144.compute_state_hash())
		if h60 != h144 or steps60 != steps144:
			_fail("Fixed-step determinism mismatch 60Hz vs 144Hz: steps=%d/%d hash=%d/%d" % [steps60, steps144, h60, h144])
		else:
			_pass("Fixed-step 60Hz accumulator determinism verified (60 FPS vs 144 FPS, steps=%d, hash=%d)" % [steps60, h60])
		sim_60.free()
		sim_144.free()

	# 4. Capacitor Redeem (kind=2) with enable_5e_units=true
	var b_cap: Node = _create_bridge()
	if b_cap != null:
		var cfg_cap: Dictionary = _make_match_config(55123, 0, 144.0)
		cfg_cap["wind_mode"] = 0
		cfg_cap["turn_time_sec"] = 0
		cfg_cap["enable_5e_units"] = true
		b_cap.start_match(cfg_cap)
		_stockpile_energy(b_cap, 15)
		var cid0: int = int((b_cap.get_players()[0] as Dictionary).get("core_entity_id", -1))
		var cap_ent: Dictionary = {}
		for ai in range(24):
			var ang: float = float(ai) * (TAU / 24.0)
			if bool(b_cap.check_aim_block(cid0, 22, ang, 0.45).get("blocked", false)):
				continue
			cap_ent = _launch_and_find_new_entity(b_cap, 0, cid0, 22, ang, 0.45)
			if not cap_ent.is_empty():
				break
		if cap_ent.is_empty():
			_fail("Capacitor redeem test: failed to deploy Capacitor with enable_5e_units=true")
		else:
			var cap_id: int = int(cap_ent.get("id", -1))
			# Advance rounds so Capacitor accumulates stored_energy
			for _r in range(4):
				_wait_for_player_turn(b_cap, 0)
				b_cap.execute_command({"player_id": 0, "kind": 1})
				_step_until_aim(b_cap, 40, 0.05)
				_wait_for_player_turn(b_cap, 1)
				b_cap.execute_command({"player_id": 1, "kind": 1})
				_step_until_aim(b_cap, 40, 0.05)
			_wait_for_player_turn(b_cap, 0)
			var cap_before: Dictionary = _find_entity_by_id(b_cap, cap_id)
			var stored_before: int = int(cap_before.get("stored_energy", 0))
			var e_before: int = int((b_cap.get_players()[0] as Dictionary).get("energy", 0))
			if stored_before <= 0:
				_fail("Capacitor did not accumulate stored_energy after 4 rounds (stored=%d)" % stored_before)
			else:
				var red_ok: bool = b_cap.execute_command({"player_id": 0, "kind": 2, "launcher_id": cap_id})
				var cap_after: Dictionary = _find_entity_by_id(b_cap, cap_id)
				var e_after: int = int((b_cap.get_players()[0] as Dictionary).get("energy", 0))
				if not red_ok or e_after != e_before + stored_before or int(cap_after.get("stored_energy", -1)) != 0:
					_fail("Capacitor redeem mismatch: ok=%s e=%d->%d stored=%d->%d" % [str(red_ok), e_before, e_after, stored_before, int(cap_after.get("stored_energy", -1))])
				else:
					_pass("Capacitor redeem (kind=2) verified (+%dE transferred, stored reset to 0)" % stored_before)
		b_cap.free()

	# 5. Siphon Leech energy conservation (drains actual available energy, never conjures free 2E)
	var b_leech: Node = _create_bridge()
	if b_leech != null:
		var sk_l: Dictionary = _setup_close_skirmish(b_leech, true)
		var cur_l: int = int(sk_l["p0_hub"])
		var c1: int = int(sk_l["p1_core"])
		var ws_l: float = float(sk_l["ws"])
		var c1_pos: Vector2 = _find_entity_by_id(b_leech, c1).get("pos_xz", Vector2.ZERO)
		var shot: Dictionary = _find_shot_to_target(b_leech, cur_l, 25, c1_pos, ws_l, 2.0)
		if bool(shot["ok"]):
			# Siphon Leech attaches (leech_turns=2) on impact within 2.25u, then drains min(2, victim.energy) at next beginNewRound()
			_wait_for_player_turn(b_leech, 0)
			if b_leech.execute_command({
				"player_id": 0, "kind": 0, "launcher_id": cur_l, "unit_type": 25,
				"angle_rad": float(shot["angle"]), "power01": float(shot["power"]),
			}):
				var obs_l: Dictionary = _step_until_aim(b_leech, 240, 0.025)
				var round_now: int = int(b_leech.get_match_state().get("round_number", 1))
				var p0_e_pre: int = int((b_leech.get_players()[0] as Dictionary).get("energy", 0))
				var p1_e_pre: int = int((b_leech.get_players()[1] as Dictionary).get("energy", 0))
				# Advance to next round so beginNewRound() executes the Leech drain
				for _t in range(4):
					if int(b_leech.get_match_state().get("round_number", 1)) > round_now:
						break
					var cp: int = int(b_leech.get_match_state().get("current_turn_player", 0))
					b_leech.execute_command({"player_id": cp, "kind": 1})
					_step_until_aim(b_leech, 40, 0.05)
				var p0_e_post: int = int((b_leech.get_players()[0] as Dictionary).get("energy", 0))
				var p1_e_post: int = int((b_leech.get_players()[1] as Dictionary).get("energy", 0))
				var p0_inc: int = p0_e_post - p0_e_pre
				var p1_inc: int = p1_e_post - p1_e_pre
				# Both players have base income 7E/round; Leech shifts exactly `drained` (2E here) from P1 -> P0 so sum == 14E
				if (obs_l["notices"] as Array).has("SIPHON LEECH ATTACHED (2E/GEN)") and p0_inc == 9 and p1_inc == 5 and (p0_inc + p1_inc) == 14:
					_pass("Siphon Leech latch & energy conservation verified (P0 +%dE, P1 +%dE, net sum=14E)" % [p0_inc, p1_inc])
				else:
					_fail("Siphon Leech unexpected result: notices=%s p0_inc=%d p1_inc=%d" % [str(obs_l["notices"]), p0_inc, p1_inc])
			else:
				_fail("Siphon Leech command rejected unexpectedly")
		else:
			_fail("Siphon Leech test: could not target P1 Core within 2.0u from P0 Hub")
		b_leech.free()

	# 6. Centralized Hub-Explosion Chain -> Core Collapse -> GameOver + winner_team
	var b_chain: Node = _create_bridge()
	if b_chain != null:
		var cfg_c: Dictionary = _make_match_config(73321, 0, 144.0)
		cfg_c["wind_mode"] = 0
		cfg_c["turn_time_sec"] = 0
		cfg_c["fog_enabled"] = false
		b_chain.start_match(cfg_c)
		_stockpile_energy(b_chain, 45)
		var core1: int = int((b_chain.get_players()[1] as Dictionary).get("core_entity_id", -1))
		var core1_pos: Vector2 = _find_entity_by_id(b_chain, core1).get("pos_xz", Vector2.ZERO)
		# Step A: P1 builds an intermediate Hub A ~11..15u from Core1
		var hub_a: Dictionary = {}
		for ai in range(24):
			var ang: float = float(ai) * (TAU / 24.0)
			if bool(b_chain.check_aim_block(core1, 18, ang, 0.45).get("blocked", false)):
				continue
			var cand_a: Dictionary = _launch_and_find_new_entity(b_chain, 1, core1, 18, ang, 0.45)
			if not cand_a.is_empty():
				hub_a = cand_a
				break
		# Step B: From Hub A, launch Hub B back toward Core1 so Hub B lands 3.5..7.0u from Core1 (inside Hub's 7.5u blast!)
		var close_hub: Dictionary = {}
		if not hub_a.is_empty():
			var ha_id: int = int(hub_a.get("id", -1))
			var ha_pos: Vector2 = hub_a.get("pos_xz", Vector2.ZERO)
			var dir_back: Vector2 = _wrap_delta_2d(ha_pos, core1_pos, 144.0)
			var ang_back: float = atan2(dir_back.y, dir_back.x)
			for a_off in [0.0, 0.2, -0.2, 0.4, -0.4, 0.65, -0.65]:
				for pw_b in [0.15, 0.22, 0.30, 0.38, 0.46, 0.54]:
					if bool(b_chain.check_aim_block(ha_id, 18, ang_back + a_off, pw_b).get("blocked", false)):
						continue
					var arc_b: Array = b_chain.preview_arc(ha_id, 18, ang_back + a_off, pw_b, 32)
					if arc_b.is_empty():
						continue
					var end_b: Vector3 = arc_b[arc_b.size() - 1]
					var d_b: float = _wrap_delta_2d(core1_pos, Vector2(end_b.x, end_b.z), 144.0).length()
					if d_b < 2.2 or d_b > 7.1:
						continue
					var cand_b: Dictionary = _launch_and_find_new_entity(b_chain, 1, ha_id, 18, ang_back + a_off, pw_b)
					if not cand_b.is_empty():
						var real_d: float = _wrap_delta_2d(core1_pos, cand_b.get("pos_xz", Vector2.ZERO), 144.0).length()
						if real_d <= 7.4:
							close_hub = cand_b
							break
				if not close_hub.is_empty():
					break
		if close_hub.is_empty():
			_fail("Hub-blast chain test: could not deploy Hub within 7.4u of Core1")
		else:
			var ch_id: int = int(close_hub.get("id", -1))
			var ch_pos: Vector2 = close_hub.get("pos_xz", Vector2.ZERO)
			var ha_id2: int = int(hub_a.get("id", -1))
			# Weaken Core1 HP to <= 2 (using 1E Bombs from Hub A), then destroy close_hub (its 3-DMG blast collapses Core1!)
			var safety: int = 0
			while int(_find_entity_by_id(b_chain, core1).get("hp", 0)) > 2 and safety < 8:
				safety += 1
				var sh_c: Dictionary = _find_shot_to_target(b_chain, ha_id2, 1, core1_pos, 144.0, 2.5)
				if not bool(sh_c["ok"]):
					break
				_wait_for_player_turn(b_chain, 1)
				b_chain.execute_command({"player_id": 1, "kind": 0, "launcher_id": ha_id2, "unit_type": 1, "angle_rad": float(sh_c["angle"]), "power01": float(sh_c["power"])})
				_step_until_aim(b_chain, 180, 0.03)
			# Destroy close_hub (4 HP) with two 3E Missiles (3 DMG each) fired from Hub A -> Hub blast collapses Core1!
			var sh_h: Dictionary = _find_shot_to_target(b_chain, ha_id2, 13, ch_pos, 144.0, 2.5)
			if not bool(sh_h["ok"]):
				_fail("Hub-blast chain test: could not target adjacent Hub from Hub A")
			else:
				for _volley in range(2):
					if int(b_chain.get_match_state().get("phase", 0)) == 3:
						break
					if not bool(_find_entity_by_id(b_chain, ch_id).get("alive", false)):
						break
					_wait_for_player_turn(b_chain, 1)
					b_chain.execute_command({"player_id": 1, "kind": 0, "launcher_id": ha_id2, "unit_type": 13, "angle_rad": float(sh_h["angle"]), "power01": float(sh_h["power"])})
					_step_until_aim(b_chain, 220, 0.03)
				var ms_end: Dictionary = b_chain.get_match_state()
				if int(ms_end.get("phase", 0)) == 3 and int(ms_end.get("winner_team", -1)) == 0:
					_pass("Centralized Hub-blast -> Core collapse chain verified (phase=GameOver, winner_team=0)")
				else:
					_fail("Hub-blast chain failed to collapse Core: phase=%d winner_team=%d core_hp=%d hub_alive=%s" % [
						int(ms_end.get("phase", 0)), int(ms_end.get("winner_team", -1)), int(_find_entity_by_id(b_chain, core1).get("hp", -1)), str(_find_entity_by_id(b_chain, ch_id).get("alive", false))
					])
		b_chain.free()

	# 7. BotAI upper-tier personalities (tiers 3..9) + Fog honesty smoke check
	var b_ai: Node = _create_bridge()
	if b_ai != null:
		var cfg_ai: Dictionary = _make_match_config(88442, 1, 144.0)
		cfg_ai["players"][0]["bot_skill"] = 3
		cfg_ai["players"][1]["bot_skill"] = 9
		b_ai.start_match(cfg_ai)
		var ran: int = _advance_bot_turns(b_ai, 8)
		if ran >= 4:
			_pass("BotAI personalities (tier 3 vs tier 9 with fog) executed %d turns cleanly" % ran)
		else:
			_fail("BotAI personalities stalled (ran=%d turns)" % ran)
		b_ai.free()


func _check_redundancy_hub_rules() -> void:
	# 1. Default OFF: launching RedundancyHub (27) or ConnectionLine (28) MUST be rejected
	var b_off: Node = _create_bridge()
	if b_off != null:
		var cfg_off: Dictionary = _make_match_config(61201, 0, 144.0)
		cfg_off["wind_mode"] = 0
		cfg_off["fog_enabled"] = false
		b_off.start_match(cfg_off)
		_stockpile_energy(b_off, 25)
		var c0_off: int = int((b_off.get_players()[0] as Dictionary).get("core_entity_id", -1))
		var can_rh_off: Dictionary = b_off.can_launch_unit(0, c0_off, 27)
		var can_cl_off: Dictionary = b_off.can_launch_unit(0, c0_off, 28)
		if bool(can_rh_off.get("ok", true)) or bool(can_cl_off.get("ok", true)):
			_fail("Redundancy Hub / Connection Line must be blocked when enable_redundancy_hub=false")
		else:
			_pass("Redundancy Hub & Connection Line blocked cleanly when config flag is OFF")
		b_off.free()

	# 2. Enabled ON: build 10E Redundancy Hub + 7E Hub, fire 1E Connection Line to link them, destroy Command Core -> BOTH survive!
	var b: Node = _create_bridge()
	if b == null:
		return
	var cfg: Dictionary = _make_match_config(61202, 0, 144.0)
	cfg["wind_mode"] = 0
	cfg["turn_time_sec"] = 0
	cfg["fog_enabled"] = false
	cfg["enable_redundancy_hub"] = true
	b.start_match(cfg)
	_stockpile_energy(b, 50)
	var ws: float = float(b.get_world_size())
	var core1: int = int((b.get_players()[1] as Dictionary).get("core_entity_id", -1))
	var core1_pos: Vector2 = _find_entity_by_id(b, core1).get("pos_xz", Vector2.ZERO)

	# Verify Core cannot launch ConnectionLine (only RedundancyHub can!)
	_wait_for_player_turn(b, 1)
	if bool(b.can_launch_unit(1, core1, 28).get("ok", true)):
		_fail("CommandCore should NOT be able to launch Connection Line (type=28)")
	else:
		_pass("Connection Line launcher restriction verified (Redundancy Hub only)")

	# P1 builds a 7E Hub (hub_b) AND a 10E Redundancy Hub (rh) far enough apart from Core1 (> 8.5u so Core blast won't hit them)
	var hub_b: Dictionary = {}
	for ai in range(24):
		var ang: float = float(ai) * (TAU / 24.0)
		if bool(b.check_aim_block(core1, 18, ang, 0.52).get("blocked", false)):
			continue
		var cand: Dictionary = _launch_and_find_new_entity(b, 1, core1, 18, ang, 0.52)
		if not cand.is_empty():
			var d_c: float = _wrap_delta_2d(core1_pos, cand.get("pos_xz", Vector2.ZERO), ws).length()
			if d_c >= 8.5:
				hub_b = cand
				break
	if hub_b.is_empty():
		_fail("Redundancy Hub test: could not deploy test Hub >= 8.5u from Core1")
		b.free()
		return

	var hub_b_id: int = int(hub_b.get("id", -1))
	var hub_b_pos: Vector2 = hub_b.get("pos_xz", Vector2.ZERO)
	var ang_b: float = atan2(_wrap_delta_2d(core1_pos, hub_b_pos, ws).y, _wrap_delta_2d(core1_pos, hub_b_pos, ws).x)

	# Build 10E Redundancy Hub (type 27) ~60 deg offset from hub_b, >= 8.5u from Core1 and <= 24u from hub_b
	var rh: Dictionary = {}
	for off_deg in [55.0, -55.0, 75.0, -75.0, 95.0, -95.0, 40.0, -40.0]:
		var ang_r: float = ang_b + deg_to_rad(off_deg)
		for pw_r in [0.55, 0.62, 0.48, 0.70]:
			_stockpile_energy(b, 50)
			if bool(b.check_aim_block(core1, 27, ang_r, pw_r).get("blocked", false)):
				continue
			var cand_r: Dictionary = _launch_and_find_new_entity(b, 1, core1, 27, ang_r, pw_r)
			if not cand_r.is_empty():
				var rpos: Vector2 = cand_r.get("pos_xz", Vector2.ZERO)
				if _wrap_delta_2d(core1_pos, rpos, ws).length() >= 8.5 and _wrap_delta_2d(rpos, hub_b_pos, ws).length() <= 24.0:
					rh = cand_r
					break
		if not rh.is_empty():
			break

	if rh.is_empty():
		_fail("Redundancy Hub test: could not deploy 10E Redundancy Hub")
		b.free()
		return

	var rh_id: int = int(rh.get("id", -1))
	var rh_pos: Vector2 = rh.get("pos_xz", Vector2.ZERO)

	# Fire 1E Connection Line (type 28) from Redundancy Hub -> hub_b!
	var shot_link: Dictionary = _find_shot_to_target(b, rh_id, 28, hub_b_pos, ws, 2.2)
	if not bool(shot_link["ok"]):
		_fail("Redundancy Hub test: could not aim 1E Connection Line onto friendly Hub")
		b.free()
		return
	_wait_for_player_turn(b, 1)
	if not b.execute_command({
		"player_id": 1, "kind": 0, "launcher_id": rh_id, "unit_type": 28,
		"angle_rad": float(shot_link["angle"]), "power01": float(shot_link["power"]),
	}):
		_fail("Redundancy Hub test: 1E Connection Line launch rejected")
		b.free()
		return
	_step_until_aim(b, 220, 0.025)
	var extra_links: Array = b.get_extra_tether_links()
	if extra_links.size() != 1:
		_fail("Redundancy Hub test: expected 1 extra_tether_link after Connection Line, got %d" % extra_links.size())
		b.free()
		return
	_pass("1E Connection Line linked Redundancy Hub -> friendly Hub (extra_tether_links=1)")

	# Destroy Core1 with 3E Missiles fired from hub_b -> P1 MUST STAY ALIVE, both Redundancy Hub & hub_b MUST SURVIVE!
	var sh_core: Dictionary = _find_shot_to_target(b, hub_b_id, 13, core1_pos, ws, 2.2)
	if not bool(sh_core["ok"]):
		_fail("Redundancy Hub test: could not target Core1 from hub_b")
		b.free()
		return
	for _v in range(3):
		if not bool(_find_entity_by_id(b, core1).get("alive", false)):
			break
		_stockpile_energy(b, 50)
		_wait_for_player_turn(b, 1)
		b.execute_command({
			"player_id": 1, "kind": 0, "launcher_id": hub_b_id, "unit_type": 13,
			"angle_rad": float(sh_core["angle"]), "power01": float(sh_core["power"]),
		})
		_step_until_aim(b, 220, 0.025)

	var core_alive_after: bool = bool(_find_entity_by_id(b, core1).get("alive", false))
	var rh_alive_after: bool = bool(_find_entity_by_id(b, rh_id).get("alive", false))
	var hub_b_alive_after: bool = bool(_find_entity_by_id(b, hub_b_id).get("alive", false))
	var p1_alive_after: bool = bool((b.get_players()[1] as Dictionary).get("alive", false))
	var phase_after_core: int = int(b.get_match_state().get("phase", 0))
	if core_alive_after or not rh_alive_after or not hub_b_alive_after or not p1_alive_after or phase_after_core == 3:
		_fail("Redundancy Hub survival failed: core=%s rh=%s hub_b=%s p1_alive=%s phase=%d" % [
			str(core_alive_after), str(rh_alive_after), str(hub_b_alive_after), str(p1_alive_after), phase_after_core
		])
		b.free()
		return
	_pass("Command Core destroyed -> P1 survived via Redundancy Hub AND Connection-Line-linked Hub stayed powered!")

	# Now destroy the Redundancy Hub itself -> P1 has 0 power roots left -> clean GameOver (winner_team=0)!
	var sh_rh: Dictionary = _find_shot_to_target(b, hub_b_id, 13, rh_pos, ws, 2.2)
	if not bool(sh_rh["ok"]):
		_fail("Redundancy Hub test: could not target Redundancy Hub from hub_b")
		b.free()
		return
	for _v2 in range(3):
		if int(b.get_match_state().get("phase", 0)) == 3:
			break
		_stockpile_energy(b, 50)
		_wait_for_player_turn(b, 1)
		b.execute_command({
			"player_id": 1, "kind": 0, "launcher_id": hub_b_id, "unit_type": 13,
			"angle_rad": float(sh_rh["angle"]), "power01": float(sh_rh["power"]),
		})
		_step_until_aim(b, 220, 0.025)
	var ms_final: Dictionary = b.get_match_state()
	if int(ms_final.get("phase", 0)) == 3 and int(ms_final.get("winner_team", -1)) == 0:
		_pass("Final Redundancy Hub destroyed -> clean collapse & GameOver (winner_team=0)")
	else:
		_fail("Expected GameOver after last Redundancy Hub destroyed: phase=%d winner_team=%d" % [
			int(ms_final.get("phase", 0)), int(ms_final.get("winner_team", -1))
		])
	b.free()


func _check_smoke_and_anchor_visuals() -> void:
	if GameSession.see_enemy_health != false:
		_fail("GameSession.see_enemy_health must default to false")
	else:
		_pass("Tactical config see_enemy_health defaults to OFF (smoke estimation mode)")

	var ps: PackedScene = load("res://scenes/units/Hub.tscn") as PackedScene
	if ps == null:
		_fail("Could not load Hub.tscn for smoke/anchor test")
		return
	var uv := ps.instantiate() as UnitVisual
	if uv == null:
		_fail("Hub.tscn root is not UnitVisual")
		return
	root.add_child(uv)
	uv.apply_team_color(Color(0.2, 0.85, 0.45))

	# Full HP -> tier 0 (no smoke)
	uv.update_visual({"type": 18, "hp": 5, "max_hp": 5, "powered": true, "build_anim": 1.0}, 0.016, true)
	var t0: int = uv._last_dmg_tier
	# Light damage (4/5 HP) -> tier 1
	uv.update_visual({"type": 18, "hp": 4, "max_hp": 5, "powered": true, "build_anim": 1.0}, 0.016, true)
	var t1: int = uv._last_dmg_tier
	# Moderate damage (3/5 HP) -> tier 2
	uv.update_visual({"type": 18, "hp": 3, "max_hp": 5, "powered": true, "build_anim": 1.0}, 0.016, true)
	var t2: int = uv._last_dmg_tier
	# Critical damage (1/5 HP) -> tier 3 + embers
	uv.update_visual({"type": 18, "hp": 1, "max_hp": 5, "powered": true, "build_anim": 1.0}, 0.016, true)
	var t3: int = uv._last_dmg_tier
	var embers_on: bool = uv._dmg_embers != null and uv._dmg_embers.emitting
	# Enter black fog (set_in_vision(false)) -> smoke AND embers MUST turn off immediately!
	uv.set_in_vision(false)
	var fog_off_ok: bool = (uv._dmg_smoke != null and not uv._dmg_smoke.emitting and not uv._dmg_smoke.visible) \
		and (uv._dmg_embers != null and not uv._dmg_embers.emitting and not uv._dmg_embers.visible)
	# Re-enter vision -> smoke & embers resume; repair to 5/5 -> tier 0!
	uv.set_in_vision(true)
	var resumed_ok: bool = uv._dmg_smoke != null and uv._dmg_smoke.emitting
	uv.update_visual({"type": 18, "hp": 5, "max_hp": 5, "powered": true, "build_anim": 1.0}, 0.016, true)
	var repaired_ok: bool = uv._last_dmg_tier == 0 and not uv._dmg_smoke.emitting

	if t0 == 0 and t1 == 1 and t2 == 2 and t3 == 3 and embers_on and fog_off_ok and resumed_ok and repaired_ok:
		_pass("Damage-scaled smoke (tiers 0..3 + embers), black-fog suppression, & repair clear verified")
	else:
		_fail("Damage smoke check failed: tiers=%d/%d/%d/%d embers=%s fog_off=%s resumed=%s repaired=%s" % [
			t0, t1, t2, t3, str(embers_on), str(fog_off_ok), str(resumed_ok), str(repaired_ok)
		])

	# Anti-clipping foundation skirt + 3-stage Fabricate & Anchor drill animation
	uv.configure_foundation_anchor(1.52, 0.95, true)
	var started_drill: bool = uv._drill_active and uv._foundation_skirt != null and uv._foundation_skirt.scale.y < 0.1
	for _step in range(60):
		uv.update_visual({"type": 18, "hp": 5, "max_hp": 5, "powered": true, "build_anim": 1.0}, 0.016, false)
	var finished_drill: bool = (not uv._drill_active) and uv._drill_dust_fired and is_equal_approx(uv._foundation_skirt.scale.y, 0.95)
	if started_drill and finished_drill:
		_pass("Anti-clipping FoundationSkirt & 3-stage Fabricate & Anchor drill animation verified")
	else:
		_fail("Foundation anchor/drill failed: started=%s finished=%s dust=%s sy=%f" % [
			str(started_drill), str(finished_drill), str(uv._drill_dust_fired), uv._foundation_skirt.scale.y if uv._foundation_skirt != null else -1.0
		])

	root.remove_child(uv)
	uv.free()


func _check_music_manifest() -> void:
	var manifest: Array = AudioController.load_music_manifest()
	var menu_n: int = 0
	var map_n: int = 0
	var biomes_covered: Dictionary = {}
	for tr in manifest:
		if tr is Dictionary:
			var ctx: String = String((tr as Dictionary).get("context", ""))
			if ctx == "menu":
				menu_n += 1
			elif ctx == "map":
				map_n += 1
				biomes_covered[int((tr as Dictionary).get("biome_id", -1))] = true
	var mbus: int = AudioController.ensure_music_bus()
	if manifest.size() != 45 or menu_n != 3 or map_n != 42 or biomes_covered.size() < 15 or mbus < 0:
		_fail("Music manifest/bus check failed: total=%d menu=%d map=%d biomes=%d bus=%d" % [manifest.size(), menu_n, map_n, biomes_covered.size(), mbus])
	else:
		_pass("45-track Moonbase Commander manifest (3 menu + 42 map across 15 worlds) & Music bus verified")


func _check_map_editor() -> void:
	var b: Node = _create_bridge()
	if b == null:
		return
	# 1. Reset flat, sculpt, snapshot, paint water, add vent, set spawn
	b.editor_reset_flat(2, 108.0, "SMOKE FORGE")
	var ms0: Dictionary = b.get_match_state()
	if int(ms0.get("biome_id", -1)) != 2 or not is_equal_approx(float(ms0.get("world_size", 0.0)), 108.0):
		_fail("MapEditor editor_reset_flat failed: biome=%s ws=%s" % [str(ms0.get("biome_id")), str(ms0.get("world_size"))])
		b.free()
		return
	b.editor_sculpt_profile(54.0, 54.0, 9.0, 3.2, 1)
	var h_peak: float = float(b.get_terrain_height(54.0, 54.0))
	if h_peak < 2.8:
		_fail("MapEditor editor_sculpt_profile did not raise plateau peak (got %.2f)" % h_peak)
		b.free()
		return
	var rc: Dictionary = b.editor_raycast(54.0, 30.0, 54.0, 0.0, -1.0, 0.0)
	var ring_pts: Array = b.editor_sample_ring(54.0, 54.0, 8.0, 32)
	if not bool(rc.get("hit", false)) or absf(float(rc.get("height", -99.0)) - h_peak) > 0.15 or ring_pts.size() != 33 or not bool(b.is_buildable_at(54.0, 54.0)):
		_fail("MapEditor C++ raycast/ring/buildable check failed: hit=%s h=%.2f ring=%d build=%s" % [str(rc.get("hit")), float(rc.get("height", -99.0)), ring_pts.size(), str(b.is_buildable_at(54.0, 54.0))])
		b.free()
		return
	var snap: Dictionary = b.editor_capture_snapshot()
	b.editor_flatten(54.0, 54.0, 6.0, 1.5, 0.85)
	b.editor_smooth(54.0, 54.0, 8.0, 0.5)
	b.editor_paint_water(22.0, 22.0, 7.0, 2.4)
	b.editor_settle_water(32)
	b.editor_add_vent(82.0, 82.0, 3.4, false)
	b.editor_auto_space_spawns(4)
	b.editor_set_spawn(0, 30.0, 70.0)
	var snap_after: Dictionary = b.editor_capture_snapshot()

	var wd_before: float = float(b.get_water_depth(22.0, 22.0))
	var pd_before: float = float(b.get_pool_depth(82.0, 82.0))
	var vents_before: int = (b.get_vents() as Array).size()
	var sp_before: Vector2 = (b.editor_get_spawns() as Array)[0]
	if wd_before <= 0.5 or pd_before <= 0.05 or vents_before != 1 or sp_before.distance_to(Vector2(30.0, 70.0)) > 0.25:
		_fail("MapEditor sculpt/paint/vent/spawn check failed: wd=%.2f pd=%.2f vents=%d sp=%s" % [wd_before, pd_before, vents_before, str(sp_before)])
		b.free()
		return

	# 2. Save -> reset -> Load round-trip verifies heights, waterDepth, poolDepth, vents & spawns
	var tmp_vpath := "user://smoke_editor_test.llmap"
	var tmp_abs: String = ProjectSettings.globalize_path(tmp_vpath)
	if not bool(b.editor_save_map(tmp_abs)):
		_fail("MapEditor editor_save_map failed for %s" % tmp_abs)
		b.free()
		return
	b.editor_reset_flat(0, 144.0, "TEMP CLEAR")
	if not bool(b.editor_load_map(tmp_abs)):
		_fail("MapEditor editor_load_map failed for %s" % tmp_abs)
		DirAccess.remove_absolute(tmp_abs)
		b.free()
		return
	var wd_after: float = float(b.get_water_depth(22.0, 22.0))
	var pd_after: float = float(b.get_pool_depth(82.0, 82.0))
	var vents_after: int = (b.get_vents() as Array).size()
	var sp_after: Vector2 = (b.editor_get_spawns() as Array)[0]
	if absf(wd_after - wd_before) > 0.05 or absf(pd_after - pd_before) > 0.05 or vents_after != 1 or sp_after.distance_to(sp_before) > 0.1:
		_fail("MapEditor save/load mismatch: wd=%.2f/%.2f pd=%.2f/%.2f vents=%d sp=%s" % [wd_before, wd_after, pd_before, pd_after, vents_after, str(sp_after)])
		DirAccess.remove_absolute(tmp_abs)
		b.free()
		return
	_pass("MapEditor terraformer save/load round-trip (heights, water, pools, vents, spawns) verified")

	# 3. Verify binary snapshot Undo & Redo cleanly restore pre-edit and post-edit state
	if not bool(b.editor_restore_snapshot(snap)) or float(b.get_water_depth(22.0, 22.0)) > 0.01 or (b.get_vents() as Array).size() != 0:
		_fail("MapEditor snapshot Undo failed to restore prior state")
		DirAccess.remove_absolute(tmp_abs)
		b.free()
		return
	if not bool(b.editor_restore_snapshot(snap_after)) or absf(float(b.get_water_depth(22.0, 22.0)) - wd_before) > 0.05 or (b.get_vents() as Array).size() != 1:
		_fail("MapEditor snapshot Redo failed to restore edited state")
		DirAccess.remove_absolute(tmp_abs)
		b.free()
		return
	_pass("MapEditor binary snapshot Undo/Redo verified")

	# 4. Verify start_match() loads custom .llmap with custom biome/size/spawn
	var cfg := GameSession.get_default_config()
	cfg["custom_map_path"] = tmp_abs
	b.start_match(cfg)
	var ms_custom: Dictionary = b.get_match_state()
	var core0_pos := Vector2.ZERO
	for e in b.get_entities():
		if int(e.get("owner_id", -1)) == 0 and int(e.get("type", -1)) == 0:
			core0_pos = e.get("pos_xz", Vector2.ZERO)
			break
	DirAccess.remove_absolute(tmp_abs)
	if int(ms_custom.get("biome_id", -1)) != 2 or not is_equal_approx(float(ms_custom.get("world_size", 0.0)), 108.0) or core0_pos.distance_to(Vector2(30.0, 70.0)) > 0.5:
		_fail("Custom map start_match failed: biome=%s ws=%s core0=%s" % [str(ms_custom.get("biome_id")), str(ms_custom.get("world_size")), str(core0_pos)])
	else:
		_pass("Custom .llmap match launch (biome=2, 108u, custom P1 spawn) verified")
	b.free()

	# 5. Verify MapEditor.tscn loads, attaches script cleanly, and runs _ready() in SceneTree
	var ed_scene := load("res://scenes/ui/MapEditor.tscn") as PackedScene
	if ed_scene == null:
		_fail("Could not load res://scenes/ui/MapEditor.tscn")
	else:
		var ed_inst := ed_scene.instantiate()
		if ed_inst == null or ed_inst.get_script() == null:
			_fail("Could not instantiate MapEditor.tscn with valid script")
		else:
			root.add_child(ed_inst)
			var ok_ready: bool = ed_inst.get("_ui_root") != null and ed_inst.get("_radar") != null
			root.remove_child(ed_inst)
			ed_inst.free()
			if ok_ready:
				_pass("Scene load & _ready() OK: res://scenes/ui/MapEditor.tscn")
			else:
				_fail("MapEditor.tscn _ready() did not initialize UI/radar")


func _check_replay_archive() -> void:
	# 1. Deterministic Replay Archive save/load/playback hash verification
	var br: Node = _create_bridge()
	if br != null:
		var rcfg: Dictionary = GameSession.get_default_config()
		rcfg["seed"] = 918273
		rcfg["biome_id"] = 2
		rcfg["world_size"] = 108.0
		br.start_match(rcfg)
		for _t in range(3):
			var ms_r: Dictionary = br.get_match_state()
			var pid_r: int = int(ms_r.get("current_turn_player", 0))
			var l_arr: Array = br.get_valid_launchers(pid_r)
			if not l_arr.is_empty():
				br.execute_command({"player_id": pid_r, "kind": 0, "launcher_id": int(l_arr[0]), "unit_type": 1, "angle_rad": 0.4 + float(_t) * 0.5, "power01": 0.52})
			else:
				br.execute_command({"player_id": pid_r, "kind": 1})
			_step_until_aim(br, 260, 1.0 / 60.0)
		var orig_hash: int = int(br.compute_state_hash())
		var orig_cmds: Array = br.get_replay_commands()
		var rep_path: String = GameSession.save_replay_archive(rcfg, orig_cmds, br.get_match_state(), br.get_players(), orig_hash, "SMOKE REPLAY")
		var loaded_rep: Dictionary = GameSession.load_replay_archive(rep_path)
		if rep_path.is_empty() or loaded_rep.is_empty() or (loaded_rep.get("commands", []) as Array).size() != orig_cmds.size():
			_fail("Replay archive save/load failed: path=%s cmds=%d" % [rep_path, orig_cmds.size()])
		else:
			var br2: Node = _create_bridge()
			br2.start_match(loaded_rep["config"])
			for c in (loaded_rep["commands"] as Array):
				br2.execute_command(c)
				_step_until_aim(br2, 260, 1.0 / 60.0)
			var replay_hash: int = int(br2.compute_state_hash())
			br2.free()
			GameSession.delete_replay_archive(rep_path)
			if replay_hash == orig_hash:
				_pass("Deterministic Replay archive save/load/playback verified (bit-identical hash=%d, cmds=%d)" % [replay_hash, orig_cmds.size()])
			else:
				_fail("Replay hash mismatch: orig=%d replay=%d" % [orig_hash, replay_hash])
		br.free()

	# 2. Verify ReplayTheatre.tscn loads & runs _ready() cleanly in SceneTree
	var rt_scene := load("res://scenes/ui/ReplayTheatre.tscn") as PackedScene
	if rt_scene == null:
		_fail("Could not load res://scenes/ui/ReplayTheatre.tscn")
	else:
		var rt_inst := rt_scene.instantiate()
		if rt_inst == null or rt_inst.get_script() == null:
			_fail("Could not instantiate ReplayTheatre.tscn with valid script")
		else:
			root.add_child(rt_inst)
			var ok_rt: bool = rt_inst.get("_list_vbox") != null and rt_inst.get("_radar") != null
			root.remove_child(rt_inst)
			rt_inst.free()
			if ok_rt:
				_pass("Scene load & _ready() OK: res://scenes/ui/ReplayTheatre.tscn")
			else:
				_fail("ReplayTheatre.tscn _ready() failed to build UI")


var _ran_tests: bool = false


func _process(_delta: float) -> bool:
	if _ran_tests:
		return true
	_ran_tests = true
	print("=== Lunar Lieutenant Headless SmokeTest ===")
	_check_sim_and_biomes()
	_check_emp_and_shield_rules()
	_check_aa_interceptor_rules()
	_check_steep_slope_rejection()
	_check_astra_regressions()
	_check_redundancy_hub_rules()
	_check_smoke_and_anchor_visuals()
	_check_music_manifest()
	_check_map_editor()
	_check_replay_archive()
	_check_determinism()
	_check_scenes()

	if _failures.is_empty():
		print("=== SMOKE_TEST_PASS (0 failures) ===")
		quit(0)
	else:
		printerr("=== SMOKE_TEST_FAIL (%d failures) ===" % _failures.size())
		quit(1)
	return true
