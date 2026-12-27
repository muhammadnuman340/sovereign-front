class_name NationData
extends RefCounted
## Pure simulation data model for a sovereign nation.
## Contains zero Node, Scene, UI, or Texture references.

const SCHEMA_VERSION: String = "1.0.0"

var id: String = ""
var name: String = ""
var adjective: String = ""
var color_hex: String = "#888888"
var ideology: String = "republic"
var capital_id: int = -1
var treasury: int = 0
var manpower: int = 0
var starting_provinces: PackedInt32Array = PackedInt32Array()
var flag_pattern: String = "tricolor_v"
var flag_colors: PackedStringArray = PackedStringArray()
var ruler: String = ""
var bio: String = ""

## Phase 2 stability, war exhaustion, and per-turn telemetry.
var stability: float = 0.78
var war_exhaustion: float = 0.0
var last_gross_tax: int = 0
var last_upkeep: int = 0
var last_net_treasury: int = 0
var last_net_manpower: int = 0

## Phase 3 research tech tree & policy state.
var research_points_per_turn: float = 10.0
var active_tech_id: String = ""
var tech_progress: float = 0.0
var completed_techs: Array[String] = []
var active_policies: Dictionary = {}   # policy_id -> remaining_turns (int)
var policy_cooldowns: Dictionary = {}  # policy_id -> remaining_turns (int)


static func from_dict(data: Dictionary) -> NationData:
	var nation: NationData = NationData.new()
	nation.id = String(data.get("id", ""))
	nation.name = String(data.get("name", ""))
	nation.adjective = String(data.get("adjective", ""))
	nation.color_hex = String(data.get("color_hex", "#888888"))
	nation.ideology = String(data.get("ideology", "republic"))
	nation.capital_id = int(data.get("capital_id", -1))
	nation.treasury = int(data.get("treasury", 0))
	nation.manpower = int(data.get("manpower", 0))

	var raw_provs: Variant = data.get("starting_provinces", [])
	if raw_provs is Array:
		var arr_p: Array = raw_provs as Array
		var parsed_p: PackedInt32Array = PackedInt32Array()
		for item: Variant in arr_p:
			parsed_p.append(int(item))
		nation.starting_provinces = parsed_p

	nation.flag_pattern = String(data.get("flag_pattern", "tricolor_v"))
	var raw_colors: Variant = data.get("flag_colors", [])
	if raw_colors is Array:
		var arr_c: Array = raw_colors as Array
		var parsed_c: PackedStringArray = PackedStringArray()
		for item: Variant in arr_c:
			parsed_c.append(String(item))
		nation.flag_colors = parsed_c
	nation.ruler = String(data.get("ruler", ""))
	nation.bio = String(data.get("bio", ""))

	nation.stability = clampf(float(data.get("stability", 0.78)), 0.0, 1.0)
	nation.war_exhaustion = clampf(float(data.get("war_exhaustion", 0.0)), 0.0, 1.0)
	nation.last_gross_tax = int(data.get("last_gross_tax", 0))
	nation.last_upkeep = int(data.get("last_upkeep", 0))
	nation.last_net_treasury = int(data.get("last_net_treasury", 0))
	nation.last_net_manpower = int(data.get("last_net_manpower", 0))

	nation.research_points_per_turn = float(data.get("research_points_per_turn", 10.0))
	nation.active_tech_id = String(data.get("active_tech_id", ""))
	nation.tech_progress = float(data.get("tech_progress", 0.0))
	var raw_techs: Variant = data.get("completed_techs", [])
	if raw_techs is Array:
		var arr_t: Array = raw_techs as Array
		for item: Variant in arr_t:
			nation.completed_techs.append(String(item))

	var raw_ap: Variant = data.get("active_policies", {})
	if raw_ap is Dictionary:
		var dict_ap: Dictionary = raw_ap as Dictionary
		for k_v: Variant in dict_ap.keys():
			nation.active_policies[String(k_v)] = int(dict_ap[k_v])

	var raw_cd: Variant = data.get("policy_cooldowns", {})
	if raw_cd is Dictionary:
		var dict_cd: Dictionary = raw_cd as Dictionary
		for k_v: Variant in dict_cd.keys():
			nation.policy_cooldowns[String(k_v)] = int(dict_cd[k_v])

	return nation


func to_dict() -> Dictionary:
	var provs_arr: Array[int] = []
	for p_id: int in starting_provinces:
		provs_arr.append(p_id)

	var colors_arr: Array[String] = []
	for c_hex: String in flag_colors:
		colors_arr.append(c_hex)

	return {
		"schema_version": SCHEMA_VERSION,
		"id": id,
		"name": name,
		"adjective": adjective,
		"color_hex": color_hex,
		"ideology": ideology,
		"capital_id": capital_id,
		"treasury": treasury,
		"manpower": manpower,
		"starting_provinces": provs_arr,
		"flag_pattern": flag_pattern,
		"flag_colors": colors_arr,
		"ruler": ruler,
		"bio": bio,
		"stability": stability,
		"war_exhaustion": war_exhaustion,
		"last_gross_tax": last_gross_tax,
		"last_upkeep": last_upkeep,
		"last_net_treasury": last_net_treasury,
		"last_net_manpower": last_net_manpower,
		"research_points_per_turn": research_points_per_turn,
		"active_tech_id": active_tech_id,
		"tech_progress": tech_progress,
		"completed_techs": completed_techs.duplicate(),
		"active_policies": active_policies.duplicate(true),
		"policy_cooldowns": policy_cooldowns.duplicate(true),
	}


func get_color() -> Color:
	return Color.html(color_hex)
