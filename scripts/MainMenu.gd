extends Control

## 1:1 Godot restoration of C++ App.cpp::drawTitleUI() & drawSettingsUI()
## Left anodized Orbital Command Deck + live 3D rotating Moon & Featured Citadel on right 58%.

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"

const FACTIONS := [
	{"code": "IRONWORKS", "commander": "Commander Vance", "tagline": "Cog-wheel foundry citadel with diagonal hazard deck", "color": Color(0.10, 0.86, 0.20), "accent": Color(0.98, 0.86, 0.14)},
	{"code": "BIOSPHERE", "commander": "Chief Botanist Aris", "tagline": "Tri-lobe sculpted orbital pod & recessed iris cockpit", "color": Color(0.08, 0.88, 0.28), "accent": Color(0.28, 0.94, 0.56)},
	{"code": "AETHERIUM", "commander": "Director Nyx", "tagline": "Swept delta-fin stabilizer wings & cryo core", "color": Color(0.16, 0.58, 1.0), "accent": Color(0.30, 0.84, 1.00)},
	{"code": "RUSTBELT", "commander": "Foreman Krag", "tagline": "Reinforced ring-barge hull & quad radial sponsons", "color": Color(0.90, 0.20, 0.16), "accent": Color(0.96, 0.36, 0.24)},
]

var _ultra_sdfgi: bool = false
var _featured_faction: int = 1
var _star_time: float = 0.0
var _fullscreen: bool = true
var _transitioning: bool = false
var _voice_cache: Dictionary = {}

var _font_display: Font = null
var _font_bold: Font = null
var _font_semi: Font = null

@onready var _preview_3d: UnitPreview3D = %TitlePreview3D
@onready var _command_deck: Control = $CommandDeckPanel
@onready var _featured_badge: Control = $FeaturedBadge
@onready var _online_btn: Button = %OnlineLobbyButton
@onready var _skirmish_btn: Button = %SkirmishButton
@onready var _hotseat_btn: Button = %HotseatButton
@onready var _map_editor_btn: Button = %MapEditorButton
@onready var _settings_btn: Button = %SettingsButton
@onready var _replay_btn: Button = %ReplayButton
@onready var _quit_btn: Button = %QuitButton
@onready var _hull_cycle_btn: Button = %HullCycleButton
@onready var _citadel_title: Label = %CitadelTitle
@onready var _citadel_desc: Label = %CitadelDesc
@onready var _settings_overlay: PanelContainer = %SettingsOverlay
@onready var _config_overlay: PanelContainer = %ConfigOverlay
@onready var _hotkeys_overlay: PanelContainer = %HotkeysOverlay
@onready var _gfx_toggle_btn: Button = %SettingsGfxBtn
@onready var _display_toggle_btn: Button = %SettingsDisplayBtn
@onready var _hud_layout_toggle_btn: Button = %SettingsHudLayoutBtn
@onready var _voice_mode_toggle_btn: Button = %SettingsVoiceModeBtn
@onready var _config_open_btn: Button = %SettingsConfigBtn
@onready var _hotkeys_open_btn: Button = %SettingsHotkeysBtn
@onready var _geothermal_toggle_btn: Button = %SettingsGeothermalBtn
@onready var _units_5e_toggle_btn: Button = %Settings5eUnitsBtn
@onready var _shield_panel_toggle_btn: Button = %SettingsShieldPanelBtn
@onready var _shield_pylon_toggle_btn: Button = %SettingsShieldPylonBtn
@onready var _config_back_btn: Button = %ConfigBackBtn
@onready var _health_bars_toggle_btn: Button = %SettingsHealthBarsBtn
@onready var _hotkey_health_bars_btn: Button = %HotkeyHealthBarsBtn
@onready var _hotkey_home_cam_btn: Button = %HotkeyHomeCamBtn
@onready var _hotkey_cycle_launcher_btn: Button = %HotkeyCycleLauncherBtn
@onready var _hotkey_redeem_cap_btn: Button = %HotkeyRedeemCapBtn
@onready var _hotkeys_reset_btn: Button = %HotkeysResetBtn
@onready var _hotkeys_back_btn: Button = %HotkeysBackBtn
@onready var _settings_close_btn: Button = %SettingsCloseBtn
var _rebinding_action: String = ""
var _music_vol_toggle_btn: Button = null
@onready var _feature_overlay: PanelContainer = %FeatureOverlay
@onready var _feature_title: Label = %FeatureTitle
@onready var _feature_desc: Label = %FeatureDesc
@onready var _feature_close_btn: Button = %FeatureCloseBtn
@onready var _fade_overlay: ColorRect = %FadeOverlay
@onready var _voice_player: AudioStreamPlayer = %VoicePlayer


