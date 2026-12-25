class_name AirWingData
extends RefCounted
## Pure simulation model for an air wing stationed at an airbase province.

const SCHEMA_VERSION: String = "1.0.0"
const MISSION_IDLE: String = "IDLE"
const MISSION_AIR_SUPERIORITY: String = "AIR_SUPERIORITY"
const MISSION_GROUND_SUPPORT: String = "GROUND_SUPPORT"

var id: String = ""
var nation_id: String = ""
var base_province_id: int = -1
var aircraft: int = 0
var max_aircraft: int = 0
var mission: String = MISSION_IDLE
var target_province_id: int = -1


func add_aircraft(count: int) -> void:
	aircraft += count
	max_aircraft += count


func merge_from(other: AirWingData) -> void:
	if other == null:
		return
	aircraft += other.aircraft
	max_aircraft += other.max_aircraft


func apply_losses(losses: int) -> int:
	var actual: int = mini(aircraft, maxi(0, losses))
	aircraft -= actual
	return actual


func format_strength() -> String:
	return "%d AIR" % aircraft


func to_dict() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"id": id,
		"nation_id": nation_id,
		"base_province_id": base_province_id,
		"aircraft": aircraft,
		"max_aircraft": max_aircraft,
		"mission": mission,
		"target_province_id": target_province_id,
	}


static func from_dict(data: Dictionary) -> AirWingData:
	var w: AirWingData = AirWingData.new()
	w.id = String(data.get("id", ""))
	w.nation_id = String(data.get("nation_id", ""))
	w.base_province_id = int(data.get("base_province_id", -1))
	w.aircraft = int(data.get("aircraft", 0))
	w.max_aircraft = int(data.get("max_aircraft", w.aircraft))
	w.mission = String(data.get("mission", MISSION_IDLE))
	w.target_province_id = int(data.get("target_province_id", -1))
	return w
