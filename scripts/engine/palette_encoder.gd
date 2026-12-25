class_name PaletteEncoder
extends RefCounted
## Pure RGBA8 byte-buffer encoder for the 256x2 GPU map palette texture.
## Supports 6 instant GPU map modes while preserving backward compatibility.
## Row 0 (y=0): base/owner RGB, alpha = cell type (0 border, 128 sea, 255 land).
## Row 1 (y=1): occupier RGB, alpha = bitfield (bit 0 occupied, bit 1 fog, bit 2 highlight).

const PALETTE_WIDTH: int = 256
const PALETTE_HEIGHT: int = 2
const BYTES_PER_PIXEL: int = 4

const TYPE_BORDER: int = 0
const TYPE_SEA: int = 128
const TYPE_LAND: int = 255

const FLAG_OCCUPIED: int = 1
const FLAG_FOGGED: int = 2
const FLAG_HIGHLIGHTED: int = 4

const MODE_POLITICAL: String = "political"
const MODE_TERRAIN: String = "terrain"
const MODE_DIPLOMACY: String = "diplomacy"
const MODE_SUPPLY: String = "supply"
const MODE_ECONOMY: String = "economy"
const MODE_UNREST: String = "unrest"

const ALL_MODES: Array[String] = [
	MODE_POLITICAL, MODE_TERRAIN, MODE_DIPLOMACY,
	MODE_SUPPLY, MODE_ECONOMY, MODE_UNREST
]

const TERRAIN_COLORS: Dictionary = {
	"plains": Color(0.56, 0.64, 0.36),
	"forest": Color(0.24, 0.44, 0.27),
	"hills": Color(0.60, 0.50, 0.34),
	"mountains": Color(0.46, 0.44, 0.42),
	"desert": Color(0.76, 0.66, 0.42),
	"marsh": Color(0.32, 0.45, 0.40),
	"urban": Color(0.66, 0.44, 0.36),
}


static func encode_palette(
	world: WorldState,
	mode: String = MODE_POLITICAL,
	viewer_nation_id: String = "",
	highlighted_ids: Dictionary = {}
) -> PackedByteArray:
	var viewer: String = viewer_nation_id if viewer_nation_id != "" else (world.player_nation_id if world != null else "")
	var fogged: Dictionary = FogEngine.get_fogged_ids(world) if world != null else {}
	return encode_palette_rgba8(world, fogged, highlighted_ids, mode, viewer)