func _ready() -> void:
	# Pre-warm global audio (synchronous clip synthesis) after the first frames render,
	# then start menu music & announce Main Menu entry with the neural .wav voice.
	get_tree().create_timer(0.35).timeout.connect(_on_main_menu_audio_ready)
	GameSession.load_settings()
	GameSession.apply_native_display_resolution()
	_load_prototype_fonts()
	_ultra_sdfgi = GameSession.ultra_sdfgi
	_fullscreen = DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED

	var sn := get_node_or_null("/root/SteamNet")
	if sn != null:
		sn.leave_lobby()
	_online_btn.pressed.connect(func(): _activate_menu_button(_online_btn, "res://assets/audio/voice/multiplayer.wav", _on_online_lobby_pressed, true))
	_hotseat_btn.pressed.connect(func(): _activate_menu_button(_hotseat_btn, "res://assets/audio/voice/multiplayer.wav", _on_hotseat_pressed, true))
	_skirmish_btn.pressed.connect(func(): _activate_menu_button(_skirmish_btn, "res://assets/audio/voice/single_player.wav", _on_skirmish_pressed, true))
	_map_editor_btn.pressed.connect(func(): _activate_menu_button(_map_editor_btn, "res://assets/audio/voice/map_editor.wav", _on_map_editor_pressed, true))
	_settings_btn.pressed.connect(func(): _activate_menu_button(_settings_btn, "res://assets/audio/voice/options.wav", func(): _open_overlay(_settings_overlay), false))
	_replay_btn.pressed.connect(func(): _activate_menu_button(_replay_btn, "res://assets/audio/voice/replay_theatre.wav", _on_replay_theatre_pressed, true))
	_quit_btn.pressed.connect(func(): get_tree().quit())
	_hull_cycle_btn.pressed.connect(_on_hull_cycle_pressed)
	_gfx_toggle_btn.pressed.connect(_on_graphics_toggled)
	_display_toggle_btn.pressed.connect(_on_display_toggled)
	_hud_layout_toggle_btn.pressed.connect(_on_hud_layout_toggled)
	_voice_mode_toggle_btn.pressed.connect(_on_voice_mode_toggled)
	_config_open_btn.pressed.connect(func(): _switch_overlay(_settings_overlay, _config_overlay))
	_hotkeys_open_btn.pressed.connect(func(): _switch_overlay(_settings_overlay, _hotkeys_overlay))
	_geothermal_toggle_btn.pressed.connect(_on_geothermal_toggled)
	_units_5e_toggle_btn.pressed.connect(_on_5e_units_toggled)
	_shield_panel_toggle_btn.pressed.connect(_on_shield_panel_toggled)
	_shield_pylon_toggle_btn.pressed.connect(_on_shield_pylon_toggled)
	_config_back_btn.pressed.connect(func(): _switch_overlay(_config_overlay, _settings_overlay))
	_health_bars_toggle_btn.pressed.connect(_on_health_bars_toggled)
	_hotkey_health_bars_btn.pressed.connect(func(): _begin_rebind("toggle_health_bars"))
	_hotkey_home_cam_btn.pressed.connect(func(): _begin_rebind("home_camera"))
	_hotkey_cycle_launcher_btn.pressed.connect(func(): _begin_rebind("cycle_launcher"))
	_hotkey_redeem_cap_btn.pressed.connect(func(): _begin_rebind("redeem_capacitor"))
	_hotkeys_reset_btn.pressed.connect(_on_hotkeys_reset)
	_hotkeys_back_btn.pressed.connect(func():
		_rebinding_action = ""
		_refresh_settings_buttons()
		_switch_overlay(_hotkeys_overlay, _settings_overlay)
	)
	_settings_close_btn.pressed.connect(func(): _close_overlay(_settings_overlay))
	_feature_close_btn.pressed.connect(func(): _close_overlay(_feature_overlay))

	_setup_music_volume_button()
	_settings_overlay.visible = false
	_config_overlay.visible = false
	_hotkeys_overlay.visible = false
	_feature_overlay.visible = false
	_setup_futuristic_voice_bus()
	if GameSession.is_transitioning(get_tree()):
		_fade_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
		_fade_overlay.visible = false
	else:
		_fade_overlay.color = Color(0.008, 0.012, 0.024, 1.0)
		var fade_in := create_tween()
		fade_in.tween_property(_fade_overlay, "color:a", 0.0, 0.28)
	_apply_moonbase_console_theme()
	UIThemeFX.install_backdrop(self, "main_menu")
	UIThemeFX.apply_to(self, Color(0.68, 0.80, 0.96, 0.96))


