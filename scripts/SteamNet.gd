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
signal reconnect_state_changed(active: bool, player_name: String, remaining_sec: float, is_host_lost: bool)
signal peer_reconnected(steam_id: int, sim_player_id: int, player_name: String)
signal host_disconnected_timeout()

const APP_ID: int = 480
const GAME_TAG: String = "lunar_lieutenant"
const GAME_VERSION: String = "0.2.1"
const RECONNECT_GRACE_SEC: float = 90.0
const P2P_CHANNEL: int = 0
const P2P_SEND_RELIABLE: int = 2
const LOBBY_TYPE_FRIENDS_ONLY: int = 1
const LOBBY_TYPE_PUBLIC: int = 2
const LOBBY_DIST_WORLDWIDE: int = 3
const LOBBY_CMP_EQUAL: int = 0
const LAN_DEFAULT_PORT: int = 7777
const HASH_CHUNK_BYTES: int = 1048576
const RESYNC_SINGLE_MAX_BYTES: int = 65536
const RESYNC_CHUNK_CHARS: int = 49152
const RESYNC_MAX_CHUNKS: int = 1024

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
var _reconnecting_peers: Dictionary = {} # sim_pid -> {steam_id, roster_slot, name, base_name, remaining, last_int_sec}
var _remote_reconnect_name: String = ""
var _remote_reconnect_rem: float = -1.0
var _remote_reconnect_last_sec: int = -1
var _host_lost_timer: float = -1.0
var _host_lost_last_sec: int = -1
var _pending_connect_lobby_id: int = 0
var _pending_resync: Dictionary = {}
var _resync_chunk_id_seq: int = 0
var _resync_chunk_buffers: Dictionary = {} # chunk_id -> {sender, total, received, parts: PackedStringArray, seen: PackedByteArray}
var _mod_hash_task_id: int = -1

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


static func _strip_lan_peer_suffix(peer_name: String) -> String:
	var idx: int = peer_name.rfind(" #")
	if idx > 0:
		var tail: String = peer_name.substr(idx + 2)
		if tail.is_valid_int():
			return peer_name.substr(0, idx)
	return peer_name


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


func _compute_mod_hash_bg() -> void:
	local_mod_hash = compute_mod_hash()


func _ready() -> void:
	_init_steam()
	var tree := get_tree()
	if tree != null and tree.current_scene != null and tree.current_scene.scene_file_path.ends_with("OnlineLobby.tscn"):
		start_mod_hash_bg()


func _exit_tree() -> void:
	if _mod_hash_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_mod_hash_task_id)
		_mod_hash_task_id = -1


func start_mod_hash_bg() -> void:
	if not local_mod_hash.is_empty() or _mod_hash_task_id >= 0:
		return
	if DisplayServer.get_name() == "headless":
		local_mod_hash = compute_mod_hash()
		return
	_mod_hash_task_id = WorkerThreadPool.add_task(Callable(self, "_compute_mod_hash_bg"))


func ensure_mod_hash_ready() -> String:
	if _mod_hash_task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_mod_hash_task_id)
		_mod_hash_task_id = -1
	if local_mod_hash.is_empty():
		local_mod_hash = compute_mod_hash()
	return local_mod_hash


func _process(delta: float) -> void:
	if _mod_hash_task_id >= 0 and WorkerThreadPool.is_task_completed(_mod_hash_task_id):
		WorkerThreadPool.wait_for_task_completion(_mod_hash_task_id)
		_mod_hash_task_id = -1
	if lan_mode and _enet != null:
		_poll_lan_packets()
	if steam_available and _steam != null:
		if _steam.has_method("run_callbacks"):
			_steam.run_callbacks()
		_poll_p2p_packets()
	_tick_reconnect_timers(delta)


