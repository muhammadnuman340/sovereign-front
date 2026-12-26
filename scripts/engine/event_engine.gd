class_name EventEngine
extends RefCounted
## Data-driven branching event & dilemma trigger evaluator and effect applier.


static func evaluate_triggers_for_nation(world: WorldState, nation_id: String, force_roll: float = -1.0) -> Array[Dictionary]:
	var triggered: Array[Dictionary] = []
	if world == null:
		return triggered
	var nat: NationData = world.get_nation(nation_id)
	if nat == null:
		return triggered

	var at_war: bool = DiplomacyEngine.is_nation_at_war(world, nation_id)
	var prov_count: int = world.get_controlled_provinces(nation_id).size()
	var norm_ideo: String = PolicyEngine.normalize_ideology(nat.ideology)

	for ev: Dictionary in world.event_defs:
		var ev_id: String = String(ev.get("id", ""))
		if ev_id == "":
			continue
		var trig: Dictionary = ev.get("triggers", {}) as Dictionary
		if bool(trig.get("once_per_campaign", true)) and world.triggered_events.has(ev_id):
			continue
		if world.turn_number < int(trig.get("min_turn", 1)):
			continue
		if trig.has("max_turn") and world.turn_number > int(trig["max_turn"]):
			continue
		if trig.has("at_war") and bool(trig["at_war"]) != at_war:
			continue
		if prov_count < int(trig.get("min_provinces", 0)):
			continue
		if trig.has("ideology") and String(trig["ideology"]).to_lower() != norm_ideo:
			continue
		if nat.war_exhaustion < float(trig.get("min_war_exhaustion", 0.0)):
			continue

		var chance: float = float(trig.get("random_chance", 1.0))
		var roll: float = force_roll if force_roll >= 0.0 else _deterministic_roll(world.turn_number, nation_id, ev_id)
		if roll <= chance:
			world.triggered_events.append(ev_id)
			var copy_ev: Dictionary = ev.duplicate(true)
			world.pending_events.append(copy_ev)
			triggered.append(copy_ev)
			# Cap at 1 new dilemma popup per turn so the player isn't overwhelmed.
			break

	return triggered


static func apply_choice(world: WorldState, nation_id: String, event_id: String, choice_index: int) -> Dictionary:
	var nat: NationData = world.get_nation(nation_id)
	if nat == null:
		return {"ok": false, "reason": "Invalid nation."}

	var found_idx: int = -1
	var ev_doc: Dictionary = {}
	for i: int in range(world.pending_events.size()):
		if String(world.pending_events[i].get("id", "")) == event_id:
			found_idx = i
			ev_doc = world.pending_events[i]
			break

	if found_idx == -1:
		# Fallback to event_defs for direct unit tests.
		for item: Dictionary in world.event_defs:
			if String(item.get("id", "")) == event_id:
				ev_doc = item
				break
	if ev_doc.is_empty():
		return {"ok": false, "reason": "Event not found."}

	var raw_choices: Variant = ev_doc.get("choices", [])
	if not (raw_choices is Array):
		return {"ok": false, "reason": "Invalid event choices."}
	var choices: Array = raw_choices as Array
	if choice_index < 0 or choice_index >= choices.size():
		return {"ok": false, "reason": "Invalid choice index."}

	var choice: Dictionary = choices[choice_index] as Dictionary
	var effects: Dictionary = choice.get("effects", {}) as Dictionary

	if effects.has("treasury"):
		nat.treasury += int(effects["treasury"])
	if effects.has("manpower"):
		nat.manpower = maxi(0, nat.manpower + int(effects["manpower"]))
	if effects.has("stability"):
		nat.stability = clampf(nat.stability + float(effects["stability"]), 0.0, 1.0)
	if effects.has("war_exhaustion"):
		nat.war_exhaustion = clampf(nat.war_exhaustion + float(effects["war_exhaustion"]), 0.0, 1.0)
	if effects.has("research_progress"):
		nat.tech_progress += float(effects["research_progress"])
	if effects.has("relations_delta"):
		var rd: int = int(effects["relations_delta"])
		for other_id: String in world.ordered_nation_ids:
			if other_id != nation_id:
				DiplomacyEngine.adjust_relations(world, nation_id, other_id, rd)
	if effects.has("spawn_regiment"):
		var u_type: String = String(effects["spawn_regiment"])
		if nat.capital_id > 0:
			var army: ArmyData = world.get_nation_army_in_province(nation_id, nat.capital_id)
			if army == null:
				army = ArmyData.new()
				army.id = world.allocate_uid("arm")
				army.nation_id = nation_id
				army.province_id = nat.capital_id
				world.armies[army.id] = army
			var spu: int = 1500
			if world.unit_defs.has(u_type):
				spu = int((world.unit_defs[u_type] as Dictionary).get("strength_per_unit", 1500))
			army.add_regiment(u_type, spu)

	if found_idx >= 0:
		world.pending_events.remove_at(found_idx)

	TurnEngine.compute_economy_preview(world)
	return {"ok": true, "choice_label": String(choice.get("label", "")), "effects": effects}


static func format_effect_pills(effects: Dictionary, unit_defs: Dictionary = {}) -> Array[Dictionary]:
	var pills: Array[Dictionary] = []
	if effects.has("treasury"):
		var v: int = int(effects["treasury"])
		pills.append({"text": "%s$%d Treasury" % ["+" if v >= 0 else "-", absi(v)], "positive": v >= 0})
	if effects.has("manpower"):
		var m: int = int(effects["manpower"])
		pills.append({"text": "%s%d MP" % ["+" if m >= 0 else "", m], "positive": m >= 0})
	if effects.has("stability"):
		var s: int = int(round(float(effects["stability"]) * 100.0))
		pills.append({"text": "%s%d%% Stability" % ["+" if s >= 0 else "", s], "positive": s >= 0})
	if effects.has("war_exhaustion"):
		var e: int = int(round(float(effects["war_exhaustion"]) * 100.0))
		pills.append({"text": "%s%d%% War Exh." % ["+" if e >= 0 else "", e], "positive": e <= 0})
	if effects.has("research_progress"):
		var r: int = int(round(float(effects["research_progress"])))
		pills.append({"text": "+%d RP" % r, "positive": true})
	if effects.has("relations_delta"):
		var d: int = int(effects["relations_delta"])
		pills.append({"text": "%s%d Relations" % ["+" if d >= 0 else "", d], "positive": d >= 0})
	if effects.has("spawn_regiment"):
		var raw_ut: String = String(effects["spawn_regiment"])
		var ut: String = raw_ut.replace("_", " ").capitalize()
		if unit_defs.has(raw_ut) and (unit_defs[raw_ut] is Dictionary):
			var ud: Dictionary = unit_defs[raw_ut] as Dictionary
			var disp: String = String(ud.get("display_name", "")).strip_edges()
			if disp != "":
				ut = disp
			else:
				var nm: String = String(ud.get("name", "")).strip_edges()
				if nm != "":
					ut = nm
		pills.append({"text": "+1 %s @ Capital" % ut, "positive": true})
	return pills


static func _deterministic_roll(turn_num: int, nation_id: String, ev_id: String) -> float:
	var h: int = (turn_num * 2654435761 + nation_id.hash() + ev_id.hash()) & 0x7FFFFFFF
	return float(h % 1000) / 1000.0
