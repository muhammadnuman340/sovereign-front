class_name OrderData
extends RefCounted
## Pure simulation model for a queued turn order (land move, amphibious assault, fleet move, air mission).

const SCHEMA_VERSION: String = "1.0.0"
const TYPE_MOVE_ARMY: String = "MOVE_ARMY"
const TYPE_AMPHIBIOUS_ASSAULT: String = "AMPHIBIOUS_ASSAULT"
const TYPE_MOVE_FLEET: String = "MOVE_FLEET"
const TYPE_AIR_MISSION: String = "AIR_MISSION"

var id: String = ""
var nation_id: String = ""
var order_type: String = TYPE_MOVE_ARMY
var unit_id: String = ""
var from_province_id: int = -1
var to_province_id: int = -1
var mission: String = ""


func to_dict() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"id": id,
		"nation_id": nation_id,
		"order_type": order_type,
		"unit_id": unit_id,
		"from_province_id": from_province_id,
		"to_province_id": to_province_id,
		"mission": mission,
	}


static func from_dict(data: Dictionary) -> OrderData:
	var o: OrderData = OrderData.new()
	o.id = String(data.get("id", ""))
	o.nation_id = String(data.get("nation_id", ""))
	o.order_type = String(data.get("order_type", TYPE_MOVE_ARMY))
	o.unit_id = String(data.get("unit_id", ""))
	o.from_province_id = int(data.get("from_province_id", -1))
	o.to_province_id = int(data.get("to_province_id", -1))
	o.mission = String(data.get("mission", ""))
	return o