func _apply_moonbase_console_theme() -> void:
	# Moon-themed Y2K Aerospace Candy Pills on brushed regolith backdrop
	UIThemeFX.apply_candy_pill_button(_online_btn, Color(0.86, 0.18, 0.16), Color(1, 1, 1), true)      # Mars Oxide Red
	UIThemeFX.apply_candy_pill_button(_skirmish_btn, Color(0.18, 0.76, 0.36), Color(1, 1, 1), true)    # Helium Emerald
	UIThemeFX.apply_candy_pill_button(_hotseat_btn, Color(0.32, 0.54, 0.84), Color(1, 1, 1), true)     # Orbital Ion Blue
	UIThemeFX.apply_candy_pill_button(_map_editor_btn, Color(0.88, 0.50, 0.14), Color(1, 1, 1), true)  # Solar Flare Bronze
	UIThemeFX.apply_candy_pill_button(_settings_btn, Color(0.92, 0.72, 0.18), Color(1, 1, 1), true)    # Lunar Beacon Gold
	UIThemeFX.apply_candy_pill_button(_replay_btn, Color(0.38, 0.46, 0.62), Color(1, 1, 1), true)      # Polished Moon Titanium
	UIThemeFX.apply_candy_pill_button(_quit_btn, Color(0.32, 0.40, 0.56))                              # Basalt Titanium QUIT pill
	UIThemeFX.apply_candy_pill_button(_hull_cycle_btn, Color(0.34, 0.44, 0.62))
	UIThemeFX.apply_candy_pill_button(_gfx_toggle_btn, Color(0.28, 0.52, 0.80))
	UIThemeFX.apply_candy_pill_button(_display_toggle_btn, Color(0.86, 0.58, 0.16))
	UIThemeFX.apply_candy_pill_button(_hud_layout_toggle_btn, Color(0.22, 0.62, 0.86))
	UIThemeFX.apply_candy_pill_button(_voice_mode_toggle_btn, Color(0.54, 0.36, 0.84))
	UIThemeFX.apply_candy_pill_button(_config_open_btn, Color(0.18, 0.66, 0.78))
	UIThemeFX.apply_candy_pill_button(_hotkeys_open_btn, Color(0.28, 0.56, 0.88))
	UIThemeFX.apply_candy_pill_button(_geothermal_toggle_btn, Color(0.50, 0.28, 0.78))
	UIThemeFX.apply_candy_pill_button(_units_5e_toggle_btn, Color(0.32, 0.42, 0.60))
	UIThemeFX.apply_candy_pill_button(_shield_panel_toggle_btn, Color(0.42, 0.32, 0.68))
	UIThemeFX.apply_candy_pill_button(_shield_pylon_toggle_btn, Color(0.42, 0.32, 0.68))
	UIThemeFX.apply_candy_pill_button(_config_back_btn, Color(0.18, 0.74, 0.38))
	UIThemeFX.apply_candy_pill_button(_health_bars_toggle_btn, Color(0.18, 0.72, 0.56))
	UIThemeFX.apply_candy_pill_button(_hotkey_health_bars_btn, Color(0.30, 0.48, 0.76))
	UIThemeFX.apply_candy_pill_button(_hotkey_home_cam_btn, Color(0.30, 0.48, 0.76))
	UIThemeFX.apply_candy_pill_button(_hotkey_cycle_launcher_btn, Color(0.30, 0.48, 0.76))
	UIThemeFX.apply_candy_pill_button(_hotkey_redeem_cap_btn, Color(0.30, 0.48, 0.76))
	UIThemeFX.apply_candy_pill_button(_hotkeys_reset_btn, Color(0.76, 0.46, 0.16))
	UIThemeFX.apply_candy_pill_button(_hotkeys_back_btn, Color(0.18, 0.74, 0.38))
	UIThemeFX.apply_candy_pill_button(_settings_close_btn, Color(0.18, 0.74, 0.38))
	UIThemeFX.apply_candy_pill_button(_feature_close_btn, Color(0.18, 0.74, 0.38))
	_settings_overlay.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.09, 0.12, 0.21, 0.96), Color(0.72, 0.82, 0.96, 0.98), 14, 24.0, 20.0))
	_config_overlay.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.09, 0.12, 0.21, 0.96), Color(0.72, 0.82, 0.96, 0.98), 14, 24.0, 20.0))
	_hotkeys_overlay.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.09, 0.12, 0.21, 0.96), Color(0.72, 0.82, 0.96, 0.98), 14, 24.0, 20.0))
	_feature_overlay.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.09, 0.12, 0.21, 0.96), Color(0.72, 0.82, 0.96, 0.98), 14, 24.0, 20.0))
	_refresh_settings_buttons()
	_refresh_featured_citadel()