func _tick_reconnect_timers(delta: float) -> void:
	if not _online_match_active:
		return
	var dt: float = minf(delta, 0.25)
	if is_host and not _reconnecting_peers.is_empty():
		var expired: Array[int] = []
		var top_name: String = ""
		var top_rem: float = 0.0
		var need_emit: bool = false
		for spid in _reconnecting_peers.keys():
			var info: Dictionary = _reconnecting_peers[spid]
			var rem: float = float(info.get("remaining", 0.0)) - dt
			info["remaining"] = rem
			var sec_i: int = maxi(0, int(ceil(rem)))
			if sec_i != int(info.get("last_int_sec", -1)):
				info["last_int_sec"] = sec_i
				need_emit = true
			if rem <= 0.0:
				expired.append(int(spid))
			elif top_name.is_empty() or rem < top_rem:
				top_name = str(info.get("name", "Peer"))
				top_rem = rem
		for spid in expired:
			var info: Dictionary = _reconnecting_peers[spid]
			_reconnecting_peers.erase(spid)
			_finalize_peer_disconnect(spid, info)
			need_emit = true
		if need_emit:
			if _reconnecting_peers.is_empty():
				reconnect_state_changed.emit(false, "", 0.0, false)
			else:
				reconnect_state_changed.emit(true, top_name, top_rem, false)
	elif not is_host:
		if _host_lost_timer >= 0.0:
			_host_lost_timer -= dt
			var hsec: int = maxi(0, int(ceil(_host_lost_timer)))
			if hsec != _host_lost_last_sec:
				_host_lost_last_sec = hsec
				reconnect_state_changed.emit(true, "HOST", maxf(0.0, _host_lost_timer), true)
			if _host_lost_timer <= 0.0:
				_host_lost_timer = -1.0
				_host_lost_last_sec = -1
				reconnect_state_changed.emit(false, "", 0.0, true)
				host_disconnected_timeout.emit()
		elif _remote_reconnect_rem >= 0.0:
			_remote_reconnect_rem = maxf(0.0, _remote_reconnect_rem - dt)
			var rsec: int = maxi(0, int(ceil(_remote_reconnect_rem)))
			if rsec != _remote_reconnect_last_sec:
				_remote_reconnect_last_sec = rsec
				reconnect_state_changed.emit(true, _remote_reconnect_name, _remote_reconnect_rem, false)


func _finalize_peer_disconnect(spid: int, info: Dictionary) -> void:
	var sid: int = parse_int64(info.get("steam_id", 0), 0)
	var slot_i: int = int(info.get("roster_slot", -1))
	var pname: String = str(info.get("name", "Peer"))
	if slot_i >= 0 and slot_i < lobby_roster.size():
		lobby_roster[slot_i]["steam_id"] = 0
		lobby_roster[slot_i]["kind"] = 1
		lobby_roster[slot_i]["name"] = "BOT %d" % (slot_i + 1)
	_broadcast_all_peers({"t": "reconnect_done", "sim_pid": spid, "reconnected": false, "name": pname})
	# Emit BEFORE clearing _sim_pid_to_steam_id so WorldController can resolve sim_pid for Bot takeover!
	peer_disconnected.emit(sid, pname)
	_sim_pid_to_steam_id[spid] = 0


func consume_pending_resync() -> Dictionary:
	var out: Dictionary = _pending_resync.duplicate(true)
	_pending_resync.clear()
	return out


func force_skip_reconnect() -> void:
	if not is_host or _reconnecting_peers.is_empty():
		return
	var spids: Array = _reconnecting_peers.keys().duplicate()
	for spid in spids:
		var info: Dictionary = _reconnecting_peers[spid]
		_reconnecting_peers.erase(spid)
		_finalize_peer_disconnect(int(spid), info)
	reconnect_state_changed.emit(false, "", 0.0, false)


func is_waiting_reconnect() -> bool:
	return (not _reconnecting_peers.is_empty()) or _host_lost_timer >= 0.0 or _remote_reconnect_rem >= 0.0


func open_steam_invite_dialog() -> bool:
	if not steam_available or _steam == null or lan_mode or current_lobby_id == 0:
		return false
	if _steam.has_method("activateGameOverlayInviteDialog"):
		_steam.activateGameOverlayInviteDialog(current_lobby_id)
		return true
	return false


func _on_steam_join_requested(lobby_id: int, _friend_id: int) -> void:
	if lobby_id != 0:
		join_lobby(lobby_id)


func compute_mod_hash() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(GAME_VERSION.to_utf8_buffer())

	for res_path in ["res://data/units.json", "res://data/factions.json", "res://bin/ll_sim.gdextension"]:
		if FileAccess.file_exists(res_path):
			var fa := FileAccess.open(res_path, FileAccess.READ)
			if fa != null:
				var rem_res: int = fa.get_length()
				while rem_res > 0:
					var chunk_res: int = mini(rem_res, HASH_CHUNK_BYTES)
					ctx.update(fa.get_buffer(chunk_res))
					rem_res -= chunk_res
				fa.close()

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
				var chunk: int = mini(remaining, HASH_CHUNK_BYTES)
				ctx.update(pfa.get_buffer(chunk))
				remaining -= chunk
			pfa.close()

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
	_connect_steam_signal("join_requested", _on_steam_join_requested)
	steam_status_changed.emit(true, steam_status_text)

	# Handle launching directly via Steam friend invite (+connect_lobby <lobby_id>)
	var args: PackedStringArray = OS.get_cmdline_args()
	for ai in range(args.size() - 1):
		if args[ai] == "+connect_lobby":
			var lid: int = parse_int64(args[ai + 1], 0)
			if lid != 0:
				_pending_connect_lobby_id = lid
				start_mod_hash_bg()
				call_deferred("join_lobby", lid)
			break


