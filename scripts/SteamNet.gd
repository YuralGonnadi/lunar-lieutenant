extends Node

## Phase 2 Steam P2P Lobby & Deterministic Lockstep Manager (GodotSteam GDExtension).
## - Lethal Company-style $0-server Steam Public / Friends-Only Lobbies
## - .pck / game-data SHA-256 mod-hash matching on lobby browse & join
## - Reliable Steam P2P TurnCmd + state-hash verification for 2-4 players (humans + bots)

signal steam_status_changed(available: bool, status_text: String)
signal lobbies_updated(lobbies: Array)
signal lobby_joined_ok(lobby_id: int, is_host: bool)
signal lobby_state_updated(settings: Dictionary, roster: Array)
signal lobby_error(message: String)
signal match_starting(match_config: Dictionary)
signal net_command_received(sender_steam_id: int, seq: int, cmd: Dictionary, expected_hash: int)
signal peer_disconnected(steam_id: int, player_name: String)
signal resync_requested(requester_steam_id: int)
signal resync_received(match_config: Dictionary, commands: Array, host_hash: int)
signal peer_takeover_received(sim_player_id: int, player_name: String)
signal pause_state_received(paused: bool, by_name: String)
signal rematch_received(match_config: Dictionary)

const APP_ID: int = 480
const GAME_TAG: String = "lunar_lieutenant"
const GAME_VERSION: String = "0.2.0"
const P2P_CHANNEL: int = 0
const P2P_SEND_RELIABLE: int = 2
const LOBBY_TYPE_FRIENDS_ONLY: int = 1
const LOBBY_TYPE_PUBLIC: int = 2
const LOBBY_DIST_WORLDWIDE: int = 3
const LOBBY_CMP_EQUAL: int = 0
const LAN_DEFAULT_PORT: int = 7777

var _steam: Object = null
var steam_available: bool = false
var steam_status_text: String = "STEAM NOT INITIALIZED"
var local_steam_id: int = 0
var local_steam_name: String = "COMMANDER"
var local_mod_hash: String = ""

var lan_mode: bool = false
var _enet: ENetMultiplayerPeer = null
var _lan_hello_sent: bool = false

var current_lobby_id: int = 0
var is_host: bool = false
var lobby_settings: Dictionary = {}
var lobby_roster: Array = [] # [{slot, kind(0=Human,1=Bot,2=Off), steam_id, name, faction_id, color_id, team, ready}]

var _online_match_active: bool = false
var _local_player_slot: int = 0
var _sim_pid_to_roster_slot: Dictionary = {} # sim_pid -> lobby_roster index (0..7)
var _roster_slot_to_sim_pid: Dictionary = {} # lobby_roster index -> compacted sim_pid
var _sim_pid_to_steam_id: Dictionary = {}    # sim_pid -> 64-bit steam/enet peer id
var _pending_create: Dictionary = {}
var _cmd_seq: int = 0

const INT64_WIRE_KEYS := {
	"steam_id": true,
	"orig_sender": true,
	"hash": true,
	"expected_hash": true,
	"host_hash": true,
	"lobby_id": true,
	"target_steam_id": true,
}


static func parse_int64(val: Variant, fallback: int = 0) -> int:
	if val is int:
		return val
	if val is String:
		var s: String = (val as String).strip_edges()
		if s.is_valid_int():
			return s.to_int()
		return fallback
	if val is float:
		return int(val)
	return fallback


static func _encode_wire_value(val: Variant) -> Variant:
	if val is Dictionary:
		var out: Dictionary = {}
		for k in (val as Dictionary).keys():
			var ks: String = str(k)
			var v: Variant = (val as Dictionary)[k]
			if INT64_WIRE_KEYS.has(ks) and (v is int or v is String):
				out[ks] = str(v)
			else:
				out[ks] = _encode_wire_value(v)
		return out
	elif val is Array:
		var arr_out: Array = []
		for item in (val as Array):
			arr_out.append(_encode_wire_value(item))
		return arr_out
	return val


static func _decode_wire_value(val: Variant) -> Variant:
	if val is Dictionary:
		var out: Dictionary = {}
		for k in (val as Dictionary).keys():
			var ks: String = str(k)
			var v: Variant = (val as Dictionary)[k]
			if INT64_WIRE_KEYS.has(ks):
				out[ks] = parse_int64(v, 0)
			else:
				out[ks] = _decode_wire_value(v)
		return out
	elif val is Array:
		var arr_out: Array = []
		for item in (val as Array):
			arr_out.append(_decode_wire_value(item))
		return arr_out
	return val


static func encode_packet(msg: Dictionary) -> PackedByteArray:
	return JSON.stringify(_encode_wire_value(msg)).to_utf8_buffer()


static func decode_packet(raw: PackedByteArray) -> Dictionary:
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if parsed is Dictionary:
		return _decode_wire_value(parsed) as Dictionary
	return {}


func _ready() -> void:
	local_mod_hash = compute_mod_hash()
	_init_steam()


