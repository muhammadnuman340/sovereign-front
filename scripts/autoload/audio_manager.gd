extends Node
## Web-safe & Android-safe layered AudioManager.
## Synthesizes zero-dependency 16-bit PCM AudioStreamWAV clips once on startup
## (no AudioStreamGenerator worker threads) for single-threaded HTML5 Web compatibility.

const MIX_RATE: int = 22050
const SFX_POOL_SIZE: int = 6
const BUS_MASTER: String = "Master"
const BUS_MUSIC: String = "Music"
const BUS_SFX: String = "SFX"

var _clips: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _music_player: AudioStreamPlayer = null
var _is_headless: bool = false
var _is_web: bool = false
var _audio_unlocked: bool = false
var _desired_music_vol: float = 0.35


func _ready() -> void:
	_is_headless = (DisplayServer.get_name() == "headless")
	_is_web = OS.has_feature("web")
	_audio_unlocked = (not _is_web)
	_ensure_buses()
	_synthesize_all_clips()
	_setup_players()
	_connect_event_bus()

	var session: Node = get_node_or_null("/root/GameSession")
	if session != null:
		apply_volumes(
			float(session.get("master_volume")),
			float(session.get("music_volume")),
			float(session.get("sfx_volume"))
		)
	else:
		apply_volumes(0.85, 0.35, 0.85)


func _input(event: InputEvent) -> void:
	if _audio_unlocked or _is_headless:
		return
	var is_gesture: bool = false
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		is_gesture = true
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		is_gesture = true
	elif event is InputEventKey and (event as InputEventKey).pressed:
		is_gesture = true
	if is_gesture:
		_audio_unlocked = true
		if _desired_music_vol > 0.005 and _music_player != null and _music_player.stream != null and (not _music_player.playing):
			_music_player.play()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_release_audio_resources()


func _exit_tree() -> void:
	_release_audio_resources()


## Stops all playback, lets AudioServer drain queued playback deletions over a
## few frames, then quits. Prevents AudioStreamPlaybackWAV leaks on fast exits.
func request_quit(exit_code: int = 0) -> void:
	_release_audio_resources()
	for p: AudioStreamPlayer in _sfx_players:
		if p != null and is_instance_valid(p):
			p.queue_free()
	_sfx_players.clear()
	if _music_player != null and is_instance_valid(_music_player):
		_music_player.queue_free()
	_music_player = null
	for _i: int in range(4):
		await get_tree().process_frame
	await get_tree().create_timer(0.1).timeout
	get_tree().quit(exit_code)


func _release_audio_resources() -> void:
	if _music_player != null and is_instance_valid(_music_player):
		_music_player.stop()
		_music_player.stream = null
	for p: AudioStreamPlayer in _sfx_players:
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null
	_clips.clear()


func _ensure_buses() -> void:
	if AudioServer.get_bus_index(BUS_MUSIC) == -1:
		var idx_m: int = AudioServer.bus_count
		AudioServer.add_bus(idx_m)
		AudioServer.set_bus_name(idx_m, BUS_MUSIC)
		AudioServer.set_bus_send(idx_m, BUS_MASTER)
	if AudioServer.get_bus_index(BUS_SFX) == -1:
		var idx_s: int = AudioServer.bus_count
		AudioServer.add_bus(idx_s)
		AudioServer.set_bus_name(idx_s, BUS_SFX)
		AudioServer.set_bus_send(idx_s, BUS_MASTER)


func _setup_players() -> void:
	for i: int in range(SFX_POOL_SIZE):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.bus = BUS_SFX
		p.name = "SFX_%d" % i
		add_child(p)
		_sfx_players.append(p)

	_music_player = AudioStreamPlayer.new()
	_music_player.bus = BUS_MUSIC
	_music_player.name = "MusicDrone"
	_music_player.stream = _clips.get("war_room_drone", null) as AudioStreamWAV
	add_child(_music_player)

	if (not _is_headless) and _audio_unlocked and _music_player.stream != null:
		_music_player.play()


