class_name ProvinceData
extends RefCounted
## Pure simulation data model for a single land province or navigable sea zone.
## Contains zero Node, Scene, UI, or Texture references.

const SCHEMA_VERSION: String = "1.0.0"

var id: int = 0
var name: String = ""
var is_sea: bool = false
var is_coastal: bool = false
var terrain: String = "plains"
var base_tax: int = 0
var base_manpower: int = 0
var supply_limit: int = 10
var is_vp: bool = false
var center_x: float = 0.0
var center_y: float = 0.0
var neighbors: PackedInt32Array = PackedInt32Array()
var adjacent_sea_zones: PackedInt32Array = PackedInt32Array()
var owner_id: String = ""
var occupier_id: String = ""

## Phase 2 alias so combat/diplomacy code can use controller_id seamlessly.
var controller_id: String:
	get:
		return occupier_id
	set(value):
		occupier_id = value

## Phase 2 infrastructure & supply state.
var industry_lvl: int = 0
var fort_lvl: int = 0
var infra_lvl: int = 1
var airbase_lvl: int = 0
var port_lvl: int = 0
var unrest: float = 0.0
var in_supply: bool = true


static func from_dict(data: Dictionary) -> ProvinceData:
	var prov: ProvinceData = ProvinceData.new()
	prov.id = int(data.get("id", 0))
	prov.name = String(data.get("name", ""))
	prov.is_sea = bool(data.get("is_sea", false))
	prov.is_coastal = bool(data.get("is_coastal", false))
	prov.terrain = String(data.get("terrain", "ocean" if prov.is_sea else "plains"))
	prov.base_tax = int(data.get("base_tax", 0))
	prov.base_manpower = int(data.get("base_manpower", 0))
	prov.supply_limit = int(data.get("supply_limit", 10))
	prov.is_vp = bool(data.get("is_vp", false))
	prov.center_x = float(data.get("center_x", 0.0))
	prov.center_y = float(data.get("center_y", 0.0))

	var raw_neighbors: Variant = data.get("neighbors", [])
	if raw_neighbors is Array:
		var arr_n: Array = raw_neighbors as Array
		var parsed_n: PackedInt32Array = PackedInt32Array()
		for item: Variant in arr_n:
			parsed_n.append(int(item))
		prov.neighbors = parsed_n

	var raw_seas: Variant = data.get("adjacent_sea_zones", [])
	if raw_seas is Array:
		var arr_s: Array = raw_seas as Array
		var parsed_s: PackedInt32Array = PackedInt32Array()
		for item: Variant in arr_s:
			parsed_s.append(int(item))
		prov.adjacent_sea_zones = parsed_s

	prov.owner_id = String(data.get("owner_id", ""))
	var ctrl_default: String = String(data.get("occupier_id", prov.owner_id))
	prov.occupier_id = String(data.get("controller_id", ctrl_default))

	prov.industry_lvl = clampi(int(data.get("industry_lvl", 0)), 0, 5)
	prov.fort_lvl = clampi(int(data.get("fort_lvl", 0)), 0, 5)
	prov.infra_lvl = clampi(int(data.get("infra_lvl", 0 if prov.is_sea else 1)), 0, 5)
	prov.airbase_lvl = clampi(int(data.get("airbase_lvl", 0)), 0, 5)
	prov.port_lvl = clampi(int(data.get("port_lvl", 0)), 0, 5)
	prov.unrest = clampf(float(data.get("unrest", 0.0)), 0.0, 1.0)
	prov.in_supply = bool(data.get("in_supply", true))
	return prov


func to_dict() -> Dictionary:
	var neighbors_arr: Array[int] = []
	for n_id: int in neighbors:
		neighbors_arr.append(n_id)

	var sea_arr: Array[int] = []
	for s_id: int in adjacent_sea_zones:
		sea_arr.append(s_id)

	return {
		"schema_version": SCHEMA_VERSION,
		"id": id,
		"name": name,
		"is_sea": is_sea,
		"is_coastal": is_coastal,
		"adjacent_sea_zones": sea_arr,
		"terrain": terrain,
		"base_tax": base_tax,
		"base_manpower": base_manpower,
		"supply_limit": supply_limit,
		"is_vp": is_vp,
		"center_x": center_x,
		"center_y": center_y,
		"neighbors": neighbors_arr,
		"owner_id": owner_id,
		"occupier_id": occupier_id,
		"controller_id": occupier_id,
		"industry_lvl": industry_lvl,
		"fort_lvl": fort_lvl,
		"infra_lvl": infra_lvl,
		"airbase_lvl": airbase_lvl,
		"port_lvl": port_lvl,
		"unrest": unrest,
		"in_supply": in_supply,
	}


func get_building_level(building_type: String) -> int:
	match building_type:
		"industry":
			return industry_lvl
		"fort":
			return fort_lvl
		"infra":
			return infra_lvl
		"airbase":
			return airbase_lvl
		"port":
			return port_lvl
		_:
			return 0


func set_building_level(building_type: String, level: int) -> bool:
	var clamped: int = clampi(level, 0, 5)
	match building_type:
		"industry":
			industry_lvl = clamped
			return true
		"fort":
			fort_lvl = clamped
			return true
		"infra":
			infra_lvl = clamped
			return true
		"airbase":
			airbase_lvl = clamped
			return true
		"port":
			if not is_coastal:
				return false
			port_lvl = clamped
			return true
		_:
			return false


func get_center() -> Vector2:
	return Vector2(center_x, center_y)


func is_occupied() -> bool:
	return (not is_sea) and (owner_id != "") and (occupier_id != "") and (occupier_id != owner_id)