func _process(_delta: float) -> void:
	if lan_mode and _enet != null:
		_poll_lan_packets()
	if not steam_available or _steam == null:
		return
	if _steam.has_method("run_callbacks"):
		_steam.run_callbacks()
	_poll_p2p_packets()


func compute_mod_hash() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(GAME_VERSION.to_utf8_buffer())

	for res_path in ["res://data/units.json", "res://data/factions.json", "res://bin/ll_sim.gdextension"]:
		if FileAccess.file_exists(res_path):
			var fa := FileAccess.open(res_path, FileAccess.READ)
			if fa != null:
				ctx.update(fa.get_buffer(fa.get_length()))

	# Include exported .pck and any local mods/*.pck files so modded clients must match
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	var pck_paths: Array[String] = []
	var main_pck: String = exe_dir.path_join("LunarLieutenant.pck")
	if FileAccess.file_exists(main_pck):
		pck_paths.append(main_pck)
	var mods_dir: String = exe_dir.path_join("mods")
	if DirAccess.dir_exists_absolute(mods_dir):
		var d := DirAccess.open(mods_dir)
		if d != null:
			var mod_files: Array[String] = []
			d.list_dir_begin()
			var fn := d.get_next()
			while fn != "":
				if not d.current_is_dir() and fn.to_lower().ends_with(".pck"):
					mod_files.append(mods_dir.path_join(fn))
				fn = d.get_next()
			mod_files.sort()
			pck_paths.append_array(mod_files)

	for pp in pck_paths:
		ctx.update(pp.get_file().to_utf8_buffer())
		var pfa := FileAccess.open(pp, FileAccess.READ)
		if pfa != null:
			var remaining: int = pfa.get_length()
			while remaining > 0:
				var chunk: int = mini(remaining, 65536)
				ctx.update(pfa.get_buffer(chunk))
				remaining -= chunk

	var digest: PackedByteArray = ctx.finish()
	return digest.hex_encode().substr(0, 8).to_upper()


func _init_steam() -> void:
	if DisplayServer.get_name() == "headless":
		steam_available = false
		steam_status_text = "HEADLESS MODE (STEAM P2P STANDBY)"
		return
	if not Engine.has_singleton("Steam"):
		steam_available = false
		steam_status_text = "GODOTSTEAM PLUGIN NOT LOADED"
		return
	_steam = Engine.get_singleton("Steam")
	var res: Variant = _steam.steamInitEx(APP_ID, false)
	var status_code: int = -1
	var verbal: String = ""
	if res is Dictionary:
		status_code = int(res.get("status", -1))
		verbal = str(res.get("verbal", ""))
	if status_code != 0:
		steam_available = false
		steam_status_text = "STEAM OFFLINE (%s)" % (verbal if not verbal.is_empty() else "Launch Steam client")
		steam_status_changed.emit(false, steam_status_text)
		return

	steam_available = true
	local_steam_id = int(_steam.getSteamID())
	local_steam_name = str(_steam.getPersonaName())
	steam_status_text = "STEAM ONLINE // %s" % local_steam_name

	_connect_steam_signal("lobby_created", _on_lobby_created)
	_connect_steam_signal("lobby_match_list", _on_lobby_match_list)
	_connect_steam_signal("lobby_joined", _on_lobby_joined)
	_connect_steam_signal("lobby_chat_update", _on_lobby_chat_update)
	_connect_steam_signal("p2p_session_request", _on_p2p_session_request)
	_connect_steam_signal("p2p_session_connect_fail", _on_p2p_session_connect_fail)
	steam_status_changed.emit(true, steam_status_text)


func _connect_steam_signal(sig_name: String, cb: Callable) -> void:
	if _steam != null and _steam.has_signal(sig_name) and not _steam.is_connected(sig_name, cb):
		_steam.connect(sig_name, cb)


func is_online_match() -> bool:
	return _online_match_active and (current_lobby_id != 0 or lan_mode)


func get_local_player_slot() -> int:
	return _local_player_slot


func get_sim_pid_for_steam_id(sid: int) -> int:
	for pid in _sim_pid_to_steam_id.keys():
		if int(_sim_pid_to_steam_id[pid]) == sid:
			return int(pid)
	return -1


func get_steam_id_for_sim_pid(sim_pid: int) -> int:
	return int(_sim_pid_to_steam_id.get(sim_pid, 0))


func get_roster_slot_for_sim_pid(sim_pid: int) -> int:
	return int(_sim_pid_to_roster_slot.get(sim_pid, -1))


func next_seq() -> int:
	_cmd_seq += 1
	return _cmd_seq


func sync_seq(applied_seq: int) -> void:
	if applied_seq > _cmd_seq:
		_cmd_seq = applied_seq


func end_online_match() -> void:
	_online_match_active = false
	_cmd_seq = 0
	_sim_pid_to_roster_slot.clear()
	_roster_slot_to_sim_pid.clear()
	_sim_pid_to_steam_id.clear()