func _connect_steam_signal(sig_name: String, cb: Callable) -> void:
	if _steam != null and _steam.has_signal(sig_name) and not _steam.is_connected(sig_name, cb):
		_steam.connect(sig_name, cb)


func is_online_match() -> bool:
	return _online_match_active and (current_lobby_id != 0 or lan_mode)


func get_local_player_slot() -> int:
	return _local_player_slot


func get_local_roster_slot() -> int:
	for i in range(lobby_roster.size()):
		var sid: int = parse_int64(lobby_roster[i].get("steam_id", 0), 0)
		if sid != 0 and sid == local_steam_id:
			return i
	return 0 if is_host else -1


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
	_reconnecting_peers.clear()
	_remote_reconnect_name = ""
	_remote_reconnect_rem = -1.0
	_remote_reconnect_last_sec = -1
	_host_lost_timer = -1.0
	_host_lost_last_sec = -1
	_pending_resync.clear()
	_resync_chunk_buffers.clear()


func create_lobby(lobby_name: String, max_players: int, is_public: bool, settings: Dictionary) -> void:
	if not steam_available or _steam == null:
		lobby_error.emit(steam_status_text)
		return
	leave_lobby()
	start_mod_hash_bg()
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
	start_mod_hash_bg()
	_steam.addRequestLobbyListStringFilter("game", GAME_TAG, LOBBY_CMP_EQUAL)
	_steam.addRequestLobbyListDistanceFilter(LOBBY_DIST_WORLDWIDE)
	_steam.requestLobbyList()


func join_lobby(lobby_id: int) -> void:
	if not steam_available or _steam == null:
		lobby_error.emit(steam_status_text)
		return
	var my_hash: String = ensure_mod_hash_ready()
	var remote_hash: String = str(_steam.getLobbyData(lobby_id, "mod_hash")).strip_edges()
	if not remote_hash.is_empty() and remote_hash != my_hash:
		lobby_error.emit("MOD / .PCK HASH MISMATCH (Host: %s vs Local: %s)" % [remote_hash, my_hash])
		return
	leave_lobby()
	_steam.joinLobby(lobby_id)


