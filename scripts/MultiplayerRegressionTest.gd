extends SceneTree

## Automated headless multiplayer & lockstep regression test for Lunar Lieutenant.
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path <project_dir> --script res://scripts/MultiplayerRegressionTest.gd

const SteamNetScript := preload("res://scripts/SteamNet.gd")

var _failures: Array[String] = []


func _fail(msg: String) -> void:
	_failures.append(msg)
	printerr("[MP TEST FAIL] " + msg)


func _pass(msg: String) -> void:
	print("[MP TEST OK]   " + msg)


func _new_sim() -> Node:
	var bridge: Node = ClassDB.instantiate("LLSimBridge")
	var fac_txt: String = FileAccess.get_file_as_string("res://data/factions.json")
	var uni_txt: String = FileAccess.get_file_as_string("res://data/units.json")
	if not bridge.load_data_from_json(fac_txt, uni_txt):
		_fail("Failed to load sim data from JSON")
	return bridge


func _test_int64_packet_roundtrip() -> void:
	var big_steam_id: int = 76561198987654321
	var neg_hash: int = -8234567890123456789
	var pos_hash: int = 8987654321098765431
	var orig := {
		"type": "cmd",
		"seq": 42,
		"steam_id": big_steam_id,
		"orig_sender": big_steam_id + 17,
		"hash": neg_hash,
		"expected_hash": pos_hash,
		"lobby_id": 109775241098765432,
		"cmd": {
			"player_id": 1,
			"kind": 0,
			"launcher_id": 3,
			"unit_type": 1,
			"angle_rad": 1.25,
			"power01": 0.6,
		}
	}
	var bytes: PackedByteArray = SteamNetScript.encode_packet(orig)
	var decoded: Dictionary = SteamNetScript.decode_packet(bytes)
	if int(decoded.get("steam_id", 0)) != big_steam_id:
		_fail("64-bit steam_id precision lost: got %d expected %d" % [int(decoded.get("steam_id", 0)), big_steam_id])
	elif int(decoded.get("orig_sender", 0)) != big_steam_id + 17:
		_fail("64-bit orig_sender precision lost: got %d" % int(decoded.get("orig_sender", 0)))
	elif int(decoded.get("hash", 0)) != neg_hash:
		_fail("64-bit negative hash precision lost: got %d expected %d" % [int(decoded.get("hash", 0)), neg_hash])
	elif int(decoded.get("expected_hash", 0)) != pos_hash:
		_fail("64-bit positive hash precision lost: got %d expected %d" % [int(decoded.get("expected_hash", 0)), pos_hash])
	elif int(decoded.get("lobby_id", 0)) != 109775241098765432:
		_fail("64-bit lobby_id precision lost: got %d" % int(decoded.get("lobby_id", 0)))
	else:
		_pass("64-bit Steam ID & state hash JSON wire round-trip verified (zero float64 truncation)")


func _test_compacted_off_slot_mapping() -> void:
	var net: Node = SteamNetScript.new()
	net.local_steam_id = 76561198000000002
	net.lobby_roster = [
		{"slot": 0, "name": "HOST", "kind": 0, "steam_id": 76561198000000001, "faction_id": 0, "color_id": 0, "team": 0, "bot_skill": 1, "ready": true},
		{"slot": 1, "name": "EMPTY", "kind": 2, "steam_id": 0, "faction_id": 1, "color_id": 1, "team": 1, "bot_skill": 1, "ready": false},
		{"slot": 2, "name": "PEER2", "kind": 0, "steam_id": 76561198000000002, "faction_id": 2, "color_id": 2, "team": 2, "bot_skill": 1, "ready": true},
		{"slot": 3, "name": "BOT3", "kind": 1, "steam_id": 0, "faction_id": 3, "color_id": 3, "team": 3, "bot_skill": 4, "ready": true},
	]
	net.lobby_settings["enable_5e_units"] = true
	net.lobby_settings["geothermal_vents"] = true
	var cfg_map := {"players": net.lobby_roster}
	net._rebuild_sim_slot_maps(cfg_map)

	var sim_pid: int = net.get_local_player_slot()
	var owner_of_pid1: int = net.get_steam_id_for_sim_pid(1)
	var roster_of_pid1: int = net.get_roster_slot_for_sim_pid(1)
	var owner_of_bot: int = net.get_steam_id_for_sim_pid(2)
	if sim_pid != 1 or owner_of_pid1 != 76561198000000002 or roster_of_pid1 != 2 or owner_of_bot != 0:
		_fail("Compacted Off-slot mapping failed: sim_pid=%d owner1=%d roster1=%d bot_owner=%d" % [sim_pid, owner_of_pid1, roster_of_pid1, owner_of_bot])
	else:
		_pass("Compacted Off-slot mapping verified (roster slot 2 -> sim_pid 1, bot at slot 3 -> sim_pid 2)")

	# Verify leave_lobby() cleans LAN state without touching Steam
	net.lan_mode = true
	net.current_lobby_id = 12345
	net.leave_lobby()
	if net.lan_mode or net.current_lobby_id != 0 or not net.lobby_roster.is_empty():
		_fail("leave_lobby() failed to reset LAN state cleanly")
	else:
		_pass("leave_lobby() LAN teardown order verified")
	net.free()