func _setup_futuristic_voice_bus() -> void:
	AudioController.ensure_voice_ai_bus()
	if _voice_player != null:
		_voice_player.bus = "VoiceAI"


func _on_main_menu_audio_ready() -> void:
	if not is_inside_tree() or _transitioning:
		return
	AudioController.ensure_global_menu_audio(get_tree())
	AudioController.play_menu_music(get_tree())
	if DisplayServer.get_name() == "headless":
		return
	var voice_path: String = _resolve_voice_path("res://assets/audio/voice/main_menu.wav")
	AudioController.play_global_voice_cue(get_tree(), voice_path, "menu_confirm", 0.92)


func _load_prototype_fonts() -> void:
	if ResourceLoader.exists(FONT_DISPLAY_PATH):
		_font_display = load(FONT_DISPLAY_PATH) as Font
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH) as Font
	if ResourceLoader.exists(FONT_SEMI_PATH):
		_font_semi = load(FONT_SEMI_PATH) as Font
	_apply_fonts_recursive(self)


func _apply_fonts_recursive(node: Node) -> void:
	if node is Label:
		var lbl := node as Label
		var sz: int = lbl.get_theme_font_size("font_size")
		var f: Font = _font_display if sz >= 24 else (_font_bold if sz >= 14 else _font_semi)
		if f != null:
			lbl.add_theme_font_override("font", f)
	elif node is Button:
		var btn := node as Button
		btn.focus_mode = Control.FOCUS_NONE
		var sz: int = btn.get_theme_font_size("font_size")
		var f: Font = _font_display if sz >= 18 else _font_bold
		if f != null:
			btn.add_theme_font_override("font", f)
	for child in node.get_children():
		_apply_fonts_recursive(child)


