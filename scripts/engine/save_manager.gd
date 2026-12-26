class_name SaveManager
extends RefCounted
## Bulletproof atomic save/load manager (pure RefCounted, zero Node/UI/Scene imports).
## Supports 5 manual slots + 3 rolling autosave slots in user://saves/ with
## SHA-256 checksum verification, canonical hashing, and graceful corruption handling.

const SAVES_DIR: String = "user://saves"
const SCHEMA_VERSION: String = "1.0.0"
const MANUAL_SLOTS: PackedStringArray = ["slot_1", "slot_2", "slot_3", "slot_4", "slot_5"]
const AUTO_SLOTS: PackedStringArray = ["auto_1", "auto_2", "auto_3"]


static func get_all_slot_ids() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for s: String in MANUAL_SLOTS:
		out.append(s)
	for a: String in AUTO_SLOTS:
		out.append(a)
	return out


static func canonicalize_value(v: Variant) -> Variant:
	if v is float:
		var fv: float = v as float
		if is_nan(fv) or is_inf(fv):
			return 0
		if absf(fv) < 1e15 and is_equal_approx(fv, round(fv)):
			return int(round(fv))
		return snappedf(fv, 0.0001)
	elif v is Array:
		var arr_in: Array = v as Array
		var arr_out: Array = []
		arr_out.resize(arr_in.size())
		for i: int in range(arr_in.size()):
			arr_out[i] = canonicalize_value(arr_in[i])
		return arr_out
	elif v is Dictionary:
		var dict_in: Dictionary = v as Dictionary
		var str_keys: Array[String] = []
		for k: Variant in dict_in.keys():
			str_keys.append(str(k))
		str_keys.sort()
		var dict_out: Dictionary = {}
		for sk: String in str_keys:
			if dict_in.has(sk):
				dict_out[sk] = canonicalize_value(dict_in[sk])
			else:
				for orig_k: Variant in dict_in.keys():
					if str(orig_k) == sk:
						dict_out[sk] = canonicalize_value(dict_in[orig_k])
						break
		return dict_out
	return v


static func compute_dict_sha256(state_dict: Dictionary) -> String:
	var canon: Variant = canonicalize_value(state_dict)
	var text: String = JSON.stringify(canon, "", true)
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	var digest: PackedByteArray = ctx.finish()
	return digest.hex_encode()


static func compute_world_sha256(world: WorldState) -> String:
	if world == null:
		return ""
	return compute_dict_sha256(world.to_dict())