func _pump_peers(peers: Array, ticks: int, sleep_ms: int = 8) -> void:
	for _t in range(ticks):
		for p in peers:
			p._process(0.016)
		OS.delay_msec(sleep_ms)


func _test_three_peer_lan_lockstep_and_resync() -> void:
	var host: Node = SteamNetScript.new()
	var c1: Node = SteamNetScript.new()
	var c2: Node = SteamNetScript.new()
	host.name = "HostNet"
	c1.name = "Client1Net"
	c2.name = "Client2Net"
	root.add_child(host)
	root.add_child(c1)
	root.add_child(c2)

	var peers: Array = [host, c1, c2]
	var test_port: int = 17843
	host.local_steam_name = "HOST_ONE"
	c1.local_steam_name = "PEER_ONE"
	c2.local_steam_name = "PEER_TWO"
	host.host_lan_lobby("REGRESSION_LAN", 4, {
		"biome_id": 0,
		"world_size": 144.0,
		"wind_mode": 0,
		"turn_time_sec": 60,
		"fog_enabled": true,
		"treaty_rounds": 0,
		"enable_5e_units": true,
		"geothermal_vents": true,
	}, test_port)
	c1.join_lan_lobby("127.0.0.1", test_port)
	c2.join_lan_lobby("127.0.0.1", test_port)
	_pump_peers(peers, 60, 10)

	var joined_humans: int = 0
	for sl in host.lobby_roster:
		if int(sl.get("kind", 2)) == 0 and int(sl.get("steam_id", 0)) > 0:
			joined_humans += 1
	if joined_humans != 3:
		_fail("3-peer LAN lobby failed to seat all 3 peers (seated=%d)" % joined_humans)
		for p in peers:
			p.leave_lobby()
			root.remove_child(p)
			p.free()
		return
	_pass("3-peer localhost ENet LAN connected & seated all 3 players")

	# Verify Host-only option changes propagate live (biome, map_type, world_size, wind_mode, turn_time_sec, unit_overrides)
	# and non-host update_host_settings() calls are strictly ignored
	host.update_host_settings({
		"biome_id": 2,
		"map_type": -1,
		"world_size": 192.0,
		"wind_mode": 2,
		"turn_time_sec": 30,
		"treaty_rounds": 3,
		"unit_overrides": {"bomb": {"cost": 2}},
	})
	_pump_peers(peers, 25, 8)
	c1.update_host_settings({"biome_id": 5, "world_size": 84.0, "wind_mode": 0})
	_pump_peers(peers, 15, 8)
	if int(c1.lobby_settings.get("biome_id", -1)) != 2 or int(c2.lobby_settings.get("wind_mode", -1)) != 2 or \
	   int(c1.lobby_settings.get("turn_time_sec", -1)) != 30 or float(c2.lobby_settings.get("world_size", 0.0)) != 192.0 or \
	   int((c1.lobby_settings.get("unit_overrides", {}) as Dictionary).get("bomb", {}).get("cost", 0)) != 2 or \
	   int(host.lobby_settings.get("biome_id", -1)) != 2:
		_fail("Host-only settings sync failed: host=%s c1=%s c2=%s" % [str(host.lobby_settings), str(c1.lobby_settings), str(c2.lobby_settings)])
	else:
		_pass("Host-only MatchSetup options (planet/random-map/size/wind/clock/overrides) synced live & non-host edits blocked")
	# Restore standard test settings before lockstep sim
	host.update_host_settings({
		"biome_id": 0, "map_type": 0, "world_size": 144.0, "wind_mode": 0, "turn_time_sec": 60, "treaty_rounds": 0, "unit_overrides": {}
	})
	_pump_peers(peers, 20, 8)

	# Capture match_starting configs on all 3 peers
	var started_cfgs: Dictionary = {}
	host.match_starting.connect(func(cfg: Dictionary): started_cfgs["host"] = cfg)
	c1.match_starting.connect(func(cfg: Dictionary): started_cfgs["c1"] = cfg)
	c2.match_starting.connect(func(cfg: Dictionary): started_cfgs["c2"] = cfg)

	# Capture relayed commands, resyncs, takeovers, pause, rematch
	var recv_cmds: Dictionary = {"host": [], "c1": [], "c2": []}
	host.net_command_received.connect(func(sender: int, seq_v: int, cmd: Dictionary, h: int): recv_cmds["host"].append({"sender": sender, "cmd": cmd, "seq": seq_v, "hash": h}))
	c1.net_command_received.connect(func(sender: int, seq_v: int, cmd: Dictionary, h: int): recv_cmds["c1"].append({"sender": sender, "cmd": cmd, "seq": seq_v, "hash": h}))
	c2.net_command_received.connect(func(sender: int, seq_v: int, cmd: Dictionary, h: int): recv_cmds["c2"].append({"sender": sender, "cmd": cmd, "seq": seq_v, "hash": h}))

	var resync_reqs: Array = []
	host.resync_requested.connect(func(from_id: int): resync_reqs.append({"from": from_id}))
	var resync_recv: Array = []
	c2.resync_received.connect(func(cfg_r: Dictionary, cmds: Array, host_h: int): resync_recv.append({"cfg": cfg_r, "cmds": cmds, "hash": host_h}))

	var takeovers: Array = []
	c1.peer_takeover_received.connect(func(pid: int, pname: String): takeovers.append({"pid": pid, "name": pname}))
	var pauses: Array = []
	c1.pause_state_received.connect(func(paused: bool, by_name: String): pauses.append({"paused": paused, "by": by_name}))
	var rematches: Array = []
	c1.rematch_received.connect(func(rem_cfg: Dictionary): rematches.append(rem_cfg))

	host.launch_online_match()
	_pump_peers(peers, 35, 10)

	if started_cfgs.size() != 3:
		_fail("Not all 3 peers received match_starting (count=%d)" % started_cfgs.size())
		for p in peers:
			p.leave_lobby()
			root.remove_child(p)
			p.free()
		return

	var cfg_h: Dictionary = started_cfgs["host"]
	var cfg_1: Dictionary = started_cfgs["c1"]
	var cfg_2: Dictionary = started_cfgs["c2"]
	if not bool(cfg_1.get("enable_5e_units", false)) or not bool(cfg_1.get("geothermal_vents", false)):
		_fail("match_starting failed to propagate enable_5e_units / geothermal_vents to clients")
	elif int(cfg_h.get("seed", -1)) != int(cfg_1.get("seed", -2)) or int(cfg_h.get("seed", -1)) != int(cfg_2.get("seed", -3)):
		_fail("match_starting seed mismatch across peers")
	else:
		_pass("3-peer match_starting propagated identical seed, enable_5e_units=true, geothermal_vents=true")

	# Start 3 independent LLSimBridge instances
	var sim_h: Node = _new_sim()
	var sim_1: Node = _new_sim()
	var sim_2: Node = _new_sim()
	sim_h.set_auto_timeout_enabled(false)
	sim_1.set_auto_timeout_enabled(false)
	sim_2.set_auto_timeout_enabled(false)
	sim_h.start_match(cfg_h)
	sim_1.start_match(cfg_1)
	sim_2.start_match(cfg_2)

	var h0_h: int = int(sim_h.compute_state_hash())
	var h0_1: int = int(sim_1.compute_state_hash())
	var h0_2: int = int(sim_2.compute_state_hash())
	if h0_h != h0_1 or h0_h != h0_2:
		_fail("Initial 3-peer sim hash mismatch: host=%d c1=%d c2=%d" % [h0_h, h0_1, h0_2])
	else:
		_pass("All 3 peers booted to bit-identical initial state hash (%d)" % h0_h)

	# Determine which peer owns current_turn_player (advance via EndTurn until it's c2's turn so we specifically test Client2 -> Host -> Client1 relay!)
	var seq: int = 1
	var sim_by_net := {host: sim_h, c1: sim_1, c2: sim_2}
	var key_by_net := {host: "host", c1: "c1", c2: "c2"}
	var c2_pid: int = c2.get_local_player_slot()
	var c2_relayed_ok: bool = false

	for _turn_i in range(4):
		var cur_pid: int = int(sim_h.get_match_state().get("current_turn_player", 0))
		var actor_net: Node = host
		if c1.get_local_player_slot() == cur_pid:
			actor_net = c1
		elif c2.get_local_player_slot() == cur_pid:
			actor_net = c2

		var actor_sim: Node = sim_by_net[actor_net]
		var cmd: Dictionary = {"seq": seq, "player_id": cur_pid, "kind": 1}
		if cur_pid == c2_pid:
			# Client 2 fires a real 1E Bomb so ProjectileFlight + explosion + crater happen in lockstep!
			var lid: int = int((actor_sim.get_players()[cur_pid] as Dictionary).get("core_entity_id", -1))
			cmd = {"seq": seq, "player_id": cur_pid, "kind": 0, "launcher_id": lid, "unit_type": 1, "angle_rad": 0.75, "power01": 0.45}

		actor_sim.execute_command(cmd)
		var post_h: int = int(actor_sim.compute_state_hash())
		actor_net.broadcast_command(seq, cmd, post_h)
		_pump_peers(peers, 25, 8)

		# Apply received command on the other 2 peers, validating orig_sender!
		for peer_net in peers:
			if peer_net == actor_net:
				continue
			var pk: String = key_by_net[peer_net]
			var q: Array = recv_cmds[pk]
			if q.is_empty():
				_fail("Peer %s did not receive cmd seq=%d from actor pid=%d" % [pk, seq, cur_pid])
				continue
			var item: Dictionary = q.pop_front()
			var expected_sender: int = peer_net.get_steam_id_for_sim_pid(cur_pid)
			if expected_sender == 0:
				expected_sender = peer_net._get_host_steam_id() # Bot turn is executed and broadcast by Host
			if int(item["sender"]) != expected_sender:
				_fail("Relay orig_sender spoof/overwrite on %s: got %d expected %d (actor pid=%d)" % [pk, int(item["sender"]), expected_sender, cur_pid])
			elif actor_net == c2 and peer_net == c1:
				c2_relayed_ok = true
			var psim: Node = sim_by_net[peer_net]
			if not psim.execute_command(item["cmd"]):
				_fail("Peer %s failed execute_command seq=%d" % [pk, seq])

		# Step all 3 sims at fixed 60Hz until Aim phase
		for _step in range(260):
			var all_aim: bool = true
			for psim in [sim_h, sim_1, sim_2]:
				if int(psim.get_match_state().get("phase", 0)) != 0:
					psim.step_sim(1.0 / 60.0)
					all_aim = false
			if all_aim:
				break
		seq += 1

	var hf_h: int = int(sim_h.compute_state_hash())
	var hf_1: int = int(sim_1.compute_state_hash())
	var hf_2: int = int(sim_2.compute_state_hash())
	if not c2_relayed_ok:
		_fail("Did not verify Client 2 -> Host -> Client 1 relay preserving orig_sender")
	else:
		_pass("3-peer LAN relay preserved Client 2 orig_sender across Host -> Client 1 hop")

	if hf_h != hf_1 or hf_h != hf_2:
		_fail("Post-lockstep 3-peer state hash mismatch: host=%d c1=%d c2=%d" % [hf_h, hf_1, hf_2])
	else:
		_pass("3-peer lockstep state hashes bit-identical after Bomb launch & turns (%d)" % hf_h)

	# Test command-log resync: deliberately corrupt sim_2, request resync, replay host log -> exact match!
	sim_2.step_sim(0.5)
	c2.request_resync()
	_pump_peers(peers, 25, 8)
	if resync_reqs.is_empty():
		_fail("Host did not receive resync_requested from Client 2")
	else:
		var host_log: Array = sim_h.get_replay_commands()
		host.send_resync(int(resync_reqs[0]["from"]), cfg_h, host_log, int(sim_h.compute_state_hash()))
		_pump_peers(peers, 25, 8)
		if resync_recv.is_empty():
			_fail("Client 2 did not receive resync_cmds from Host")
		else:
			sim_2.start_match(resync_recv[0]["cfg"])
			for rcmd in (resync_recv[0]["cmds"] as Array):
				sim_2.execute_command(rcmd)
				for _st in range(260):
					if int(sim_2.get_match_state().get("phase", 0)) == 0:
						break
					sim_2.step_sim(1.0 / 60.0)
			var h_resynced: int = int(sim_2.compute_state_hash())
			if h_resynced != int(sim_h.compute_state_hash()):
				_fail("Command-log resync hash mismatch: client=%d host=%d" % [h_resynced, int(sim_h.compute_state_hash())])
			else:
				_pass("Command-log resync recovered diverged Client 2 to exact Host hash (%d, cmds=%d)" % [h_resynced, host_log.size()])

	# Test peer_takeover (Bot takeover), pause_state, and rematch broadcasts
	var rem_cfg := cfg_h.duplicate(true)
	rem_cfg["seed"] = 998877
	host.broadcast_peer_takeover(c2_pid, "PEER_TWO")
	host.broadcast_pause_state(true, "HOST_ONE")
	host.broadcast_rematch(rem_cfg)
	_pump_peers(peers, 25, 8)
	sim_1.set_player_kind(c2_pid, 1)
	if takeovers.size() == 1 and int(takeovers[0]["pid"]) == c2_pid and String(takeovers[0]["name"]) == "PEER_TWO" and \
	   pauses.size() == 1 and bool(pauses[0]["paused"]) == true and \
	   rematches.size() == 1 and int((rematches[0] as Dictionary).get("seed", 0)) == 998877 and \
	   int((sim_1.get_players()[c2_pid] as Dictionary).get("kind", 0)) == 1:
		_pass("Host-authoritative peer_takeover (Bot), pause_state, and rematch broadcasts verified")
	else:
		_fail("Host control broadcasts failed: takeovers=%s pauses=%s rematches=%s" % [str(takeovers), str(pauses), str(rematches)])

	sim_h.free()
	sim_1.free()
	sim_2.free()
	for p in peers:
		p.leave_lobby()
		root.remove_child(p)
		p.free()