func _connect_event_bus() -> void:
	EventBus.province_selected.connect(_on_province_selected)
	EventBus.orders_changed.connect(_on_orders_changed)
	EventBus.turn_resolved.connect(_on_turn_resolved)
	EventBus.diplomacy_action_requested.connect(_on_diplomacy_action)
	EventBus.peace_treaty_signed.connect(_on_peace_signed)
	EventBus.ui_click_sfx.connect(_on_ui_click_sfx)
	EventBus.war_declared_sfx.connect(_on_war_declared_sfx)
	EventBus.victory_chime_sfx.connect(_on_victory_chime_sfx)


func _on_province_selected(pid: int) -> void:
	if pid > 0:
		play_sfx("province_select")


func _on_orders_changed() -> void:
	play_sfx("order_queued")


func _on_turn_resolved(_turn_num: int, battle_reports: Array) -> void:
	if battle_reports.is_empty():
		play_sfx("turn_advance")
	else:
		play_sfx("battle_clash")


func _on_diplomacy_action(_target_id: String, action: String) -> void:
	if action == "war":
		play_sfx("war_declared")
	else:
		play_sfx("ui_click")


func _on_peace_signed(_l: String, _p: PackedInt32Array, _r: bool, _v: bool) -> void:
	play_sfx("victory_chime")


func _on_ui_click_sfx() -> void:
	play_sfx("ui_click")


func _on_war_declared_sfx() -> void:
	play_sfx("war_declared")


func _on_victory_chime_sfx() -> void:
	play_sfx("victory_chime")


func apply_volumes(master_lin: float, music_lin: float, sfx_lin: float) -> void:
	_desired_music_vol = clampf(music_lin, 0.0, 1.0)
	_set_bus_linear(BUS_MASTER, master_lin)
	_set_bus_linear(BUS_MUSIC, _desired_music_vol)
	_set_bus_linear(BUS_SFX, sfx_lin)
	if _music_player != null and (not _is_headless):
		if _desired_music_vol <= 0.005:
			if _music_player.playing:
				_music_player.stop()
		elif _audio_unlocked and (not _music_player.playing) and _music_player.stream != null:
			_music_player.play()


func _set_bus_linear(bus_name: String, lin: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	var clamped: float = clampf(lin, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, clamped <= 0.005)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(clamped, 0.0001)))