func _refresh_settings_buttons() -> void:
	_gfx_toggle_btn.text = "GRAPHICS: ULTRA (SSIL + SSR)" if _ultra_sdfgi else "GRAPHICS: HIGH"
	_display_toggle_btn.text = "DISPLAY: FULLSCREEN" if _fullscreen else "DISPLAY: WINDOWED"
	_hud_layout_toggle_btn.text = "HUD LAYOUT: %s" % GameSession.get_hud_layout_name()
	_voice_mode_toggle_btn.text = "ANNOUNCER AUDIO: %s" % GameSession.get_voice_mode_name()
	if _music_vol_toggle_btn != null:
		var pct: int = int(round(GameSession.music_volume * 100.0))
		_music_vol_toggle_btn.text = "SOUNDTRACK VOLUME: %s" % ("OFF" if pct <= 0 else ("%d%%" % pct))
		UIThemeFX.apply_candy_pill_button(_music_vol_toggle_btn, Color(0.24, 0.56, 0.86) if pct > 0 else Color(0.36, 0.40, 0.52))
	_geothermal_toggle_btn.text = "ENERGY SOURCE: %s" % GameSession.get_energy_source_name()
	UIThemeFX.apply_candy_pill_button(_geothermal_toggle_btn, Color(0.86, 0.42, 0.14) if GameSession.geothermal_vents else Color(0.50, 0.28, 0.78))
	_units_5e_toggle_btn.text = "5E BUILDINGS: %s" % GameSession.get_5e_units_label()
	UIThemeFX.apply_candy_pill_button(_units_5e_toggle_btn, Color(0.18, 0.72, 0.56) if GameSession.enable_5e_units else Color(0.32, 0.42, 0.60))
	_shield_panel_toggle_btn.text = "SHIELD PANEL DESTRUCTION: %s" % GameSession.get_shield_panel_destruction_label()
	UIThemeFX.apply_candy_pill_button(_shield_panel_toggle_btn, Color(0.88, 0.34, 0.22) if GameSession.shield_panel_destruction else Color(0.42, 0.32, 0.68))
	_shield_pylon_toggle_btn.text = "DESTRUCTIBLE SHIELD PYLONS: %s" % GameSession.get_destructible_shield_pylons_label()
	UIThemeFX.apply_candy_pill_button(_shield_pylon_toggle_btn, Color(0.88, 0.48, 0.16) if GameSession.destructible_shield_pylons else Color(0.42, 0.32, 0.68))
	_health_bars_toggle_btn.text = "SHOW HEALTH BARS: %s" % GameSession.get_show_health_bars_label()
	UIThemeFX.apply_candy_pill_button(_health_bars_toggle_btn, Color(0.18, 0.72, 0.56) if GameSession.show_health_bars else Color(0.36, 0.42, 0.56))
	_refresh_hotkey_btn(_hotkey_health_bars_btn, "toggle_health_bars", "TOGGLE HEALTH BARS KEY")
	_refresh_hotkey_btn(_hotkey_home_cam_btn, "home_camera", "HOME CAMERA KEY")
	_refresh_hotkey_btn(_hotkey_cycle_launcher_btn, "cycle_launcher", "CYCLE LAUNCHER KEY")
	_refresh_hotkey_btn(_hotkey_redeem_cap_btn, "redeem_capacitor", "REDEEM CAPACITOR KEY")


func _refresh_hotkey_btn(btn: Button, action_id: String, title: String) -> void:
	if btn == null:
		return
	if _rebinding_action == action_id:
		btn.text = "%s: PRESS ANY KEY (ESC CANCEL)" % title
		UIThemeFX.apply_candy_pill_button(btn, Color(0.92, 0.62, 0.14))
	else:
		btn.text = "%s: [%s]" % [title, GameSession.get_hotkey_label(action_id)]
		UIThemeFX.apply_candy_pill_button(btn, Color(0.30, 0.48, 0.76))


func _begin_rebind(action_id: String) -> void:
	_rebinding_action = action_id
	_refresh_settings_buttons()


func _input(event: InputEvent) -> void:
	if _rebinding_action.is_empty():
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode != KEY_ESCAPE:
				GameSession.set_hotkey(_rebinding_action, ke.keycode)
			_rebinding_action = ""
			_refresh_settings_buttons()
			get_viewport().set_input_as_handled()