func create_lobby(lobby_name: String, max_players: int, is_public: bool, settings: Dictionary) -> void:
	if not steam_available or _steam == null:
		lobby_error.emit(steam_status_text)
		return
	leave_lobby()
	_pending_create = settings.duplicate(true)
	_pending_create["lobby_name"] = lobby_name.strip_edges() if not lobby_name.strip_edges().is_empty() else ("%s's Sector" % local_steam_name)
	_pending_create["max_players"] = clampi(max_players, 2, 8)
	_pending_create["is_public"] = is_public
	var ltype: int = LOBBY_TYPE_PUBLIC if is_public else LOBBY_TYPE_FRIENDS_ONLY
	_steam.createLobby(ltype, clampi(max_players, 2, 8))


func refresh_public_lobbies() -> void:
	if not steam_available or _steam == null:
		lobbies_updated.emit([])
		return
	_steam.addRequestLobbyListStringFilter("game", GAME_TAG, LOBBY_CMP_EQUAL)
	_steam.addRequestLobbyListDistanceFilter(LOBBY_DIST_WORLDWIDE)
	_steam.requestLobbyList()


func join_lobby(lobby_id: int) -> void:
	if not steam_available or _steam == null:
		lobby_error.emit(steam_status_text)
		return
	var remote_hash: String = str(_steam.getLobbyData(lobby_id, "mod_hash")).strip_edges()
	if not remote_hash.is_empty() and remote_hash != local_mod_hash:
		lobby_error.emit("MOD / .PCK HASH MISMATCH (Host: %s vs Local: %s)" % [remote_hash, local_mod_hash])
		return
	leave_lobby()
	_steam.joinLobby(lobby_id)


func host_lan_lobby(lobby_name: String, max_players: int, settings: Dictionary, port: int = LAN_DEFAULT_PORT) -> void:
	leave_lobby()
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, clampi(max_players, 2, 8))
	if err != OK:
		lobby_error.emit("Failed to host LAN server on port %d (err=%d)" % [port, err])
		return
	_enet = peer
	_enet.peer_disconnected.connect(_on_lan_peer_disconnected)
	lan_mode = true
	is_host = true
	current_lobby_id = port
	local_steam_id = 1
	var host_label: String = local_steam_name if (steam_available and not local_steam_name.is_empty()) else "HOST"
	lobby_settings = {
		"lobby_name": lobby_name.strip_edges() if not lobby_name.strip_edges().is_empty() else ("%s's LAN Sector" % host_label),
		"max_players": clampi(max_players, 2, 8),
		"is_public": false,
		"biome_id": int(settings.get("biome_id", 0)),
		"map_type": int(settings.get("map_type", 0)),
		"world_size": float(settings.get("world_size", 144.0)),
		"treaty_rounds": int(settings.get("treaty_rounds", 0)),
		"fog_enabled": bool(settings.get("fog_enabled", true)),
		"bot_skill": int(settings.get("bot_skill", 1)),
		"enable_5e_units": bool(settings.get("enable_5e_units", GameSession.enable_5e_units)),
		"geothermal_vents": bool(settings.get("geothermal_vents", GameSession.geothermal_vents)),
		"shield_panel_destruction": bool(settings.get("shield_panel_destruction", GameSession.shield_panel_destruction)),
		"destructible_shield_pylons": bool(settings.get("destructible_shield_pylons", GameSession.destructible_shield_pylons)),
	}
	lobby_roster.clear()
	for i in range(8):
		if i == 0:
			lobby_roster.append({
				"slot": 0, "kind": 0, "steam_id": 1,
				"name": "%s (HOST)" % host_label, "faction_id": 0, "color_id": 0, "team": 0, "bot_skill": 1, "ready": true
			})
		else:
			var max_p: int = int(lobby_settings["max_players"])
			var b_tier: int = clampi(i * 2, 0, 9)
			var b_name: String = String(GameConstants.BOT_ROSTER[b_tier]["name"])
			lobby_roster.append({
				"slot": i, "kind": (1 if i == 1 else (2 if i >= max_p else 1)), "steam_id": 0,
				"name": b_name if i < max_p else "CLOSED",
				"faction_id": i % 4, "color_id": i % 8, "team": i % 8, "bot_skill": b_tier, "ready": true
			})
	lobby_joined_ok.emit(port, true)
	lobby_state_updated.emit(lobby_settings, lobby_roster)


func join_lan_lobby(host_ip: String = "127.0.0.1", port: int = LAN_DEFAULT_PORT) -> void:
	leave_lobby()
	var ip: String = host_ip.strip_edges()
	if ip.is_empty():
		ip = "127.0.0.1"
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(ip, port)
	if err != OK:
		lobby_error.emit("Failed to connect to LAN host %s:%d (err=%d)" % [ip, port, err])
		return
	_enet = peer
	_enet.peer_disconnected.connect(_on_lan_peer_disconnected)
	lan_mode = true
	is_host = false
	_lan_hello_sent = false
	current_lobby_id = port