static func encode_palette_rgba8(
	world: WorldState,
	fogged_ids: Dictionary = {},
	highlighted_ids: Dictionary = {},
	mode: String = MODE_POLITICAL,
	viewer_nation_id: String = ""
) -> PackedByteArray:
	var buffer: PackedByteArray = PackedByteArray()
	buffer.resize(PALETTE_WIDTH * PALETTE_HEIGHT * BYTES_PER_PIXEL)
	buffer.fill(0)

	# ID 0: Impassable deep border frame.
	_write_pixel(buffer, 0, 0, 20, 26, 33, TYPE_BORDER)
	_write_pixel(buffer, 0, 1, 20, 26, 33, 0)

	if world == null:
		return buffer

	var viewer: String = viewer_nation_id if viewer_nation_id != "" else world.player_nation_id

	for p_id: int in world.ordered_province_ids:
		if p_id <= 0 or p_id >= PALETTE_WIDTH:
			continue
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null:
			continue

		var flags: int = 0
		if fogged_ids.has(p_id):
			flags = flags | FLAG_FOGGED
		if highlighted_ids.has(p_id):
			flags = flags | FLAG_HIGHLIGHTED

		if prov.is_sea:
			var sea_color: Color = Color(0.11, 0.22, 0.32, 1.0)
			if prov.terrain == "strait":
				sea_color = Color(0.15, 0.29, 0.40, 1.0)
			if mode == MODE_SUPPLY and SupplyEngine.is_sea_zone_blockaded_for(world, p_id, viewer):
				sea_color = Color(0.42, 0.16, 0.18, 1.0)
			var sr: int = clampi(int(round(sea_color.r * 255.0)), 0, 255)
			var sg: int = clampi(int(round(sea_color.g * 255.0)), 0, 255)
			var sb: int = clampi(int(round(sea_color.b * 255.0)), 0, 255)
			_write_pixel(buffer, p_id, 0, sr, sg, sb, TYPE_SEA)
			_write_pixel(buffer, p_id, 1, sr, sg, sb, flags)
			continue

		var base_color: Color = Color(0.55, 0.52, 0.45, 1.0)
		var occ_color: Color = base_color

		match mode:
			MODE_TERRAIN:
				base_color = TERRAIN_COLORS.get(prov.terrain, Color(0.52, 0.56, 0.44)) as Color
				occ_color = base_color
			MODE_DIPLOMACY:
				base_color = _get_diplomacy_color(world, prov, viewer)
				occ_color = base_color
			MODE_SUPPLY:
				base_color = _get_supply_color(world, prov, viewer, fogged_ids.has(p_id))
				occ_color = base_color
			MODE_ECONOMY:
				var econ_val: float = float(prov.base_tax + prov.industry_lvl * 3)
				var t_ec: float = clampf((econ_val - 1.0) / 14.0, 0.0, 1.0)
				if t_ec < 0.5:
					base_color = Color(0.24, 0.28, 0.34).lerp(Color(0.76, 0.56, 0.24), t_ec * 2.0)
				else:
					base_color = Color(0.76, 0.56, 0.24).lerp(Color(0.98, 0.84, 0.38), (t_ec - 0.5) * 2.0)
				occ_color = base_color
			MODE_UNREST:
				var threatened: bool = _is_hostile_border(world, prov, viewer)
				if prov.unrest >= 0.65:
					base_color = Color(0.78, 0.18, 0.18)
				elif prov.unrest >= 0.30:
					base_color = Color(0.84, 0.55, 0.18)
				elif threatened:
					base_color = Color(0.72, 0.38, 0.22)
				else:
					base_color = Color(0.24, 0.32, 0.38)
				occ_color = base_color
			_:
				var owner_nation: NationData = world.get_nation(prov.owner_id)
				if owner_nation != null:
					base_color = owner_nation.get_color()
				occ_color = base_color
				if prov.is_occupied():
					var occupier_nation: NationData = world.get_nation(prov.occupier_id)
					if occupier_nation != null:
						occ_color = occupier_nation.get_color()
						flags = flags | FLAG_OCCUPIED

		_write_pixel(
			buffer,
			p_id,
			0,
			clampi(int(round(base_color.r * 255.0)), 0, 255),
			clampi(int(round(base_color.g * 255.0)), 0, 255),
			clampi(int(round(base_color.b * 255.0)), 0, 255),
			TYPE_LAND
		)
		_write_pixel(
			buffer,
			p_id,
			1,
			clampi(int(round(occ_color.r * 255.0)), 0, 255),
			clampi(int(round(occ_color.g * 255.0)), 0, 255),
			clampi(int(round(occ_color.b * 255.0)), 0, 255),
			flags
		)

	return buffer


static func _get_diplomacy_color(world: WorldState, prov: ProvinceData, viewer: String) -> Color:
	var owner_id: String = prov.controller_id if prov.controller_id != "" else prov.owner_id
	if owner_id == viewer:
		return Color(0.24, 0.68, 0.40) # Green = Player
	var rec: Dictionary = DiplomacyEngine.get_relation_record(world, viewer, owner_id)
	var st: String = String(rec.get("status", DiplomacyEngine.STATUS_NEUTRAL))
	var rel: int = int(rec.get("relations", 0))
	match st:
		DiplomacyEngine.STATUS_ALLIED, DiplomacyEngine.STATUS_VASSAL:
			return Color(0.22, 0.68, 0.80) # Cyan = Allies / Vassals
		DiplomacyEngine.STATUS_AT_WAR:
			return Color(0.80, 0.22, 0.22) # Crimson = At War
		DiplomacyEngine.STATUS_TRUCE, DiplomacyEngine.STATUS_NON_AGGRESSION, DiplomacyEngine.STATUS_MILITARY_ACCESS:
			return Color(0.82, 0.62, 0.22) # Amber = Truce / Pacts
		_:
			if rel <= -25:
				return Color(0.76, 0.44, 0.22) # Amber-Orange = Hostile relations
			return Color(0.32, 0.36, 0.43) # Slate = Neutral