func _refresh_featured_citadel() -> void:
	var fac: Dictionary = FACTIONS[_featured_faction % FACTIONS.size()]
	_hull_cycle_btn.text = "HULL: " + String(fac["code"])
	if _preview_3d != null:
		_preview_3d.set_preview_unit(0, _featured_faction, fac["color"])


func _resolve_voice_path(path: String) -> String:
	if ResourceLoader.exists(path):
		return path
	if path.ends_with(".mp3"):
		var wav_path := path.substr(0, path.length() - 4) + ".wav"
		if ResourceLoader.exists(wav_path):
			return wav_path
	elif path.ends_with(".wav"):
		var mp3_path := path.substr(0, path.length() - 4) + ".mp3"
		if ResourceLoader.exists(mp3_path):
			return mp3_path
	return path


func _get_voice_clip_length(voice_path: String) -> float:
	if GameSession.voice_mode != GameSession.VOICE_MODE_COMMS:
		return 0.0
	if _voice_cache.has(voice_path):
		return float(_voice_cache[voice_path])
	var dur: float = 0.0
	if ResourceLoader.exists(voice_path):
		var st := load(voice_path) as AudioStream
		if st != null:
			dur = maxf(0.0, st.get_length())
	_voice_cache[voice_path] = dur
	return dur


func _activate_menu_button(btn: Button, voice_path: String, on_complete: Callable, fade_full_screen: bool) -> void:
	if _transitioning:
		return
	_transitioning = true
	var resolved_voice: String = _resolve_voice_path(voice_path)
	AudioController.play_global_voice_cue(get_tree(), resolved_voice, "menu_confirm", 0.90)

	var tw := create_tween()
	var pulse_count: int = 2 if fade_full_screen else 3
	for _k in range(pulse_count):
		tw.tween_property(btn, "modulate", Color(1.85, 1.85, 1.85, 1.0), 0.11)
		tw.tween_property(btn, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.11)
	if not fade_full_screen:
		tw.parallel().tween_property(_command_deck, "modulate:a", 0.0, 0.32)
		tw.parallel().tween_property(_featured_badge, "modulate:a", 0.0, 0.32)
	await tw.finished
	_transitioning = false
	on_complete.call()


func _open_feature_overlay(title_txt: String, desc_txt: String) -> void:
	_feature_title.text = title_txt
	_feature_desc.text = desc_txt
	_open_overlay(_feature_overlay)


func _open_overlay(overlay: PanelContainer) -> void:
	overlay.modulate.a = 0.0
	overlay.visible = true
	var tw := create_tween()
	tw.tween_property(overlay, "modulate:a", 1.0, 0.24)


func _switch_overlay(from_overlay: PanelContainer, to_overlay: PanelContainer) -> void:
	if _transitioning:
		return
	_transitioning = true
	var tw_out := create_tween()
	tw_out.tween_property(from_overlay, "modulate:a", 0.0, 0.16)
	await tw_out.finished
	from_overlay.visible = false
	to_overlay.modulate.a = 0.0
	to_overlay.visible = true
	var tw_in := create_tween()
	tw_in.tween_property(to_overlay, "modulate:a", 1.0, 0.18)
	await tw_in.finished
	_transitioning = false


func _close_overlay(overlay: PanelContainer) -> void:
	if _transitioning:
		return
	_transitioning = true
	var tw := create_tween()
	tw.tween_property(overlay, "modulate:a", 0.0, 0.20)
	await tw.finished
	overlay.visible = false
	var tw_in := create_tween()
	tw_in.parallel().tween_property(_command_deck, "modulate:a", 1.0, 0.22)
	tw_in.parallel().tween_property(_featured_badge, "modulate:a", 1.0, 0.22)
	await tw_in.finished
	_transitioning = false


func _on_skirmish_pressed() -> void:
	GameSession.clear_replay_mode()
	GameSession.clear_custom_map_path()
	get_tree().root.set_meta("setup_preset_hotseat", false)
	get_tree().root.set_meta("featured_faction", _featured_faction)
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MatchSetup.tscn", 0.28, 0.26)