func leave_lobby() -> void:
	var was_lan: bool = lan_mode
	var prev_lobby_id: int = current_lobby_id
	_online_match_active = false
	_cmd_seq = 0
	_sim_pid_to_roster_slot.clear()
	_roster_slot_to_sim_pid.clear()
	_sim_pid_to_steam_id.clear()
	if was_lan and _enet != null:
		if is_host:
			for m in lobby_roster:
				var sid: int = int(m.get("steam_id", 0))
				if sid != 0 and sid != local_steam_id:
					_send_p2p(sid, {"t": "leave", "steam_id": local_steam_id})
		elif _enet.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_send_p2p(1, {"t": "leave", "steam_id": local_steam_id})
		_enet.close()
		_enet = null
	lan_mode = false
	_lan_hello_sent = false
	if not was_lan and steam_available and _steam != null and prev_lobby_id != 0:
		for m in lobby_roster:
			var sid: int = int(m.get("steam_id", 0))
			if sid != 0 and sid != local_steam_id:
				_send_p2p(sid, {"t": "leave", "steam_id": local_steam_id})
				_steam.closeP2PSessionWithUser(sid)
		_steam.leaveLobby(prev_lobby_id)
	current_lobby_id = 0
	is_host = false
	lobby_roster.clear()
	lobby_settings.clear()


func update_host_settings(settings: Dictionary) -> void:
	if not is_host or current_lobby_id == 0:
		return
	for k in settings.keys():
		lobby_settings[k] = settings[k]
	_sync_lobby_metadata()
	_broadcast_lobby_state()
	lobby_state_updated.emit(lobby_settings, lobby_roster)


func is_color_taken(color_id: int, exclude_slot: int) -> bool:
	for i in range(lobby_roster.size()):
		if i == exclude_slot:
			continue
		var r: Dictionary = lobby_roster[i]
		var active: bool = int(r.get("steam_id", 0)) != 0 or int(r.get("kind", 2)) != 2
		if active and int(r.get("color_id", 0)) == color_id:
			return true
	return false


func first_free_color(exclude_slot: int) -> int:
	for ci in range(8):
		if not is_color_taken(ci, exclude_slot):
			return ci
	return exclude_slot % 8


func set_slot_config(slot_idx: int, faction_id: int, color_id: int, team: int, ready: bool) -> void:
	if current_lobby_id == 0:
		return
	if is_host:
		if slot_idx >= 0 and slot_idx < lobby_roster.size():
			lobby_roster[slot_idx]["faction_id"] = faction_id % 4
			if not is_color_taken(color_id % 8, slot_idx):
				lobby_roster[slot_idx]["color_id"] = color_id % 8
			lobby_roster[slot_idx]["team"] = team % 8
			lobby_roster[slot_idx]["ready"] = ready
			_broadcast_lobby_state()
			lobby_state_updated.emit(lobby_settings, lobby_roster)
	else:
		var host_sid: int = _get_host_steam_id()
		if host_sid != 0:
			_send_p2p(host_sid, {
				"t": "slot_cfg",
				"faction_id": faction_id % 4,
				"color_id": color_id % 8,
				"team": team % 8,
				"ready": ready,
			})


func set_slot_bot(slot_idx: int, tier: int, bot_name: String) -> void:
	if not is_host or current_lobby_id == 0:
		return
	if slot_idx <= 0 or slot_idx >= lobby_roster.size():
		return
	var row: Dictionary = lobby_roster[slot_idx]
	if int(row.get("steam_id", 0)) != 0:
		return
	row["kind"] = 1
	row["bot_skill"] = clampi(tier, 0, 9)
	row["name"] = bot_name
	if is_color_taken(int(row.get("color_id", slot_idx)), slot_idx):
		row["color_id"] = first_free_color(slot_idx)
	_broadcast_lobby_state()
	lobby_state_updated.emit(lobby_settings, lobby_roster)


func toggle_slot_bot(slot_idx: int) -> void:
	if not is_host or current_lobby_id == 0:
		return
	if slot_idx <= 0 or slot_idx >= lobby_roster.size():
		return
	var row: Dictionary = lobby_roster[slot_idx]
	if int(row.get("steam_id", 0)) != 0:
		return # Occupied by a connected human
	var cur_kind: int = int(row.get("kind", 1))
	row["kind"] = 2 if cur_kind == 1 else 1 # Toggle Bot <-> Off
	if int(row["kind"]) == 1:
		var b_tier: int = clampi(int(row.get("bot_skill", 1)), 0, 9)
		row["name"] = String(GameConstants.BOT_ROSTER[b_tier]["name"])
		if is_color_taken(int(row.get("color_id", slot_idx)), slot_idx):
			row["color_id"] = first_free_color(slot_idx)
	else:
		row["name"] = "OPEN SLOT %d" % (slot_idx + 1)
	_broadcast_lobby_state()
	lobby_state_updated.emit(lobby_settings, lobby_roster)


