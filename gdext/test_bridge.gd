extends SceneTree

func _init() -> void:
	if not ClassDB.class_exists(&"LLSimBridge"):
		push_error("LLSimBridge class not registered!")
		quit(1)
		return

	var sim = ClassDB.instantiate(&"LLSimBridge")
	var loaded: bool = sim.load_data(ProjectSettings.globalize_path("res://data"))
	print("load_data=", loaded)

	var cfg := {
		"seed": 40812,
		"biome_id": 0,
		"map_type": 0,
		"world_size": 144.0,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"treaty_rounds": 0,
		"fog_enabled": true,
		"players": [
			{"name": "P1", "kind": 0, "faction_id": 0, "color_id": 0, "team": 0, "bot_skill": 1},
			{"name": "BOT", "kind": 1, "faction_id": 1, "color_id": 1, "team": 1, "bot_skill": 1},
			{"name": "OFF1", "kind": 2, "faction_id": 2, "color_id": 2, "team": 2, "bot_skill": 1},
			{"name": "OFF2", "kind": 2, "faction_id": 3, "color_id": 3, "team": 3, "bot_skill": 1}
		]
	}

	sim.start_match(cfg)
	var ws: float = sim.get_world_size()
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var entities: Array = sim.get_entities()
	var defs: Array = sim.get_unit_defs()
	var vents: Array = sim.get_vents()
	print("world_size=", ws, " players=", players.size(), " entities=", entities.size(), " defs=", defs.size(), " vents=", vents.size(), " phase=", ms["phase_name"])

	assert(is_equal_approx(ws, 144.0))
	assert(players.size() == 2)
	assert(entities.size() == 2)
	assert(defs.size() == 29)

	# Verify Capacitor stowed at cost=5 and not buildable, and Mine at cost=3
	var cap_ok := false
	var mine_ok := false
	for d in defs:
		if d["id"] == "capacitor":
			assert(d["cost"] == 5)
			assert(d["buildable"] == false)
			cap_ok = true
		elif d["id"] == "mine":
			assert(d["cost"] == 3)
			assert(d["buildable"] == true)
			mine_ok = true
	assert(cap_ok)
	assert(mine_ok)

	# Verify images
	assert(sim.is_terrain_dirty() == true)
	var hf: Image = sim.get_height_fog_image()
	var liq: Image = sim.get_liquid_image()
	assert(hf != null and hf.get_width() == 128 and hf.get_height() == 128 and hf.get_format() == Image.FORMAT_RGBAF)
	assert(liq != null and liq.get_width() == 128 and liq.get_height() == 128 and liq.get_format() == Image.FORMAT_RGBAF)
	sim.clear_terrain_dirty()
	assert(sim.is_terrain_dirty() == false)
	print("images OK: hf=", hf.get_size(), " fmt=", hf.get_format(), " liq=", liq.get_size(), " fmt=", liq.get_format())

	# Verify aim block & arc & height
	var launchers: Array = sim.get_valid_launchers(0)
	assert(launchers.size() >= 1)
	var lid: int = launchers[0]
	var blk: Dictionary = sim.check_aim_block(lid, 18, 0.5, 0.6)
	var arc: Array = sim.preview_arc(lid, 1, 0.5, 0.6, 20)
	var h0: float = sim.get_terrain_height(10.0, 10.0)
	print("aim_block=", blk["blocked"], " arc_pts=", arc.size(), " h0=", h0)
	assert(arc.size() > 2)

	# Verify Capacitor launch rejected
	var cap_cmd := {"player_id": 0, "kind": 0, "launcher_id": lid, "unit_type": 22, "angle_rad": 0.5, "power01": 0.6}
	assert(sim.execute_command(cap_cmd) == false)

	# Launch Bomb and step
	var bomb_cmd := {"player_id": 0, "kind": 0, "launcher_id": lid, "unit_type": 1, "angle_rad": 0.5, "power01": 0.6}
	assert(sim.execute_command(bomb_cmd) == true)
	for i in range(120):
		sim.step_sim(0.05)
	var hash1: int = sim.compute_state_hash()

	# Determinism check with second instance
	var sim2 = ClassDB.instantiate(&"LLSimBridge")
	sim2.start_match(cfg)
	assert(sim2.execute_command(bomb_cmd) == true)
	for i in range(120):
		sim2.step_sim(0.05)
	var hash2: int = sim2.compute_state_hash()
	print("hash1=", hash1, " hash2=", hash2, " match=", hash1 == hash2)
	assert(hash1 == hash2)

	sim.free()
	sim2.free()
	print("LL_SIM_BRIDGE_SMOKE_PASS")
	quit(0)
