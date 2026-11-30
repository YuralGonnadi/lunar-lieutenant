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
@onready var _gfx_toggle_btn: Button = %SettingsGfxBtn
@onready var _display_toggle_btn: Button = %SettingsDisplayBtn
@onready var _settings_close_btn: Button = %SettingsCloseBtn
@onready var _feature_overlay: PanelContainer = %FeatureOverlay
@onready var _feature_title: Label = %FeatureTitle
@onready var _feature_desc: Label = %FeatureDesc
@onready var _feature_close_btn: Button = %FeatureCloseBtn
@onready var _fade_overlay: ColorRect = %FadeOverlay
@onready var _voice_player: AudioStreamPlayer = %VoicePlayer


func _ready() -> void:
	GameSession.apply_native_display_resolution()
	_load_prototype_fonts()
	_ultra_sdfgi = GameSession.ultra_sdfgi
	_fullscreen = DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED

	var sn := get_node_or_null("/root/SteamNet")
	if sn != null:
		sn.leave_lobby()
	_online_btn.pressed.connect(func(): _activate_menu_button(_online_btn, "res://assets/audio/voice/multiplayer.mp3", _on_online_lobby_pressed, true))
	_hotseat_btn.pressed.connect(func(): _activate_menu_button(_hotseat_btn, "res://assets/audio/voice/multiplayer.mp3", _on_hotseat_pressed, true))
	_skirmish_btn.pressed.connect(func(): _activate_menu_button(_skirmish_btn, "res://assets/audio/voice/single_player.mp3", _on_skirmish_pressed, true))
	_map_editor_btn.pressed.connect(func(): _activate_menu_button(_map_editor_btn, "res://assets/audio/voice/map_editor.mp3", func(): _open_feature_overlay("MAP EDITOR", "Sector Terraformer & Custom Basin Forge — Coming in a future update."), false))
	_settings_btn.pressed.connect(func(): _activate_menu_button(_settings_btn, "res://assets/audio/voice/options.mp3", func(): _open_overlay(_settings_overlay), false))
	_replay_btn.pressed.connect(func(): _activate_menu_button(_replay_btn, "res://assets/audio/voice/replay_theatre.mp3", func(): _open_feature_overlay("REPLAY THEATRE", "Match Telemetry & Turn Replay Archive — Coming in a future update."), false))
	_quit_btn.pressed.connect(func(): get_tree().quit())
	_hull_cycle_btn.pressed.connect(_on_hull_cycle_pressed)
	_gfx_toggle_btn.pressed.connect(_on_graphics_toggled)
	_display_toggle_btn.pressed.connect(_on_display_toggled)
	_settings_close_btn.pressed.connect(func(): _close_overlay(_settings_overlay))
	_feature_close_btn.pressed.connect(func(): _close_overlay(_feature_overlay))

	_settings_overlay.visible = false
	_feature_overlay.visible = false
	_setup_futuristic_voice_bus()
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
	UIThemeFX.apply_candy_pill_button(_settings_close_btn, Color(0.18, 0.74, 0.38))
	UIThemeFX.apply_candy_pill_button(_feature_close_btn, Color(0.18, 0.74, 0.38))
	_settings_overlay.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.09, 0.12, 0.21, 0.96), Color(0.72, 0.82, 0.96, 0.98), 14, 24.0, 20.0))
	_feature_overlay.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.09, 0.12, 0.21, 0.96), Color(0.72, 0.82, 0.96, 0.98), 14, 24.0, 20.0))
	_refresh_settings_buttons()
	_refresh_featured_citadel()


func _setup_futuristic_voice_bus() -> void:
	AudioController.ensure_voice_ai_bus()
	if _voice_player != null:
		_voice_player.bus = "VoiceAI"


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
	_gfx_toggle_btn.text = "GRAPHICS: ULTRA 4K (SDFGI)" if _ultra_sdfgi else "GRAPHICS: HIGH 4K (DIRECTX 12)"
	_display_toggle_btn.text = "DISPLAY: FULLSCREEN" if _fullscreen else "DISPLAY: WINDOWED"


func _refresh_featured_citadel() -> void:
	var fac: Dictionary = FACTIONS[_featured_faction % FACTIONS.size()]
	_hull_cycle_btn.text = "HULL: " + String(fac["code"])
	if _preview_3d != null:
		_preview_3d.set_preview_unit(0, _featured_faction, fac["color"])


func _activate_menu_button(btn: Button, voice_path: String, on_complete: Callable, fade_full_screen: bool) -> void:
	if _transitioning:
		return
	_transitioning = true
	if _voice_player != null and ResourceLoader.exists(voice_path):
		var stream: AudioStream = _voice_cache.get(voice_path) as AudioStream
		if stream == null:
			stream = load(voice_path) as AudioStream
			_voice_cache[voice_path] = stream
		if stream != null:
			_voice_player.stream = stream
			_voice_player.play()

	var tw := create_tween()
	for _k in range(3):
		tw.tween_property(btn, "modulate", Color(1.85, 1.85, 1.85, 1.0), 0.13)
		tw.tween_property(btn, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.13)
	if fade_full_screen:
		tw.tween_property(_fade_overlay, "color:a", 1.0, 0.36)
	else:
		tw.parallel().tween_property(_command_deck, "modulate:a", 0.0, 0.36)
		tw.parallel().tween_property(_featured_badge, "modulate:a", 0.0, 0.36)
	await tw.finished
	if fade_full_screen and _voice_player != null and _voice_player.playing:
		var wait_t := 0.0
		while _voice_player.playing and wait_t < 1.2:
			await get_tree().process_frame
			wait_t += get_process_delta_time()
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
	get_tree().root.set_meta("setup_preset_hotseat", false)
	get_tree().root.set_meta("featured_faction", _featured_faction)
	get_tree().change_scene_to_file("res://scenes/ui/MatchSetup.tscn")


func _on_online_lobby_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/OnlineLobby.tscn")


func _on_hotseat_pressed() -> void:
	get_tree().root.set_meta("setup_preset_hotseat", true)
	get_tree().root.set_meta("featured_faction", _featured_faction)
	get_tree().change_scene_to_file("res://scenes/ui/MatchSetup.tscn")


func _on_graphics_toggled() -> void:
	_ultra_sdfgi = not _ultra_sdfgi
	GameSession.ultra_sdfgi = _ultra_sdfgi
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


func _on_hull_cycle_pressed() -> void:
	_featured_faction = (_featured_faction + 1) % FACTIONS.size()
	_refresh_featured_citadel()