func _test_reconnect_grace_period() -> void:
	var host: Node = SteamNetScript.new()
	var c1: Node = SteamNetScript.new()
	host.name = "ReconnHostNet"
	c1.name = "ReconnClient1Net"
	root.add_child(host)
	root.add_child(c1)

	var test_port: int = 17845
	host.local_steam_name = "HOST_REC"
	c1.local_steam_name = "PEER_REC"
	host.host_lan_lobby("RECONNECT_TEST", 4, {
		"biome_id": 0, "world_size": 144.0, "wind_mode": 0, "turn_time_sec": 60, "fog_enabled": false,
	}, test_port)
	c1.join_lan_lobby("127.0.0.1", test_port)
	_pump_peers([host, c1], 50, 10)

	var started_box: Dictionary = {}
	host.match_starting.connect(func(cfg: Dictionary): started_box["cfg"] = cfg)
	var reconn_events: Array = []
	host.reconnect_state_changed.connect(func(active: bool, pname: String, rem: float, is_hl: bool):
		reconn_events.append({"active": active, "name": pname, "rem": rem, "hl": is_hl})
	)
	var peer_reconn: Array = []
	host.peer_reconnected.connect(func(sid: int, spid: int, pname: String):
		peer_reconn.append({"sid": sid, "spid": spid, "name": pname})
	)
	var finalized_dc: Array = []
	host.peer_disconnected.connect(func(sid: int, pname: String):
		finalized_dc.append({"sid": sid, "name": pname, "resolved_spid": host.get_sim_pid_for_steam_id(sid)})
	)

	host.launch_online_match()
	_pump_peers([host, c1], 30, 10)
	if not started_box.has("cfg"):
		_fail("Reconnect test failed to launch match")
		host.leave_lobby()
		c1.leave_lobby()
		root.remove_child(host)
		root.remove_child(c1)
		host.free()
		c1.free()
		return
	var started_cfg: Dictionary = started_box["cfg"]

	# 1) Client 1 drops mid-match -> Host MUST hold 90s reconnect grace (NOT immediate Bot takeover!)
	c1.leave_lobby()
	_pump_peers([host], 35, 10)
	if not host.is_waiting_reconnect() or not finalized_dc.is_empty():
		_fail("Expected 90s reconnect grace on mid-match disconnect (waiting=%s dc=%d)" % [str(host.is_waiting_reconnect()), finalized_dc.size()])
	else:
		_pass("Mid-match peer disconnect entered 90s reconnect grace without premature Bot takeover")

	# 2) Client 1 reconnects mid-match as a fresh ENet client -> Host re-seats & emits peer_reconnected!
	var c1_rejoin: Node = SteamNetScript.new()
	c1_rejoin.name = "ReconnClientRejoinNet"
	c1_rejoin.local_steam_name = "PEER_REC"
	root.add_child(c1_rejoin)
	c1_rejoin.join_lan_lobby("127.0.0.1", test_port)
	_pump_peers([host, c1_rejoin], 50, 10)

	if peer_reconn.size() != 1 or host.is_waiting_reconnect():
		_fail("Mid-match peer rejoin failed (peer_reconn=%d waiting=%s)" % [peer_reconn.size(), str(host.is_waiting_reconnect())])
	else:
		var rec_sid: int = int(peer_reconn[0]["sid"])
		var rec_spid: int = int(peer_reconn[0]["spid"])
		# Host sends resync payload with updated steam_id -> rejoining client boots & stores pending resync!
		var sync_cfg: Dictionary = started_cfg.duplicate(true)
		var rslot: int = host.get_roster_slot_for_sim_pid(rec_spid)
		if rslot >= 0 and rslot < (sync_cfg["players"] as Array).size():
			(sync_cfg["players"] as Array)[rslot]["steam_id"] = rec_sid
		host.send_resync(rec_sid, sync_cfg, [], 12345)
		_pump_peers([host, c1_rejoin], 30, 10)
		var pending: Dictionary = c1_rejoin.consume_pending_resync()
		if pending.is_empty() or not c1_rejoin.is_online_match() or c1_rejoin.get_local_player_slot() != rec_spid:
			_fail("Reconnected client failed to cache pending resync or restore sim_pid (slot=%d expected=%d)" % [c1_rejoin.get_local_player_slot(), rec_spid])
		else:
			_pass("Mid-match peer reconnect & pending resync handoff verified (restored sim_pid=%d)" % rec_spid)

	# 3) Disconnect again and verify Host force_skip_reconnect() resolves sim_pid cleanly for Bot takeover!
	c1_rejoin.leave_lobby()
	_pump_peers([host], 35, 10)
	host.force_skip_reconnect()
	if host.is_waiting_reconnect() or finalized_dc.size() != 1 or int(finalized_dc[0]["resolved_spid"]) < 0:
		_fail("force_skip_reconnect() failed to finalize disconnect cleanly (dc=%s waiting=%s)" % [str(finalized_dc), str(host.is_waiting_reconnect())])
	else:
		_pass("Host force_skip_reconnect() cleanly finalized disconnect with valid sim_pid=%d for Bot takeover" % int(finalized_dc[0]["resolved_spid"]))

	c1_rejoin.leave_lobby()
	host.leave_lobby()
	root.remove_child(c1_rejoin)
	root.remove_child(c1)
	root.remove_child(host)
	c1_rejoin.free()
	c1.free()
	host.free()


func _init() -> void:
	print("=== Lunar Lieutenant Headless Multiplayer Regression Test ===")
	_test_int64_packet_roundtrip()
	_test_compacted_off_slot_mapping()
	_test_three_peer_lan_lockstep_and_resync()
	_test_reconnect_grace_period()

	if _failures.is_empty():
		print("=== MULTIPLAYER_TEST_PASS (0 failures) ===")
		quit(0)
	else:
		printerr("=== MULTIPLAYER_TEST_FAIL (%d failures) ===" % _failures.size())
		quit(1)