static func save_slot(
	world: WorldState,
	slot_id: String,
	saves_dir: String = SAVES_DIR,
	active_mods: PackedStringArray = PackedStringArray()
) -> Dictionary:
	if world == null or slot_id == "":
		return {"ok": false, "slot_id": slot_id, "sha256": "", "path": "", "error": "Invalid world or slot id."}

	var dir_err: Error = DirAccess.make_dir_recursive_absolute(saves_dir)
	if dir_err != OK and (not DirAccess.dir_exists_absolute(saves_dir)):
		return {"ok": false, "slot_id": slot_id, "sha256": "", "path": "", "error": "Cannot create saves directory."}

	var canon_state: Dictionary = canonicalize_value(world.to_dict()) as Dictionary
	var sha: String = compute_dict_sha256(canon_state)
	var player_nat: NationData = world.get_nation(world.player_nation_id)
	var nat_name: String = player_nat.name if player_nat != null else "Observer"
	var nat_color: String = player_nat.color_hex if player_nat != null else "#C5A059"
	var prov_cnt: int = world.get_controlled_provinces(world.player_nation_id).size() if player_nat != null else world.get_land_count()
	var mods_arr: Array[String] = []
	for m: String in active_mods:
		if m != "":
			mods_arr.append(m)

	var envelope: Dictionary = {
		"schema_version": SCHEMA_VERSION,
		"slot_id": slot_id,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"nation_id": world.player_nation_id,
		"nation_name": nat_name,
		"nation_color": nat_color,
		"turn_number": world.turn_number,
		"date_string": world.get_date_string(),
		"province_count": prov_cnt,
		"scenario_id": world.scenario_id,
		"scenario_name": world.scenario_name,
		"active_mods": mods_arr,
		"state_sha256": sha,
		"state": canon_state,
	}

	var payload: String = JSON.stringify(envelope, "", true)
	var tmp_path: String = "%s/%s.tmp" % [saves_dir, slot_id]
	var dst_path: String = "%s/%s.json" % [saves_dir, slot_id]
	var bak_path: String = "%s/%s.bak" % [saves_dir, slot_id]

	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "slot_id": slot_id, "sha256": "", "path": dst_path, "error": "Failed to open temporary save file."}
	f.store_string(payload)
	f.flush()
	f.close()

	# Re-open temporary file to verify valid JSON and matching SHA-256 before touching prior save.
	var verify_res: Dictionary = _read_and_verify_file(tmp_path)
	if not bool(verify_res.get("ok", false)):
		DirAccess.remove_absolute(tmp_path)
		return {"ok": false, "slot_id": slot_id, "sha256": "", "path": dst_path, "error": "Write verification failed: %s" % String(verify_res.get("error", ""))}

	var dir: DirAccess = DirAccess.open(saves_dir)
	var had_prev: bool = FileAccess.file_exists(dst_path)
	if had_prev:
		if FileAccess.file_exists(bak_path):
			DirAccess.remove_absolute(bak_path)
		var prev_bytes: PackedByteArray = FileAccess.get_file_as_bytes(dst_path)
		if not prev_bytes.is_empty():
			var bf: FileAccess = FileAccess.open(bak_path, FileAccess.WRITE)
			if bf != null:
				bf.store_buffer(prev_bytes)
				bf.flush()
				bf.close()

	var swapped: bool = false
	if dir != null:
		if FileAccess.file_exists(dst_path):
			dir.remove(slot_id + ".json")
		var r_err: Error = dir.rename(slot_id + ".tmp", slot_id + ".json")
		swapped = (r_err == OK)

	if not swapped:
		var df: FileAccess = FileAccess.open(dst_path, FileAccess.WRITE)
		if df == null:
			_restore_backup(bak_path, dst_path)
			DirAccess.remove_absolute(tmp_path)
			return {"ok": false, "slot_id": slot_id, "sha256": "", "path": dst_path, "error": "Failed to commit save file."}
		df.store_string(payload)
		df.flush()
		df.close()
		DirAccess.remove_absolute(tmp_path)

	var final_verify: Dictionary = _read_and_verify_file(dst_path)
	if not bool(final_verify.get("ok", false)):
		_restore_backup(bak_path, dst_path)
		return {"ok": false, "slot_id": slot_id, "sha256": "", "path": dst_path, "error": "Final save verification failed; prior backup restored."}

	if FileAccess.file_exists(bak_path):
		DirAccess.remove_absolute(bak_path)
	return {"ok": true, "slot_id": slot_id, "sha256": sha, "path": dst_path, "error": ""}


static func _restore_backup(bak_path: String, dst_path: String) -> void:
	if not FileAccess.file_exists(bak_path):
		return
	var bak_bytes: PackedByteArray = FileAccess.get_file_as_bytes(bak_path)
	if bak_bytes.is_empty():
		return
	var df: FileAccess = FileAccess.open(dst_path, FileAccess.WRITE)
	if df != null:
		df.store_buffer(bak_bytes)
		df.flush()
		df.close()


static func load_slot(slot_id: String, saves_dir: String = SAVES_DIR) -> Dictionary:
	var path: String = "%s/%s.json" % [saves_dir, slot_id]
	if not FileAccess.file_exists(path):
		return {"ok": false, "world": null, "meta": {}, "active_mods": PackedStringArray(), "error": "Save slot is empty."}

	var ver: Dictionary = _read_and_verify_file(path)
	if not bool(ver.get("ok", false)):
		return {"ok": false, "world": null, "meta": {}, "active_mods": PackedStringArray(), "error": String(ver.get("error", "Save corrupted."))}

	var parsed: Dictionary = ver["envelope"] as Dictionary
	var state_dict: Dictionary = parsed["state"] as Dictionary
	var world: WorldState = WorldState.from_dict(state_dict)
	var meta: Dictionary = _extract_meta(parsed, slot_id, true, "")
	var mods: PackedStringArray = meta.get("active_mods", PackedStringArray()) as PackedStringArray
	return {"ok": true, "world": world, "meta": meta, "active_mods": mods, "error": ""}


static func peek_slot_meta(slot_id: String, saves_dir: String = SAVES_DIR) -> Dictionary:
	var is_auto: bool = slot_id.begins_with("auto_")
	var path: String = "%s/%s.json" % [saves_dir, slot_id]
	if not FileAccess.file_exists(path):
		return {
			"slot_id": slot_id,
			"is_auto": is_auto,
			"exists": false,
			"valid": false,
			"corrupted": false,
			"error": "",
		}
	var ver: Dictionary = _read_and_verify_file(path)
	if not bool(ver.get("ok", false)):
		return {
			"slot_id": slot_id,
			"is_auto": is_auto,
			"exists": true,
			"valid": false,
			"corrupted": true,
			"error": String(ver.get("error", "Corrupted save.")),
		}
	var parsed: Dictionary = ver["envelope"] as Dictionary
	return _extract_meta(parsed, slot_id, true, "")


