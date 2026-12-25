class_name FogEngine
extends RefCounted
## Pure headless Fog of War & Recon Intel visibility engine.
## Always visible: own/allied/vassal provinces + direct neighbors, sea zones with
## friendly fleets (+ adjacent seas/coasts), and airbase recon radius (2 hops, +1 with recon_planes).

const BASE_AIRBASE_RECON_HOPS: int = 2


static func compute_visibility(world: WorldState, viewer_id: String = "") -> Dictionary:
	var vis: Dictionary = {}
	if world == null:
		return vis
	var v_id: String = viewer_id if viewer_id != "" else world.player_nation_id

	if not world.fog_of_war_enabled or v_id == "":
		for p_id: int in world.ordered_province_ids:
			vis[p_id] = true
		world.visible_provinces = vis
		return vis

	var viewer_nat: NationData = world.get_nation(v_id)
	var air_bonus: int = 0
	if viewer_nat != null:
		var t_mods: Dictionary = TechEngine.get_nation_modifiers(world, viewer_nat)
		air_bonus = int(round(float(t_mods.get("air_range_bonus", 0.0))))
	var recon_hops: int = BASE_AIRBASE_RECON_HOPS + air_bonus

	# Gather friendly/allied/vassal nations sharing vision.
	var vision_nations: Dictionary = {v_id: true}
	for other_id: String in world.ordered_nation_ids:
		if other_id == v_id:
			continue
		var st: String = DiplomacyEngine.get_status(world, v_id, other_id)
		if st == DiplomacyEngine.STATUS_ALLIED or st == DiplomacyEngine.STATUS_VASSAL:
			vision_nations[other_id] = true

	# 1 & 2. Own/allied/vassal provinces + direct neighbors + airbase recon radius.
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null or prov.is_sea:
			continue
		var has_vision: bool = vision_nations.has(prov.controller_id) or vision_nations.has(prov.owner_id)
		if not has_vision:
			continue
		vis[p_id] = true
		for n_id: int in prov.neighbors:
			vis[n_id] = true
		if prov.airbase_lvl >= 1 and vision_nations.has(prov.controller_id):
			for r_id: int in world.get_provinces_within_hops(prov.id, recon_hops, false):
				vis[r_id] = true

	# 3. Friendly fleet sea zones + adjacent sea zones & adjacent coasts.
	for key: Variant in world.fleets.keys():
		var fleet: FleetData = world.fleets[key] as FleetData
		if fleet == null or fleet.ships <= 0:
			continue
		if not vision_nations.has(fleet.nation_id):
			continue
		vis[fleet.sea_zone_id] = true
		var sea: ProvinceData = world.get_province(fleet.sea_zone_id)
		if sea != null:
			for n_id: int in sea.neighbors:
				vis[n_id] = true

	world.visible_provinces = vis
	return vis


static func is_province_visible(world: WorldState, province_id: int) -> bool:
	if world == null or (not world.fog_of_war_enabled):
		return true
	if world.visible_provinces.is_empty():
		compute_visibility(world, world.player_nation_id)
	return world.visible_provinces.has(province_id)


static func is_province_near_visible(world: WorldState, province_id: int) -> bool:
	if world == null:
		return false
	if is_province_visible(world, province_id):
		return true
	var prov: ProvinceData = world.get_province(province_id)
	if prov == null:
		return false
	for n_id: int in prov.neighbors:
		if world.visible_provinces.has(n_id):
			return true
	return false


static func get_fogged_ids(world: WorldState) -> Dictionary:
	var fogged: Dictionary = {}
	if world == null or (not world.fog_of_war_enabled):
		return fogged
	if world.visible_provinces.is_empty():
		compute_visibility(world, world.player_nation_id)
	for p_id: int in world.ordered_province_ids:
		if not world.visible_provinces.has(p_id):
			fogged[p_id] = true
	return fogged