func host_lan_lobby(lobby_name: String, max_players: int, settings: Dictionary, port: int = LAN_DEFAULT_PORT) -> void:
	leave_lobby()
	var peer := ENetMultiplayerPeer.new()
	# Always open ENet capacity to 8 so Host can raise max_players live inside Game Setup
	var err: Error = peer.create_server(port, 8)
	if err != OK:
		lobby_error.emit("Failed to host LAN server on port %d (err=%d)" % [port, err])
		return
	_enet = peer
	_enet.peer_disconnected.connect(_on_lan_peer_disconnected)
	lan_mode = true
	is_host = true
	current_lobby_id = port
	local_steam_id = 1
	start_mod_hash_bg()
	var host_label: String = local_steam_name if (steam_available and not local_steam_name.is_empty()) else "HOST"
	lobby_settings = {
		"lobby_name": lobby_name.strip_edges() if not lobby_name.strip_edges().is_empty() else ("%s's LAN Sector" % host_label),
		"max_players": clampi(max_players, 2, 8),
		"is_public": false,
		"biome_id": int(settings.get("biome_id", 0)),
		"map_type": int(settings.get("map_type", 0)),
		"world_size": float(settings.get("world_size", 144.0)),
		"wind_mode": int(settings.get("wind_mode", 1)),
		"turn_time_sec": int(settings.get("turn_time_sec", 60)),
		"treaty_rounds": int(settings.get("treaty_rounds", 0)),
		"fog_enabled": bool(settings.get("fog_enabled", true)),
		"bot_skill": int(settings.get("bot_skill", 1)),
		"enable_5e_units": bool(settings.get("enable_5e_units", GameSession.enable_5e_units)),
		"geothermal_vents": bool(settings.get("geothermal_vents", GameSession.geothermal_vents)),
		"shield_panel_destruction": bool(settings.get("shield_panel_destruction", GameSession.shield_panel_destruction)),
		"destructible_shield_pylons": bool(settings.get("destructible_shield_pylons", GameSession.destructible_shield_pylons)),
		"enable_redundancy_hub": bool(settings.get("enable_redundancy_hub", GameSession.enable_redundancy_hub)),
		"see_enemy_health": bool(settings.get("see_enemy_health", GameSession.see_enemy_health)),
		"unit_overrides": (settings.get("unit_overrides", GameSession.unit_overrides) as Dictionary).duplicate(true),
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
			lobby_roster.append({
				"slot": i, "kind": 2, "steam_id": 0,
				"name": ("OPEN SLOT %d" % (i + 1)) if i < max_p else "CLOSED",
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
	start_mod_hash_bg()


func leave_lobby() -> void:
	var was_lan: bool = lan_mode
	var prev_lobby_id: int = current_lobby_id
	_online_match_active = false
	_cmd_seq = 0
	_sim_pid_to_roster_slot.clear()
	_roster_slot_to_sim_pid.clear()
	_sim_pid_to_steam_id.clear()
	_reconnecting_peers.clear()
	_remote_reconnect_name = ""
	_remote_reconnect_rem = -1.0
	_remote_reconnect_last_sec = -1
	_host_lost_timer = -1.0
	_host_lost_last_sec = -1
	_pending_resync.clear()
	_resync_chunk_buffers.clear()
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


func set_max_players(new_max: int) -> void:
	if not is_host or current_lobby_id == 0:
		return
	var min_needed: int = 2
	for i in range(lobby_roster.size()):
		if parse_int64(lobby_roster[i].get("steam_id", 0), 0) != 0:
			min_needed = maxi(min_needed, i + 1)
	var clamped: int = clampi(new_max, min_needed, 8)
	lobby_settings["max_players"] = clamped
	if not lan_mode and steam_available and _steam != null and _steam.has_method("setLobbyMemberLimit"):
		_steam.setLobbyMemberLimit(current_lobby_id, clamped)
	for i in range(1, lobby_roster.size()):
		var r: Dictionary = lobby_roster[i]
		if parse_int64(r.get("steam_id", 0), 0) != 0:
			continue
		if i >= clamped:
			r["kind"] = 2
			r["name"] = "CLOSED"
		elif int(r.get("kind", 2)) == 2:
			r["name"] = "OPEN SLOT %d" % (i + 1)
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
			var sid: int = parse_int64(lobby_roster[slot_idx].get("steam_id", 0), 0)
			# Host can edit their own slot or any Bot slot, but never overwrite another connected human's loadout
			if sid != 0 and sid != local_steam_id:
				return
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


func set_slot_open(slot_idx: int) -> void:
	if not is_host or current_lobby_id == 0:
		return
	if slot_idx <= 0 or slot_idx >= lobby_roster.size():
		return
	var row: Dictionary = lobby_roster[slot_idx]
	if parse_int64(row.get("steam_id", 0), 0) != 0:
		return
	row["kind"] = 2
	row["name"] = "OPEN SLOT %d" % (slot_idx + 1)
	_broadcast_lobby_state()
	lobby_state_updated.emit(lobby_settings, lobby_roster)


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
	var resolved_map_type: int = int(lobby_settings.get("map_type", 0))
	if resolved_map_type < 0:
		resolved_map_type = rng.randi_range(0, 4)
	var ov_raw: Variant = lobby_settings.get("unit_overrides", GameSession.unit_overrides)
	var synced_overrides: Dictionary = (ov_raw as Dictionary).duplicate(true) if ov_raw is Dictionary else {}
	var match_cfg: Dictionary = {
		"seed": rng.randi_range(1000, 999999),
		"biome_id": int(lobby_settings.get("biome_id", 0)),
		"map_type": resolved_map_type,
		"world_size": float(lobby_settings.get("world_size", 144.0)),
		"wind_mode": int(lobby_settings.get("wind_mode", 1)),
		"turn_time_sec": int(lobby_settings.get("turn_time_sec", 60)),
		"fog_enabled": bool(lobby_settings.get("fog_enabled", true)),
		"treaty_rounds": int(lobby_settings.get("treaty_rounds", 0)),
		"enable_5e_units": bool(lobby_settings.get("enable_5e_units", GameSession.enable_5e_units)),
		"geothermal_vents": bool(lobby_settings.get("geothermal_vents", GameSession.geothermal_vents)),
		"shield_panel_destruction": bool(lobby_settings.get("shield_panel_destruction", GameSession.shield_panel_destruction)),
		"destructible_shield_pylons": bool(lobby_settings.get("destructible_shield_pylons", GameSession.destructible_shield_pylons)),
		"enable_redundancy_hub": bool(lobby_settings.get("enable_redundancy_hub", GameSession.enable_redundancy_hub)),
		"see_enemy_health": bool(lobby_settings.get("see_enemy_health", GameSession.see_enemy_health)),
		"unit_overrides": synced_overrides,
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
	var payload: Dictionary = {
		"t": "resync_cmds",
		"config": match_cfg,
		"commands": commands,
		"host_hash": host_hash,
	}
	var full_raw: PackedByteArray = encode_packet(payload)
	if full_raw.size() <= RESYNC_SINGLE_MAX_BYTES:
		_send_p2p_raw(target_steam_id, full_raw)
		return
	var b64: String = Marshalls.raw_to_base64(full_raw)
	var total_len: int = b64.length()
	var chunk_total: int = int(ceili(float(total_len) / float(RESYNC_CHUNK_CHARS)))
	_resync_chunk_id_seq += 1
	var chunk_id: int = _resync_chunk_id_seq
	for ci in range(chunk_total):
		var start: int = ci * RESYNC_CHUNK_CHARS
		var slice_len: int = mini(RESYNC_CHUNK_CHARS, total_len - start)
		_send_p2p(target_steam_id, {
			"t": "resync_chunk",
			"chunk_id": chunk_id,
			"chunk_idx": ci,
			"chunk_total": chunk_total,
			"data": b64.substr(start, slice_len),
		})


func _handle_resync_cmds(msg: Dictionary) -> void:
	var rcfg: Dictionary = msg.get("config", {})
	var rcmds: Array = msg.get("commands", [])
	var rhash: int = parse_int64(msg.get("host_hash", 0), 0)
	if not _online_match_active and not rcfg.is_empty():
		# Rejoined mid-match from Lobby/Setup: cache resync payload and boot into MainScene!
		_pending_resync = {"config": rcfg, "commands": rcmds, "host_hash": rhash}
		_start_match_local(rcfg)
	else:
		if not rcfg.is_empty():
			_rebuild_sim_slot_maps(rcfg)
		resync_received.emit(rcfg, rcmds, rhash)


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
	_reconnecting_peers.clear()
	_resync_chunk_buffers.clear()
	_remote_reconnect_name = ""
	_remote_reconnect_rem = -1.0
	_remote_reconnect_last_sec = -1
	_host_lost_timer = -1.0
	_host_lost_last_sec = -1
	_rebuild_sim_slot_maps(match_cfg)
	if match_cfg.has("unit_overrides") and match_cfg["unit_overrides"] is Dictionary:
		GameSession.unit_overrides = (match_cfg["unit_overrides"] as Dictionary).duplicate(true)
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
		"wind_mode": int(_pending_create.get("wind_mode", 1)),
		"turn_time_sec": int(_pending_create.get("turn_time_sec", 60)),
		"treaty_rounds": int(_pending_create.get("treaty_rounds", 0)),
		"fog_enabled": bool(_pending_create.get("fog_enabled", true)),
		"bot_skill": int(_pending_create.get("bot_skill", 1)),
		"enable_5e_units": bool(_pending_create.get("enable_5e_units", GameSession.enable_5e_units)),
		"geothermal_vents": bool(_pending_create.get("geothermal_vents", GameSession.geothermal_vents)),
		"shield_panel_destruction": bool(_pending_create.get("shield_panel_destruction", GameSession.shield_panel_destruction)),
		"destructible_shield_pylons": bool(_pending_create.get("destructible_shield_pylons", GameSession.destructible_shield_pylons)),
		"enable_redundancy_hub": bool(_pending_create.get("enable_redundancy_hub", GameSession.enable_redundancy_hub)),
		"see_enemy_health": bool(_pending_create.get("see_enemy_health", GameSession.see_enemy_health)),
		"unit_overrides": (_pending_create.get("unit_overrides", GameSession.unit_overrides) as Dictionary).duplicate(true),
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
			lobby_roster.append({
				"slot": i, "kind": 2, "steam_id": 0,
				"name": ("OPEN SLOT %d" % (i + 1)) if i < max_p else "CLOSED",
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
	_steam.setLobbyData(current_lobby_id, "mod_hash", ensure_mod_hash_ready())
	_steam.setLobbyData(current_lobby_id, "name", str(lobby_settings.get("lobby_name", "Lunar Lobby")))
	_steam.setLobbyData(current_lobby_id, "host_name", local_steam_name)
	_steam.setLobbyData(current_lobby_id, "biome", str(int(lobby_settings.get("biome_id", 0))))
	_steam.setLobbyData(current_lobby_id, "world_size", str(int(lobby_settings.get("world_size", 144.0))))
	_steam.setLobbyData(current_lobby_id, "state", "WAITING")


func _on_lobby_match_list(lobbies: Array) -> void:
	var parsed: Array = []
	var my_hash: String = ensure_mod_hash_ready()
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
			"hash_match": (lhash == my_hash and (lver.is_empty() or lver == GAME_VERSION)),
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
		var my_hash: String = ensure_mod_hash_ready()
		var remote_hash: String = str(_steam.getLobbyData(lobby_id, "mod_hash")).strip_edges()
		if not remote_hash.is_empty() and remote_hash != my_hash:
			var err_msg := "MOD / .PCK HASH MISMATCH (Host: %s vs Local: %s)" % [remote_hash, my_hash]
			leave_lobby()
			lobby_error.emit(err_msg)
			return
		lobby_joined_ok.emit(lobby_id, false)
		_send_p2p(owner_id, {
			"t": "hello",
			"name": local_steam_name,
			"mod_hash": my_hash,
		})


func _begin_peer_reconnect_grace(peer_sid: int, fallback_name: String) -> void:
	if not _online_match_active:
		return
	if is_host:
		var spid: int = get_sim_pid_for_steam_id(peer_sid)
		if spid < 0 or _reconnecting_peers.has(spid):
			return
		var slot_i: int = get_roster_slot_for_sim_pid(spid)
		var pname: String = fallback_name
		if slot_i >= 0 and slot_i < lobby_roster.size():
			pname = str(lobby_roster[slot_i].get("name", fallback_name))
		_reconnecting_peers[spid] = {
			"steam_id": peer_sid,
			"roster_slot": slot_i,
			"name": pname,
			"base_name": _strip_lan_peer_suffix(pname),
			"remaining": RECONNECT_GRACE_SEC,
			"last_int_sec": int(RECONNECT_GRACE_SEC),
		}
		_broadcast_all_peers({
			"t": "reconnect_wait",
			"sim_pid": spid,
			"name": pname,
			"remaining": RECONNECT_GRACE_SEC,
		})
		reconnect_state_changed.emit(true, pname, RECONNECT_GRACE_SEC, false)
	else:
		if peer_sid == _get_host_steam_id() or (lan_mode and peer_sid == 1):
			if _host_lost_timer < 0.0:
				_host_lost_timer = RECONNECT_GRACE_SEC
				_host_lost_last_sec = int(RECONNECT_GRACE_SEC)
				reconnect_state_changed.emit(true, "HOST", RECONNECT_GRACE_SEC, true)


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
			_begin_peer_reconnect_grace(changed_id, pname)


func _on_p2p_session_request(remote_id: int) -> void:
	if _steam != null and current_lobby_id != 0:
		_steam.acceptP2PSessionWithUser(remote_id)


func _on_p2p_session_connect_fail(remote_id: int, session_error: int) -> void:
	if _online_match_active:
		_begin_peer_reconnect_grace(remote_id, "Peer (%d)" % session_error)


func _get_host_steam_id() -> int:
	if lan_mode:
		return 1
	if _steam == null or current_lobby_id == 0:
		return 0
	return int(_steam.getLobbyOwner(current_lobby_id))


func _send_p2p_raw(target_steam_id: int, raw: PackedByteArray) -> void:
	if target_steam_id == 0 or target_steam_id == local_steam_id or raw.is_empty():
		return
	if lan_mode and _enet != null:
		if is_host and _enet.get_peer(target_steam_id) == null:
			return
		_enet.set_target_peer(target_steam_id)
		_enet.put_packet(raw)
		return
	if not steam_available or _steam == null:
		return
	_steam.sendP2PPacket(target_steam_id, raw, P2P_SEND_RELIABLE, P2P_CHANNEL)


func _send_p2p(target_steam_id: int, msg: Dictionary) -> void:
	if target_steam_id == 0 or target_steam_id == local_steam_id:
		return
	_send_p2p_raw(target_steam_id, encode_packet(msg))


func _broadcast_all_peers(msg: Dictionary) -> void:
	var raw: PackedByteArray = PackedByteArray()
	for r in lobby_roster:
		var sid: int = parse_int64(r.get("steam_id", 0), 0)
		if sid != 0 and sid != local_steam_id:
			var is_dropped: bool = false
			for spid in _reconnecting_peers.keys():
				if parse_int64(_reconnecting_peers[spid].get("steam_id", 0), 0) == sid:
					is_dropped = true
					break
			if not is_dropped:
				if raw.is_empty():
					raw = encode_packet(msg)
				_send_p2p_raw(sid, raw)


func _broadcast_lobby_state() -> void:
	_broadcast_all_peers({"t": "lobby_state", "settings": lobby_settings, "roster": lobby_roster})


func _poll_lan_packets() -> void:
	if _enet == null:
		return
	_enet.poll()
	if not is_host and not _lan_hello_sent and _enet.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_lan_hello_sent = true
		local_steam_id = _enet.get_unique_id()
		var base_label: String = local_steam_name if not local_steam_name.is_empty() else "PLAYER"
		var peer_label: String = "%s #%d" % [base_label, local_steam_id % 1000]
		_send_p2p(1, {"t": "hello", "mod_hash": ensure_mod_hash_ready(), "name": peer_label, "base_name": base_label})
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
	if _online_match_active:
		if not is_host and peer_id == 1:
			_begin_peer_reconnect_grace(1, "HOST")
			return
		var pname_m: String = "Peer"
		for i in range(lobby_roster.size()):
			if int(lobby_roster[i].get("steam_id", 0)) == peer_id:
				pname_m = str(lobby_roster[i].get("name", "Peer"))
				break
		_begin_peer_reconnect_grace(peer_id, pname_m)
		return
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
	# Any packet from Host while host-lost timer is running cancels host-lost state cleanly
	if not is_host and _host_lost_timer >= 0.0 and (sender == _get_host_steam_id() or (lan_mode and sender == 1)):
		_host_lost_timer = -1.0
		_host_lost_last_sec = -1
		reconnect_state_changed.emit(false, "", 0.0, false)

	var ptype: String = str(msg.get("t", ""))
	if ptype == "hello" and is_host:
		var remote_hash: String = str(msg.get("mod_hash", ""))
		if remote_hash != ensure_mod_hash_ready():
			_send_p2p(sender, {"t": "reject", "reason": "MOD / .PCK HASH MISMATCH"})
			return
		var pname: String = str(msg.get("name", "Commander"))

		# Mid-match reconnect within 90s grace window!
		if _online_match_active and not _reconnecting_peers.is_empty():
			var matched_spid: int = -1
			for spid in _reconnecting_peers.keys():
				var info: Dictionary = _reconnecting_peers[spid]
				if parse_int64(info.get("steam_id", 0), 0) == sender:
					matched_spid = int(spid)
					break
			if matched_spid < 0 and lan_mode:
				# In ENet LAN, reconnecting clients receive a new ENet peer ID: match by reconnect token or player name
				var rtoken: String = str(msg.get("reconnect_token", ""))
				var pbase: String = str(msg.get("base_name", _strip_lan_peer_suffix(pname)))
				for spid in _reconnecting_peers.keys():
					var info: Dictionary = _reconnecting_peers[spid]
					var itoken: String = str(info.get("reconnect_token", ""))
					if not rtoken.is_empty() and not itoken.is_empty() and rtoken == itoken:
						matched_spid = int(spid)
						break
					var iname: String = str(info.get("name", ""))
					var ibase: String = str(info.get("base_name", _strip_lan_peer_suffix(iname)))
					if iname == pname or (not pbase.is_empty() and ibase == pbase):
						matched_spid = int(spid)
						break
			if matched_spid >= 0:
				var rinfo: Dictionary = _reconnecting_peers[matched_spid]
				_reconnecting_peers.erase(matched_spid)
				var rslot: int = int(rinfo.get("roster_slot", -1))
				var rname: String = str(rinfo.get("name", pname))
				if rslot >= 0 and rslot < lobby_roster.size():
					lobby_roster[rslot]["steam_id"] = sender
					lobby_roster[rslot]["kind"] = 0
				_sim_pid_to_steam_id[matched_spid] = sender
				_broadcast_all_peers({"t": "reconnect_done", "sim_pid": matched_spid, "reconnected": true, "name": rname})
				if _reconnecting_peers.is_empty():
					reconnect_state_changed.emit(false, "", 0.0, false)
				peer_reconnected.emit(sender, matched_spid, rname)
				return
		var assigned := false
		for r in lobby_roster:
			if int(r.get("steam_id", 0)) == sender:
				r["name"] = pname
				assigned = true
				break
		if not assigned:
			var max_p: int = int(lobby_settings.get("max_players", 8))
			# Prefer an open (kind == 2) slot first so friends fill open seats before replacing configured bots
			var chosen_slot: int = -1
			for i in range(1, mini(max_p, lobby_roster.size())):
				if int(lobby_roster[i].get("steam_id", 0)) == 0 and int(lobby_roster[i].get("kind", 2)) == 2:
					chosen_slot = i
					break
			if chosen_slot == -1:
				for i in range(1, mini(max_p, lobby_roster.size())):
					if int(lobby_roster[i].get("steam_id", 0)) == 0:
						chosen_slot = i
						break
			if chosen_slot != -1:
				lobby_roster[chosen_slot]["steam_id"] = sender
				lobby_roster[chosen_slot]["kind"] = 0
				lobby_roster[chosen_slot]["name"] = pname
				if is_color_taken(int(lobby_roster[chosen_slot].get("color_id", chosen_slot)), chosen_slot):
					lobby_roster[chosen_slot]["color_id"] = first_free_color(chosen_slot)
				lobby_roster[chosen_slot]["ready"] = true
				assigned = true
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
		_handle_resync_cmds(msg)

	elif ptype == "resync_chunk" and not is_host:
		if sender != _get_host_steam_id():
			return
		var chunk_id: int = int(msg.get("chunk_id", -1))
		var chunk_idx: int = int(msg.get("chunk_idx", -1))
		var chunk_total: int = int(msg.get("chunk_total", 0))
		var chunk_data: String = str(msg.get("data", ""))
		if chunk_id < 0 or chunk_total <= 0 or chunk_total > RESYNC_MAX_CHUNKS or chunk_idx < 0 or chunk_idx >= chunk_total:
			return
		var buf: Dictionary
		if _resync_chunk_buffers.has(chunk_id):
			buf = _resync_chunk_buffers[chunk_id]
			if int(buf.get("total", -1)) != chunk_total or int(buf.get("sender", -1)) != sender:
				_resync_chunk_buffers.erase(chunk_id)
				return
		else:
			if _resync_chunk_buffers.size() >= 4:
				_resync_chunk_buffers.clear()
			var parts := PackedStringArray()
			parts.resize(chunk_total)
			var seen := PackedByteArray()
			seen.resize(chunk_total)
			buf = {"sender": sender, "total": chunk_total, "received": 0, "parts": parts, "seen": seen}
			_resync_chunk_buffers[chunk_id] = buf
		var buf_seen: PackedByteArray = buf["seen"]
		if buf_seen[chunk_idx] == 0:
			var buf_parts: PackedStringArray = buf["parts"]
			buf_parts[chunk_idx] = chunk_data
			buf_seen[chunk_idx] = 1
			buf["parts"] = buf_parts
			buf["seen"] = buf_seen
			buf["received"] = int(buf["received"]) + 1
		if int(buf["received"]) >= chunk_total:
			var final_parts: PackedStringArray = buf["parts"]
			_resync_chunk_buffers.erase(chunk_id)
			var raw_bytes: PackedByteArray = Marshalls.base64_to_raw("".join(final_parts))
			var assembled: Dictionary = decode_packet(raw_bytes)
			if not assembled.is_empty() and str(assembled.get("t", "")) == "resync_cmds":
				_handle_resync_cmds(assembled)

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

	elif ptype == "reconnect_wait" and not is_host:
		if sender != _get_host_steam_id():
			return
		_remote_reconnect_name = str(msg.get("name", "Peer"))
		_remote_reconnect_rem = float(msg.get("remaining", RECONNECT_GRACE_SEC))
		_remote_reconnect_last_sec = int(ceil(_remote_reconnect_rem))
		reconnect_state_changed.emit(true, _remote_reconnect_name, _remote_reconnect_rem, false)

	elif ptype == "reconnect_done" and not is_host:
		if sender != _get_host_steam_id():
			return
		_remote_reconnect_name = ""
		_remote_reconnect_rem = -1.0
		_remote_reconnect_last_sec = -1
		reconnect_state_changed.emit(false, "", 0.0, false)

	elif ptype == "leave":
		var left_sid: int = parse_int64(msg.get("steam_id", sender), sender)
		if left_sid != 0 and left_sid == sender and left_sid != local_steam_id:
			if not lan_mode and _online_match_active:
				# Explicit Steam P2P voluntary departure — finalize immediately without 90s reconnect grace timer
				if is_host:
					var spid: int = get_sim_pid_for_steam_id(left_sid)
					if spid >= 0:
						if _reconnecting_peers.has(spid):
							var rinfo: Dictionary = _reconnecting_peers[spid]
							_reconnecting_peers.erase(spid)
							_finalize_peer_disconnect(spid, rinfo)
							if _reconnecting_peers.is_empty():
								reconnect_state_changed.emit(false, "", 0.0, false)
						else:
							var slot_i: int = get_roster_slot_for_sim_pid(spid)
							var pname: String = "Peer"
							if slot_i >= 0 and slot_i < lobby_roster.size():
								pname = str(lobby_roster[slot_i].get("name", "Peer"))
							_finalize_peer_disconnect(spid, {"steam_id": left_sid, "roster_slot": slot_i, "name": pname})
				elif left_sid == _get_host_steam_id():
					_host_lost_timer = -1.0
					_host_lost_last_sec = -1
					reconnect_state_changed.emit(false, "", 0.0, true)
					host_disconnected_timeout.emit()
			else:
				_on_lan_peer_disconnected(left_sid)
