class_name FleetData
extends RefCounted
## Pure simulation model for a naval fleet operating in sea zones.

const SCHEMA_VERSION: String = "1.0.0"

var id: String = ""
var nation_id: String = ""
var sea_zone_id: int = -1
var ships: int = 0
var max_ships: int = 0
var out_of_supply: bool = false
var moved_this_turn: bool = false


func add_ships(count: int) -> void:
	ships += count
	max_ships += count


func merge_from(other: FleetData) -> void:
	if other == null:
		return
	ships += other.ships
	max_ships += other.max_ships
	out_of_supply = out_of_supply or other.out_of_supply


func apply_losses(losses: int) -> int:
	var actual: int = mini(ships, maxi(0, losses))
	ships -= actual
	return actual


func format_strength() -> String:
	return "%d SHP" % ships


func to_dict() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"id": id,
		"nation_id": nation_id,
		"sea_zone_id": sea_zone_id,
		"ships": ships,
		"max_ships": max_ships,
		"out_of_supply": out_of_supply,
		"moved_this_turn": moved_this_turn,
	}


static func from_dict(data: Dictionary) -> FleetData:
	var f: FleetData = FleetData.new()
	f.id = String(data.get("id", ""))
	f.nation_id = String(data.get("nation_id", ""))
	f.sea_zone_id = int(data.get("sea_zone_id", -1))
	f.ships = int(data.get("ships", 0))
	f.max_ships = int(data.get("max_ships", f.ships))
	f.out_of_supply = bool(data.get("out_of_supply", false))
	f.moved_this_turn = bool(data.get("moved_this_turn", false))
	return f