func launch_online_match() -> void:
	if not is_host or current_lobby_id == 0:
		return
	var active_players: Array = []
	for i in range(lobby_roster.size()):
		var r: Dictionary = lobby_roster[i]
		var sid: int = int(r.get("steam_id", 0))
		var k: int = 0 if sid != 0 else int(r.get("kind", 2))
		if k == 2 and i < 2:
			k = 1 # Guarantee at least 2 active players
		active_players.append({
			"name": str(r.get("name", "COMMANDER %d" % (i + 1))),
			"kind": k,
			"faction_id": int(r.get("faction_id", i % 4)),
			"color_id": int(r.get("color_id", i % 8)),
			"team": int(r.get("team", i % 8)),
			"bot_skill": int(r.get("bot_skill", lobby_settings.get("bot_skill", 1))),
			"roster_slot": i,
			"steam_id": sid,
		})

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var match_cfg: Dictionary = {
		"seed": rng.randi_range(1000, 999999),
		"biome_id": int(lobby_settings.get("biome_id", 0)),
		"map_type": int(lobby_settings.get("map_type", 0)),
		"world_size": float(lobby_settings.get("world_size", 144.0)),
		"wind_mode": 1,
		"turn_time_sec": 60,
		"fog_enabled": bool(lobby_settings.get("fog_enabled", true)),
		"treaty_rounds": int(lobby_settings.get("treaty_rounds", 0)),
		"enable_5e_units": bool(lobby_settings.get("enable_5e_units", GameSession.enable_5e_units)),
		"geothermal_vents": bool(lobby_settings.get("geothermal_vents", GameSession.geothermal_vents)),
		"shield_panel_destruction": bool(lobby_settings.get("shield_panel_destruction", GameSession.shield_panel_destruction)),
		"destructible_shield_pylons": bool(lobby_settings.get("destructible_shield_pylons", GameSession.destructible_shield_pylons)),
		"players": active_players,
		"online_p2p": true,
	}
	if not lan_mode and steam_available and _steam != null:
		_steam.setLobbyData(current_lobby_id, "state", "IN_GAME")
	_broadcast_all_peers({"t": "start_match", "config": match_cfg})
	_start_match_local(match_cfg)


func broadcast_command(seq: int, cmd: Dictionary, state_hash: int) -> void:
	if not is_online_match():
		return
	var msg: Dictionary = {
		"t": "cmd",
		"seq": seq,
		"orig_sender": local_steam_id,
		"cmd": cmd,
		"hash": state_hash,
	}
	if lan_mode and not is_host:
		_send_p2p(1, msg)
	else:
		_broadcast_all_peers(msg)


func request_resync() -> void:
	if not is_online_match() or is_host:
		return
	var host_sid: int = _get_host_steam_id()
	if host_sid != 0:
		_send_p2p(host_sid, {"t": "resync_req"})


func send_resync(target_steam_id: int, match_cfg: Dictionary, commands: Array, host_hash: int) -> void:
	if not is_online_match() or not is_host:
		return
	_send_p2p(target_steam_id, {
		"t": "resync_cmds",
		"config": match_cfg,
		"commands": commands,
		"host_hash": host_hash,
	})


func broadcast_peer_takeover(sim_player_id: int, player_name: String) -> void:
	if not is_online_match() or not is_host:
		return
	_sim_pid_to_steam_id[sim_player_id] = 0
	_broadcast_all_peers({
		"t": "peer_takeover",
		"sim_player_id": sim_player_id,
		"player_name": player_name,
	})


func broadcast_pause_state(paused: bool, by_name: String) -> void:
	if not is_online_match() or not is_host:
		return
	_broadcast_all_peers({
		"t": "pause_state",
		"paused": paused,
		"by_name": by_name,
	})


func broadcast_rematch(match_cfg: Dictionary) -> void:
	if not is_online_match() or not is_host:
		return
	_cmd_seq = 0
	_broadcast_all_peers({
		"t": "rematch",
		"config": match_cfg,
	})


func _rebuild_sim_slot_maps(match_cfg: Dictionary) -> void:
	_sim_pid_to_roster_slot.clear()
	_roster_slot_to_sim_pid.clear()
	_sim_pid_to_steam_id.clear()
	_local_player_slot = 0
	var plist: Array = match_cfg.get("players", [])
	var sim_idx: int = 0
	for i in range(plist.size()):
		var p: Dictionary = plist[i]
		var k: int = int(p.get("kind", 2))
		if k >= 2: # Off slot — skipped by C++ GameState::startMatch()!
			continue
		var sid: int = parse_int64(p.get("steam_id", 0), 0)
		var rslot: int = int(p.get("roster_slot", i))
		_sim_pid_to_roster_slot[sim_idx] = rslot
		_roster_slot_to_sim_pid[rslot] = sim_idx
		_sim_pid_to_steam_id[sim_idx] = sid
		if sid != 0 and sid == local_steam_id:
			_local_player_slot = sim_idx
		sim_idx += 1


func _start_match_local(match_cfg: Dictionary) -> void:
	_online_match_active = true
	_cmd_seq = 0
	_rebuild_sim_slot_maps(match_cfg)
	GameSession.set_match_config(match_cfg)
	match_starting.emit(match_cfg)


