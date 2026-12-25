class_name ArmyData
extends RefCounted
## Pure simulation model for a combined-arms land army occupying a province.

const SCHEMA_VERSION: String = "1.0.0"

var id: String = ""
var nation_id: String = ""
var province_id: int = -1
var infantry: int = 0
var max_infantry: int = 0
var armor: int = 0
var max_armor: int = 0
var artillery: int = 0
var max_artillery: int = 0
var entrenchment: int = 0
var morale: float = 1.0
var out_of_supply: bool = false
var moved_this_turn: bool = false


func get_total_strength() -> int:
	return infantry + armor + artillery


func get_max_strength() -> int:
	return max_infantry + max_armor + max_artillery


func format_strength() -> String:
	var total: int = get_total_strength()
	if total >= 1000:
		return "%.1fK" % (float(total) / 1000.0)
	return str(total)


func get_unit_count_summary() -> String:
	var parts: Array[String] = []
	if infantry > 0:
		parts.append("INF %d" % infantry)
	if armor > 0:
		parts.append("ARM %d" % armor)
	if artillery > 0:
		parts.append("ART %d" % artillery)
	if parts.is_empty():
		return "Empty"
	return "  |  ".join(parts)


func add_regiment(unit_type: String, strength: int) -> void:
	match unit_type:
		"infantry":
			infantry += strength
			max_infantry += strength
		"armor":
			armor += strength
			max_armor += strength
		"artillery":
			artillery += strength
			max_artillery += strength


func merge_from(other: ArmyData) -> void:
	if other == null:
		return
	infantry += other.infantry
	max_infantry += other.max_infantry
	armor += other.armor
	max_armor += other.max_armor
	artillery += other.artillery
	max_artillery += other.max_artillery
	entrenchment = mini(entrenchment, other.entrenchment)
	morale = clampf((morale + other.morale) * 0.5, 0.1, 1.0)
	out_of_supply = out_of_supply or other.out_of_supply


func apply_losses(losses: int) -> int:
	var total: int = get_total_strength()
	if total <= 0 or losses <= 0:
		return 0
	var actual: int = mini(total, losses)
	var remaining: int = actual

	# Distribute losses proportionally across infantry, artillery, then armor.
	var inf_loss: int = mini(infantry, int(round(float(actual) * (float(infantry) / float(total)))))
	var art_loss: int = mini(artillery, int(round(float(actual) * (float(artillery) / float(total)))))
	var arm_loss: int = mini(armor, remaining - inf_loss - art_loss)
	if arm_loss < 0:
		arm_loss = 0

	infantry -= inf_loss
	artillery -= art_loss
	armor -= arm_loss

	# Fix any rounding remainder deterministically.
	var applied: int = inf_loss + art_loss + arm_loss
	while applied < actual:
		if infantry > 0:
			infantry -= 1
			applied += 1
		elif artillery > 0:
			artillery -= 1
			applied += 1
		elif armor > 0:
			armor -= 1
			applied += 1
		else:
			break
	return applied


func to_dict() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"id": id,
		"nation_id": nation_id,
		"province_id": province_id,
		"infantry": infantry,
		"max_infantry": max_infantry,
		"armor": armor,
		"max_armor": max_armor,
		"artillery": artillery,
		"max_artillery": max_artillery,
		"entrenchment": entrenchment,
		"morale": morale,
		"out_of_supply": out_of_supply,
		"moved_this_turn": moved_this_turn,
	}


static func from_dict(data: Dictionary) -> ArmyData:
	var a: ArmyData = ArmyData.new()
	a.id = String(data.get("id", ""))
	a.nation_id = String(data.get("nation_id", ""))
	a.province_id = int(data.get("province_id", -1))
	a.infantry = int(data.get("infantry", 0))
	a.max_infantry = int(data.get("max_infantry", a.infantry))
	a.armor = int(data.get("armor", 0))
	a.max_armor = int(data.get("max_armor", a.armor))
	a.artillery = int(data.get("artillery", 0))
	a.max_artillery = int(data.get("max_artillery", a.artillery))
	a.entrenchment = clampi(int(data.get("entrenchment", 0)), 0, 3)
	a.morale = clampf(float(data.get("morale", 1.0)), 0.0, 1.0)
	a.out_of_supply = bool(data.get("out_of_supply", false))
	a.moved_this_turn = bool(data.get("moved_this_turn", false))
	return a