func _on_online_lobby_pressed() -> void:
	GameSession.clear_replay_mode()
	GameSession.clear_custom_map_path()
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/OnlineLobby.tscn", 0.28, 0.26)


func _on_hotseat_pressed() -> void:
	GameSession.clear_replay_mode()
	GameSession.clear_custom_map_path()
	get_tree().root.set_meta("setup_preset_hotseat", true)
	get_tree().root.set_meta("featured_faction", _featured_faction)
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MatchSetup.tscn", 0.28, 0.26)


func _on_map_editor_pressed() -> void:
	GameSession.clear_replay_mode()
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MapEditor.tscn", 0.26, 0.26)


func _on_replay_theatre_pressed() -> void:
	GameSession.clear_replay_mode()
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/ReplayTheatre.tscn", 0.26, 0.26)


func _on_graphics_toggled() -> void:
	_ultra_sdfgi = not _ultra_sdfgi
	GameSession.ultra_sdfgi = _ultra_sdfgi
	GameSession.save_settings()
	get_tree().root.set_meta("ultra_sdfgi", _ultra_sdfgi)
	_refresh_settings_buttons()


func _on_display_toggled() -> void:
	_fullscreen = not _fullscreen
	if _fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1600, 900))
	_refresh_settings_buttons()


func _on_hud_layout_toggled() -> void:
	GameSession.cycle_hud_layout_mode()
	_refresh_settings_buttons()


func _on_voice_mode_toggled() -> void:
	GameSession.cycle_voice_mode()
	_refresh_settings_buttons()


func _setup_music_volume_button() -> void:
	if _voice_mode_toggle_btn == null:
		return
	var parent_box := _voice_mode_toggle_btn.get_parent()
	if parent_box == null:
		return
	_music_vol_toggle_btn = Button.new()
	_music_vol_toggle_btn.name = "SettingsMusicVolBtn"
	_music_vol_toggle_btn.custom_minimum_size = _voice_mode_toggle_btn.custom_minimum_size
	_music_vol_toggle_btn.focus_mode = Control.FOCUS_NONE
	_music_vol_toggle_btn.add_theme_font_size_override("font_size", _voice_mode_toggle_btn.get_theme_font_size("font_size"))
	if _font_bold != null:
		_music_vol_toggle_btn.add_theme_font_override("font", _font_bold)
	_music_vol_toggle_btn.pressed.connect(func():
		var steps: Array[float] = [1.0, 0.72, 0.40, 0.0]
		var cur: float = GameSession.music_volume
		var next_val: float = 0.72
		for i in range(steps.size()):
			if absf(cur - steps[i]) < 0.08:
				next_val = steps[(i + 1) % steps.size()]
				break
		GameSession.set_music_volume(next_val)
		AudioController.sync_music_bus_volume()
		_refresh_settings_buttons()
	)
	parent_box.add_child(_music_vol_toggle_btn)
	parent_box.move_child(_music_vol_toggle_btn, _voice_mode_toggle_btn.get_index() + 1)


func _on_geothermal_toggled() -> void:
	GameSession.toggle_geothermal_vents()
	_refresh_settings_buttons()


func _on_5e_units_toggled() -> void:
	GameSession.toggle_enable_5e_units()
	_refresh_settings_buttons()


func _on_shield_panel_toggled() -> void:
	GameSession.toggle_shield_panel_destruction()
	_refresh_settings_buttons()


func _on_shield_pylon_toggled() -> void:
	GameSession.toggle_destructible_shield_pylons()
	_refresh_settings_buttons()


func _on_health_bars_toggled() -> void:
	GameSession.toggle_show_health_bars()
	_refresh_settings_buttons()


func _on_hotkeys_reset() -> void:
	_rebinding_action = ""
	GameSession.reset_hotkeys()
	_refresh_settings_buttons()


func _on_hull_cycle_pressed() -> void:
	_featured_faction = (_featured_faction + 1) % FACTIONS.size()
	_refresh_featured_citadel()
