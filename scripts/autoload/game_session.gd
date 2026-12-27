extends Node
## Global campaign launch router and persistent settings store (user://settings.cfg).

const SETTINGS_PATH: String = "user://settings.cfg"

var launch_mode: String = "default"   # "default", "new", "load"
var scenario_id: String = "default"
var active_mods: PackedStringArray = PackedStringArray()
var player_nation_id: String = "valoria"
var ai_difficulty: String = "balanced"
var fog_of_war_enabled: bool = true
var observer_mode: bool = false
var pending_loaded_world: WorldState = null
var pending_warnings: Array[String] = []

## Persisted settings.
var master_volume: float = 0.85
var music_volume: float = 0.35
var sfx_volume: float = 0.85
var ui_scale: float = 1.0
var fps_cap: int = 60
var onboarding_completed: bool = false


func _ready() -> void:
	load_settings()
	apply_settings()


func configure_new_campaign(
	p_scenario_id: String,
	p_active_mods: PackedStringArray,
	p_nation_id: String,
	p_difficulty: String,
	p_fog_enabled: bool,
	p_warnings: Array[String] = [],
	p_observer_mode: bool = false
) -> void:
	launch_mode = "new"
	scenario_id = p_scenario_id
	active_mods = p_active_mods
	player_nation_id = p_nation_id
	ai_difficulty = p_difficulty
	fog_of_war_enabled = p_fog_enabled
	observer_mode = p_observer_mode
	pending_loaded_world = null
	pending_warnings = p_warnings.duplicate()


func configure_loaded_campaign(world: WorldState, p_active_mods: PackedStringArray = PackedStringArray()) -> void:
	launch_mode = "load"
	active_mods = p_active_mods.duplicate()
	pending_loaded_world = world
	pending_warnings.clear()
	if world != null:
		scenario_id = world.scenario_id
		player_nation_id = world.player_nation_id
		ai_difficulty = world.ai_difficulty
		fog_of_war_enabled = world.fog_of_war_enabled
		observer_mode = (world.player_nation_id == "")


func consume_loaded_world() -> WorldState:
	var w: WorldState = pending_loaded_world
	pending_loaded_world = null
	launch_mode = "default"
	return w


func reset_to_default() -> void:
	launch_mode = "default"
	scenario_id = "default"
	active_mods = PackedStringArray()
	pending_loaded_world = null
	pending_warnings.clear()


func load_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	master_volume = clampf(float(cfg.get_value("audio", "master_volume", 0.85)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", 0.35)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", 0.85)), 0.0, 1.0)
	ui_scale = clampf(float(cfg.get_value("display", "ui_scale", 1.0)), 0.85, 1.25)
	var raw_fps: int = int(cfg.get_value("display", "fps_cap", 60))
	fps_cap = 30 if raw_fps <= 30 else 60
	onboarding_completed = bool(cfg.get_value("tutorial", "onboarding_completed", false))


func save_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("display", "ui_scale", ui_scale)
	cfg.set_value("display", "fps_cap", fps_cap)
	cfg.set_value("tutorial", "onboarding_completed", onboarding_completed)
	cfg.save(SETTINGS_PATH)


func apply_settings() -> void:
	Engine.max_fps = fps_cap
	var audio_node: Node = get_node_or_null("/root/AudioManager")
	if audio_node != null and audio_node.has_method("apply_volumes"):
		audio_node.call("apply_volumes", master_volume, music_volume, sfx_volume)
	if DisplayServer.get_name() != "headless":
		var win: Window = get_tree().root
		if win != null:
			win.content_scale_factor = ui_scale