static func list_slots(saves_dir: String = SAVES_DIR) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for slot_id: String in get_all_slot_ids():
		result.append(peek_slot_meta(slot_id, saves_dir))
	return result


static func get_latest_valid_slot(saves_dir: String = SAVES_DIR) -> Dictionary:
	var best: Dictionary = {}
	var best_time: int = -1
	for info: Dictionary in list_slots(saves_dir):
		if not bool(info.get("valid", false)):
			continue
		var ts: int = int(info.get("saved_at_unix", 0))
		if ts >= best_time:
			best_time = ts
			best = info
	return best


static func autosave_rolling(
	world: WorldState,
	saves_dir: String = SAVES_DIR,
	active_mods: PackedStringArray = PackedStringArray()
) -> Dictionary:
	var chosen: String = AUTO_SLOTS[0]
	var oldest_ts: int = 9223372036854775807
	for slot_id: String in AUTO_SLOTS:
		var meta: Dictionary = peek_slot_meta(slot_id, saves_dir)
		if not bool(meta.get("valid", false)):
			chosen = slot_id
			break
		var ts: int = int(meta.get("saved_at_unix", 0))
		if ts < oldest_ts:
			oldest_ts = ts
			chosen = slot_id
	return save_slot(world, chosen, saves_dir, active_mods)


static func delete_slot(slot_id: String, saves_dir: String = SAVES_DIR) -> bool:
	var path: String = "%s/%s.json" % [saves_dir, slot_id]
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	return false


static func _read_and_verify_file(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "Unable to open save file."}
	var text: String = f.get_as_text()
	f.close()
	if text.is_empty():
		return {"ok": false, "error": "Save file is empty."}

	var json: JSON = JSON.new()
	var err: Error = json.parse(text)
	if err != OK:
		return {"ok": false, "error": "Malformed JSON at line %d." % json.get_error_line()}
	if not (json.data is Dictionary):
		return {"ok": false, "error": "Invalid save root structure."}

	var parsed: Dictionary = json.data as Dictionary
	if (not parsed.has("state")) or (not (parsed["state"] is Dictionary)):
		return {"ok": false, "error": "Missing simulation state."}
	if (not parsed.has("state_sha256")) or (not (parsed["state_sha256"] is String)):
		return {"ok": false, "error": "Missing SHA-256 checksum."}

	var expected_sha: String = String(parsed["state_sha256"])
	var actual_sha: String = compute_dict_sha256(parsed["state"] as Dictionary)
	if actual_sha != expected_sha:
		return {"ok": false, "error": "Save corrupted: SHA-256 checksum mismatch."}

	return {"ok": true, "envelope": parsed, "error": ""}


static func _extract_meta(parsed: Dictionary, slot_id: String, valid: bool, err_msg: String) -> Dictionary:
	var mods_out: PackedStringArray = PackedStringArray()
	var raw_mods: Variant = parsed.get("active_mods", [])
	if raw_mods is Array:
		for m: Variant in (raw_mods as Array):
			var ms: String = String(m)
			if ms != "":
				mods_out.append(ms)
	return {
		"slot_id": slot_id,
		"is_auto": slot_id.begins_with("auto_"),
		"exists": true,
		"valid": valid,
		"corrupted": not valid,
		"error": err_msg,
		"schema_version": String(parsed.get("schema_version", SCHEMA_VERSION)),
		"saved_at_unix": int(parsed.get("saved_at_unix", 0)),
		"nation_id": String(parsed.get("nation_id", "")),
		"nation_name": String(parsed.get("nation_name", "Unknown")),
		"nation_color": String(parsed.get("nation_color", "#C5A059")),
		"turn_number": int(parsed.get("turn_number", 1)),
		"date_string": String(parsed.get("date_string", "JAN 1936")),
		"province_count": int(parsed.get("province_count", 0)),
		"scenario_id": String(parsed.get("scenario_id", "default")),
		"scenario_name": String(parsed.get("scenario_name", "")),
		"active_mods": mods_out,
		"state_sha256": String(parsed.get("state_sha256", "")),
	}