func play_sfx(clip_name: String) -> void:
	if _is_headless or _sfx_players.is_empty():
		return
	if not _clips.has(clip_name):
		return
	var p: AudioStreamPlayer = _sfx_players[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	p.stream = _clips[clip_name] as AudioStreamWAV
	p.play()


func get_clip(clip_name: String) -> AudioStreamWAV:
	if _clips.has(clip_name):
		return _clips[clip_name] as AudioStreamWAV
	return null


func get_clip_names() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for k: Variant in _clips.keys():
		out.append(String(k))
	out.sort()
	return out


func _synthesize_all_clips() -> void:
	_clips["ui_click"] = _make_ui_click()
	_clips["province_select"] = _make_province_select()
	_clips["order_queued"] = _make_order_queued()
	_clips["turn_advance"] = _make_turn_advance()
	_clips["battle_clash"] = _make_battle_clash()
	_clips["war_declared"] = _make_war_declared()
	_clips["victory_chime"] = _make_victory_chime()
	_clips["war_room_drone"] = _make_war_room_drone()


func _pack_wav(samples: PackedFloat32Array, loop_seamless: bool = false) -> AudioStreamWAV:
	var count: int = samples.size()
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	for i: int in range(count):
		var s: int = clampi(int(round(samples[i] * 32767.0)), -32768, 32767)
		if s < 0:
			s += 65536
		data[i * 2] = s & 0xFF
		data[i * 2 + 1] = (s >> 8) & 0xFF
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	if loop_seamless:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = count
	return wav


func _make_ui_click() -> AudioStreamWAV:
	var n: int = int(MIX_RATE * 0.04)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(MIX_RATE)
		var env: float = exp(-t * 110.0)
		buf[i] = sin(TAU * 680.0 * t) * env * 0.42 + sin(TAU * 1360.0 * t) * exp(-t * 180.0) * 0.16
	return _pack_wav(buf)


func _make_province_select() -> AudioStreamWAV:
	var n: int = int(MIX_RATE * 0.06)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(MIX_RATE)
		var env: float = exp(-t * 62.0) * clampf(t * 450.0, 0.0, 1.0)
		buf[i] = (sin(TAU * 360.0 * t) * 0.35 + sin(TAU * 540.0 * t) * 0.14) * env
	return _pack_wav(buf)


func _make_order_queued() -> AudioStreamWAV:
	var n: int = int(MIX_RATE * 0.12)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(MIX_RATE)
		var env1: float = exp(-t * 36.0) * clampf(t * 500.0, 0.0, 1.0)
		var env2: float = exp(-maxf(0.0, t - 0.03) * 28.0) * (1.0 if t >= 0.03 else 0.0)
		buf[i] = sin(TAU * 520.0 * t) * env1 * 0.32 + sin(TAU * 780.0 * t) * env2 * 0.25
	return _pack_wav(buf)


func _make_turn_advance() -> AudioStreamWAV:
	var n: int = int(MIX_RATE * 0.28)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var phase: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(MIX_RATE)
		var freq: float = 112.0 * exp(-t * 4.2) + 52.0
		phase += TAU * freq / float(MIX_RATE)
		var env: float = exp(-t * 10.5) * clampf(t * 320.0, 0.0, 1.0)
		buf[i] = (sin(phase) * 0.58 + sin(phase * 2.0) * 0.18) * env
	return _pack_wav(buf)


func _make_battle_clash() -> AudioStreamWAV:
	var n: int = int(MIX_RATE * 0.25)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var rng_state: int = 133791
	for i: int in range(n):
		var t: float = float(i) / float(MIX_RATE)
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var noise: float = (float(rng_state % 2000) / 1000.0) - 1.0
		var boom: float = sin(TAU * (85.0 - t * 90.0) * t) * exp(-t * 11.0) * 0.45
		var burst: float = noise * exp(-t * 24.0) * 0.38
		var clang: float = sin(TAU * 980.0 * t) * exp(-t * 34.0) * 0.14
		buf[i] = clampf(boom + burst + clang, -0.95, 0.95)
	return _pack_wav(buf)


func _make_war_declared() -> AudioStreamWAV:
	var n: int = int(MIX_RATE * 0.52)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(MIX_RATE)
		var atk: float = clampf(t * 16.0, 0.0, 1.0)
		var rel: float = clampf((0.52 - t) * 6.0, 0.0, 1.0)
		var env: float = atk * rel * 0.44
		var s: float = sin(TAU * 130.81 * t) * 0.55 + sin(TAU * 196.0 * t) * 0.40 + sin(TAU * 261.63 * t) * 0.25
		buf[i] = clampf(s * env, -0.95, 0.95)
	return _pack_wav(buf)


func _make_victory_chime() -> AudioStreamWAV:
	var n: int = int(MIX_RATE * 0.48)
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	var notes: Array[float] = [392.0, 493.88, 587.33]
	for i: int in range(n):
		var t: float = float(i) / float(MIX_RATE)
		var val: float = 0.0
		for ni: int in range(notes.size()):
			var start_t: float = float(ni) * 0.075
			if t >= start_t:
				var dt: float = t - start_t
				var env: float = exp(-dt * 5.8) * clampf(dt * 120.0, 0.0, 1.0)
				val += sin(TAU * notes[ni] * dt) * env * 0.28
		buf[i] = clampf(val, -0.95, 0.95)
	return _pack_wav(buf)


func _make_war_room_drone() -> AudioStreamWAV:
	var n: int = MIX_RATE * 2
	var buf: PackedFloat32Array = PackedFloat32Array()
	buf.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(MIX_RATE)
		# Integer cycle counts over 2.0s ensure click-free seamless looping.
		var mod: float = 0.85 + 0.15 * sin(TAU * 0.5 * t)
		var val: float = (sin(TAU * 55.0 * t) * 0.50 + sin(TAU * 82.5 * t) * 0.25 + sin(TAU * 110.0 * t) * 0.12) * mod * 0.16
		buf[i] = val
	return _pack_wav(buf, true)