static func _get_supply_color(world: WorldState, prov: ProvinceData, viewer: String, is_fogged: bool) -> Color:
	if prov.controller_id != viewer and is_fogged:
		return Color(0.24, 0.27, 0.32)
	if prov.controller_id != viewer:
		return Color(0.34, 0.38, 0.44)
	if not prov.in_supply:
		return Color(0.82, 0.20, 0.20) # Crimson = Out of supply / encircled
	var eff_limit: int = SupplyEngine.get_effective_supply_limit(world, prov)
	if eff_limit >= 18:
		return Color(0.20, 0.68, 0.42) # Emerald = High supply
	return Color(0.84, 0.60, 0.22) # Amber = Strained/low limit


static func _is_hostile_border(world: WorldState, prov: ProvinceData, viewer: String) -> bool:
	if prov.controller_id != viewer:
		return false
	for n_id: int in prov.neighbors:
		var nb: ProvinceData = world.get_province(n_id)
		if nb != null and (not nb.is_sea) and DiplomacyEngine.is_at_war(world, viewer, nb.controller_id):
			return true
	return false


static func get_mode_legend(mode: String) -> Array[Dictionary]:
	match mode:
		MODE_TERRAIN:
			return [
				{"label": "Plains", "color": Color(0.56, 0.64, 0.36)},
				{"label": "Forest", "color": Color(0.24, 0.44, 0.27)},
				{"label": "Hills / Mtn", "color": Color(0.52, 0.46, 0.38)},
				{"label": "Desert", "color": Color(0.76, 0.66, 0.42)},
				{"label": "Urban", "color": Color(0.66, 0.44, 0.36)},
			]
		MODE_DIPLOMACY:
			return [
				{"label": "You", "color": Color(0.24, 0.68, 0.40)},
				{"label": "Allied / Vassal", "color": Color(0.22, 0.68, 0.80)},
				{"label": "At War", "color": Color(0.80, 0.22, 0.22)},
				{"label": "Truce / Pact", "color": Color(0.82, 0.62, 0.22)},
				{"label": "Neutral", "color": Color(0.32, 0.36, 0.43)},
			]
		MODE_SUPPLY:
			return [
				{"label": "Good Supply", "color": Color(0.20, 0.68, 0.42)},
				{"label": "Low / Strained", "color": Color(0.84, 0.60, 0.22)},
				{"label": "Cut / Blockaded", "color": Color(0.82, 0.20, 0.20)},
				{"label": "Foreign", "color": Color(0.34, 0.38, 0.44)},
			]
		MODE_ECONOMY:
			return [
				{"label": "Low Tax", "color": Color(0.24, 0.28, 0.34)},
				{"label": "Moderate", "color": Color(0.76, 0.56, 0.24)},
				{"label": "Industrial Hub", "color": Color(0.98, 0.84, 0.38)},
			]
		MODE_UNREST:
			return [
				{"label": "Stable", "color": Color(0.24, 0.32, 0.38)},
				{"label": "Threat / Front", "color": Color(0.72, 0.38, 0.22)},
				{"label": "High Unrest", "color": Color(0.84, 0.55, 0.18)},
				{"label": "Partisan Risk", "color": Color(0.78, 0.18, 0.18)},
			]
		_:
			return [
				{"label": "Owner Color", "color": Color(0.70, 0.32, 0.28)},
				{"label": "Occupied Stripes", "color": Color(0.89, 0.77, 0.49)},
				{"label": "Fogged", "color": Color(0.28, 0.31, 0.36)},
			]


static func _write_pixel(
	buffer: PackedByteArray,
	x: int,
	y: int,
	r: int,
	g: int,
	b: int,
	a: int
) -> void:
	var offset: int = (y * PALETTE_WIDTH + x) * BYTES_PER_PIXEL
	buffer[offset] = r
	buffer[offset + 1] = g
	buffer[offset + 2] = b
	buffer[offset + 3] = a