func _on_lobby_created(connect_status: int, lobby_id: int) -> void:
	if connect_status != 1:
		lobby_error.emit("Failed to create Steam Lobby (status=%d)" % connect_status)
		return
	current_lobby_id = lobby_id
	is_host = true
	lobby_settings = {
		"lobby_name": _pending_create.get("lobby_name", "%s's Sector" % local_steam_name),
		"max_players": int(_pending_create.get("max_players", 4)),
		"is_public": bool(_pending_create.get("is_public", true)),
		"biome_id": int(_pending_create.get("biome_id", 0)),
		"map_type": int(_pending_create.get("map_type", 0)),
		"world_size": float(_pending_create.get("world_size", 144.0)),
		"treaty_rounds": int(_pending_create.get("treaty_rounds", 0)),
		"fog_enabled": bool(_pending_create.get("fog_enabled", true)),
		"bot_skill": int(_pending_create.get("bot_skill", 1)),
		"enable_5e_units": bool(_pending_create.get("enable_5e_units", GameSession.enable_5e_units)),
		"geothermal_vents": bool(_pending_create.get("geothermal_vents", GameSession.geothermal_vents)),
		"shield_panel_destruction": bool(_pending_create.get("shield_panel_destruction", GameSession.shield_panel_destruction)),
		"destructible_shield_pylons": bool(_pending_create.get("destructible_shield_pylons", GameSession.destructible_shield_pylons)),
	}
	lobby_roster.clear()
	for i in range(8):
		if i == 0:
			lobby_roster.append({
				"slot": 0, "kind": 0, "steam_id": local_steam_id,
				"name": local_steam_name, "faction_id": 0, "color_id": 0, "team": 0, "bot_skill": 1, "ready": true
			})
		else:
			var max_p: int = int(lobby_settings["max_players"])
			var b_tier: int = clampi(i * 2, 0, 9)
			var b_name: String = String(GameConstants.BOT_ROSTER[b_tier]["name"])
			lobby_roster.append({
				"slot": i, "kind": (1 if i == 1 else (2 if i >= max_p else 1)), "steam_id": 0,
				"name": b_name if i < max_p else "CLOSED",
				"faction_id": i % 4, "color_id": i % 8, "team": i % 8, "bot_skill": b_tier, "ready": true
			})
	_sync_lobby_metadata()
	lobby_joined_ok.emit(lobby_id, true)
	lobby_state_updated.emit(lobby_settings, lobby_roster)


func _sync_lobby_metadata() -> void:
	if not steam_available or _steam == null or current_lobby_id == 0 or not is_host:
		return
	_steam.setLobbyData(current_lobby_id, "game", GAME_TAG)
	_steam.setLobbyData(current_lobby_id, "version", GAME_VERSION)
	_steam.setLobbyData(current_lobby_id, "mod_hash", local_mod_hash)
	_steam.setLobbyData(current_lobby_id, "name", str(lobby_settings.get("lobby_name", "Lunar Lobby")))
	_steam.setLobbyData(current_lobby_id, "host_name", local_steam_name)
	_steam.setLobbyData(current_lobby_id, "biome", str(int(lobby_settings.get("biome_id", 0))))
	_steam.setLobbyData(current_lobby_id, "world_size", str(int(lobby_settings.get("world_size", 144.0))))
	_steam.setLobbyData(current_lobby_id, "state", "WAITING")


func _on_lobby_match_list(lobbies: Array) -> void:
	var parsed: Array = []
	for lid_var in lobbies:
		var lid: int = int(lid_var)
		var lhash: String = str(_steam.getLobbyData(lid, "mod_hash"))
		var lver: String = str(_steam.getLobbyData(lid, "version"))
		parsed.append({
			"lobby_id": lid,
			"name": str(_steam.getLobbyData(lid, "name")),
			"host_name": str(_steam.getLobbyData(lid, "host_name")),
			"member_count": int(_steam.getNumLobbyMembers(lid)),
			"max_members": int(_steam.getLobbyMemberLimit(lid)),
			"mod_hash": lhash,
			"version": lver,
			"hash_match": (lhash == local_mod_hash and (lver.is_empty() or lver == GAME_VERSION)),
			"biome_id": int(str(_steam.getLobbyData(lid, "biome")).to_int()),
			"world_size": int(str(_steam.getLobbyData(lid, "world_size")).to_int()),
			"state": str(_steam.getLobbyData(lid, "state")),
		})
	lobbies_updated.emit(parsed)


func _on_lobby_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != 1:
		lobby_error.emit("Could not join Steam Lobby (code=%d)" % response)
		return
	current_lobby_id = lobby_id
	var owner_id: int = int(_steam.getLobbyOwner(lobby_id))
	is_host = (owner_id == local_steam_id)
	if not is_host:
		var remote_hash: String = str(_steam.getLobbyData(lobby_id, "mod_hash")).strip_edges()
		if not remote_hash.is_empty() and remote_hash != local_mod_hash:
			var err_msg := "MOD / .PCK HASH MISMATCH (Host: %s vs Local: %s)" % [remote_hash, local_mod_hash]
			leave_lobby()
			lobby_error.emit(err_msg)
			return
		lobby_joined_ok.emit(lobby_id, false)
		_send_p2p(owner_id, {
			"t": "hello",
			"name": local_steam_name,
			"mod_hash": local_mod_hash,
		})


func _on_lobby_chat_update(lobby_id: int, changed_id: int, _making_id: int, chat_state: int) -> void:
	if lobby_id != current_lobby_id or changed_id == local_steam_id:
		return
	# 2=Left, 4=Disconnected, 8=Kicked, 16=Banned
	if (chat_state & (2 | 4 | 8 | 16)) != 0:
		var pname: String = "Commander"
		for i in range(lobby_roster.size()):
			if int(lobby_roster[i].get("steam_id", 0)) == changed_id:
				pname = str(lobby_roster[i].get("name", "Commander"))
				if not _online_match_active and is_host:
					lobby_roster[i]["steam_id"] = 0
					lobby_roster[i]["kind"] = 1
					lobby_roster[i]["name"] = "BOT %d" % (i + 1)
		if is_host and not _online_match_active:
			_broadcast_lobby_state()
			lobby_state_updated.emit(lobby_settings, lobby_roster)
		if _online_match_active:
			peer_disconnected.emit(changed_id, pname)


func _on_p2p_session_request(remote_id: int) -> void:
	if _steam != null and current_lobby_id != 0:
		_steam.acceptP2PSessionWithUser(remote_id)


func _on_p2p_session_connect_fail(remote_id: int, session_error: int) -> void:
	if _online_match_active:
		peer_disconnected.emit(remote_id, "Peer (%d)" % session_error)


func _get_host_steam_id() -> int:
	if lan_mode:
		return 1
	if _steam == null or current_lobby_id == 0:
		return 0
	return int(_steam.getLobbyOwner(current_lobby_id))


func _send_p2p(target_steam_id: int, msg: Dictionary) -> void:
	if target_steam_id == 0 or target_steam_id == local_steam_id:
		return
	var raw: PackedByteArray = encode_packet(msg)
	if lan_mode and _enet != null:
		_enet.set_target_peer(target_steam_id)
		_enet.put_packet(raw)
		return
	if not steam_available or _steam == null:
		return
	_steam.sendP2PPacket(target_steam_id, raw, P2P_SEND_RELIABLE, P2P_CHANNEL)


func _broadcast_all_peers(msg: Dictionary) -> void:
	for r in lobby_roster:
		var sid: int = int(r.get("steam_id", 0))
		if sid != 0 and sid != local_steam_id:
			_send_p2p(sid, msg)


func _broadcast_lobby_state() -> void:
	_broadcast_all_peers({"t": "lobby_state", "settings": lobby_settings, "roster": lobby_roster})


func _poll_lan_packets() -> void:
	if _enet == null:
		return
	_enet.poll()
	if not is_host and not _lan_hello_sent and _enet.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_lan_hello_sent = true
		local_steam_id = _enet.get_unique_id()
		var peer_label: String = "%s #%d" % [local_steam_name if not local_steam_name.is_empty() else "PLAYER", local_steam_id % 1000]
		_send_p2p(1, {"t": "hello", "mod_hash": local_mod_hash, "name": peer_label})
		lobby_joined_ok.emit(current_lobby_id, false)
	for _guard in range(64):
		if _enet == null or _enet.get_available_packet_count() <= 0:
			break
		var sender: int = _enet.get_packet_peer()
		var data: PackedByteArray = _enet.get_packet()
		if data.is_empty():
			continue
		var parsed: Dictionary = decode_packet(data)
		if not parsed.is_empty():
			_handle_packet(sender, parsed)


func _on_lan_peer_disconnected(peer_id: int) -> void:
	for i in range(lobby_roster.size()):
		if int(lobby_roster[i].get("steam_id", 0)) == peer_id:
			var pname: String = str(lobby_roster[i].get("name", "Peer"))
			peer_disconnected.emit(peer_id, pname)
			if is_host:
				lobby_roster[i]["steam_id"] = 0
				lobby_roster[i]["kind"] = 1
				lobby_roster[i]["name"] = "BOT %d" % (i + 1)
				_broadcast_lobby_state()
				lobby_state_updated.emit(lobby_settings, lobby_roster)
			break


func _poll_p2p_packets() -> void:
	for _guard in range(64):
		var sz: int = int(_steam.getAvailableP2PPacketSize(P2P_CHANNEL))
		if sz <= 0:
			break
		var pkt: Variant = _steam.readP2PPacket(sz, P2P_CHANNEL)
		if not (pkt is Dictionary):
			break
		var sender: int = int(pkt.get("remote_steam_id", pkt.get("steam_id_remote", 0)))
		var data: PackedByteArray = pkt.get("data", PackedByteArray())
		if data.is_empty():
			continue
		var parsed: Dictionary = decode_packet(data)
		if not parsed.is_empty():
			_handle_packet(sender, parsed)


func _handle_packet(sender: int, msg: Dictionary) -> void:
	var ptype: String = str(msg.get("t", ""))
	if ptype == "hello" and is_host:
		var remote_hash: String = str(msg.get("mod_hash", ""))
		if remote_hash != local_mod_hash:
			_send_p2p(sender, {"t": "reject", "reason": "MOD / .PCK HASH MISMATCH"})
			return
		var pname: String = str(msg.get("name", "Commander"))
		var assigned := false
		for r in lobby_roster:
			if int(r.get("steam_id", 0)) == sender:
				r["name"] = pname
				assigned = true
				break
		if not assigned:
			var max_p: int = int(lobby_settings.get("max_players", 8))
			for i in range(1, mini(max_p, lobby_roster.size())):
				if int(lobby_roster[i].get("steam_id", 0)) == 0:
					lobby_roster[i]["steam_id"] = sender
					lobby_roster[i]["kind"] = 0
					lobby_roster[i]["name"] = pname
					if is_color_taken(int(lobby_roster[i].get("color_id", i)), i):
						lobby_roster[i]["color_id"] = first_free_color(i)
					lobby_roster[i]["ready"] = true
					assigned = true
					break
		if not assigned:
			_send_p2p(sender, {"t": "reject", "reason": "LOBBY FULL"})
			return
		_broadcast_lobby_state()
		lobby_state_updated.emit(lobby_settings, lobby_roster)

	elif ptype == "reject":
		var reason: String = str(msg.get("reason", "Connection rejected"))
		leave_lobby()
		lobby_error.emit(reason)

	elif ptype == "slot_cfg" and is_host:
		for i in range(lobby_roster.size()):
			var r: Dictionary = lobby_roster[i]
			if int(r.get("steam_id", 0)) == sender:
				r["faction_id"] = int(msg.get("faction_id", r["faction_id"])) % 4
				var req_col: int = int(msg.get("color_id", r["color_id"])) % 8
				if not is_color_taken(req_col, i):
					r["color_id"] = req_col
				r["team"] = int(msg.get("team", r["team"])) % 8
				r["ready"] = bool(msg.get("ready", true))
				break
		_broadcast_lobby_state()
		lobby_state_updated.emit(lobby_settings, lobby_roster)

	elif ptype == "lobby_state" and not is_host:
		if sender != _get_host_steam_id():
			return
		lobby_settings = msg.get("settings", {}).duplicate(true)
		lobby_roster = msg.get("roster", []).duplicate(true)
		lobby_state_updated.emit(lobby_settings, lobby_roster)

	elif ptype == "start_match" and not is_host:
		if sender != _get_host_steam_id():
			push_warning("Ignored start_match from non-host peer %d" % sender)
			return
		var mcfg: Dictionary = msg.get("config", {})
		_start_match_local(mcfg)

	elif ptype == "cmd":
		var seq: int = int(msg.get("seq", 0))
		var cmd: Dictionary = msg.get("cmd", {})
		var expected_hash: int = parse_int64(msg.get("hash", 0), 0)
		var orig_sender: int = sender
		if lan_mode:
			if is_host:
				# Host relays client command to all other LAN peers, preserving the verified original sender!
				var relayed: Dictionary = msg.duplicate(true)
				relayed["orig_sender"] = sender
				for r in lobby_roster:
					var sid: int = parse_int64(r.get("steam_id", 0), 0)
					if sid != 0 and sid != local_steam_id and sid != sender:
						_send_p2p(sid, relayed)
			else:
				# In LAN star topology, all relayed packets arrive from host (peer 1).
				if sender != _get_host_steam_id():
					return
				orig_sender = parse_int64(msg.get("orig_sender", sender), sender)
		net_command_received.emit(orig_sender, seq, cmd, expected_hash)

	elif ptype == "resync_req" and is_host:
		resync_requested.emit(sender)

	elif ptype == "resync_cmds" and not is_host:
		if sender != _get_host_steam_id():
			return
		var rcfg: Dictionary = msg.get("config", {})
		var rcmds: Array = msg.get("commands", [])
		var rhash: int = parse_int64(msg.get("host_hash", 0), 0)
		resync_received.emit(rcfg, rcmds, rhash)

	elif ptype == "peer_takeover" and not is_host:
		if sender != _get_host_steam_id():
			return
		var spid: int = int(msg.get("sim_player_id", -1))
		var pname: String = str(msg.get("player_name", "Peer"))
		if spid >= 0:
			_sim_pid_to_steam_id[spid] = 0
		peer_takeover_received.emit(spid, pname)

	elif ptype == "pause_state" and not is_host:
		if sender != _get_host_steam_id():
			return
		pause_state_received.emit(bool(msg.get("paused", false)), str(msg.get("by_name", "HOST")))

	elif ptype == "rematch" and not is_host:
		if sender != _get_host_steam_id():
			return
		var mcfg: Dictionary = msg.get("config", {})
		_cmd_seq = 0
		_rebuild_sim_slot_maps(mcfg)
		GameSession.set_match_config(mcfg)
		rematch_received.emit(mcfg)

	elif ptype == "leave":
		var left_sid: int = parse_int64(msg.get("steam_id", sender), sender)
		if left_sid != 0 and left_sid != local_steam_id:
			_on_lan_peer_disconnected(left_sid)
