class_name JetpacAudioManager
extends Node
## Signal-driven audio manager for 4-stem adaptive synthwave, ambience, and spatial SFX.

var jetpack_hum_enabled: bool = false
var muted: bool = false
var music_volume_db: float = -3.0
var sfx_volume_db: float = -2.0

var _sfx_streams: Dictionary = {}
var _stem_players: Array[AudioStreamPlayer] = []
var _stem_targets_db: Array[float] = [-3.0, -80.0, -80.0, -80.0]
var _ambience_player: AudioStreamPlayer
var _thruster_player: AudioStreamPlayer
var _hum_player: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _spatial_pool: Array[AudioStreamPlayer2D] = []
var _music_started: bool = false


func _ready() -> void:
	_load_streams()
	_setup_players()


func _make_looping_stream(base_name: String) -> AudioStream:
	var ogg_path := "res://assets/audio/%s.ogg" % base_name
	if ResourceLoader.exists(ogg_path):
		var o := load(ogg_path) as AudioStreamOggVorbis
		if o != null:
			o.loop = true
			return o
	var w := load("res://assets/audio/%s.wav" % base_name) as AudioStreamWAV
	if w != null:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		if w.data.size() > 0:
			w.loop_end = int(w.data.size() / 2)
	return w


func _load_streams() -> void:
	var sfx_names := [
		"sfx_start", "sfx_laser", "sfx_pickup_item", "sfx_pickup_fuel",
		"sfx_explode_enemy", "sfx_explode_player", "sfx_thruster",
		"sfx_jetpack_hum", "sfx_emp", "stinger_launch", "stinger_land",
	]
	for n in sfx_names:
		var stream := load("res://assets/audio/%s.wav" % n) as AudioStream
		if stream != null:
			_sfx_streams[n] = stream

	for loop_key in ["sfx_thruster", "sfx_jetpack_hum"]:
		var s := _sfx_streams.get(loop_key) as AudioStreamWAV
		if s != null:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			if s.data.size() > 0:
				s.loop_end = int(s.data.size() / 2)


func _setup_players() -> void:
	var stem_names := ["stem_1_bass", "stem_2_arp", "stem_3_drums", "stem_4_lead"]
	for i in range(4):
		var sp_music := AudioStreamPlayer.new()
		sp_music.stream = _make_looping_stream(stem_names[i])
		sp_music.volume_db = _stem_targets_db[i]
		sp_music.finished.connect(func() -> void:
			if _music_started and sp_music.stream != null:
				sp_music.play()
		)
		add_child(sp_music)
		_stem_players.append(sp_music)

	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.stream = _make_looping_stream("ambience_space")
	_ambience_player.volume_db = -14.0
	_ambience_player.finished.connect(func() -> void:
		if _music_started and _ambience_player.stream != null:
			_ambience_player.play()
	)
	add_child(_ambience_player)

	_thruster_player = AudioStreamPlayer.new()
	_thruster_player.stream = _sfx_streams.get("sfx_thruster")
	_thruster_player.volume_db = sfx_volume_db
	add_child(_thruster_player)

	_hum_player = AudioStreamPlayer.new()
	_hum_player.stream = _sfx_streams.get("sfx_jetpack_hum")
	_hum_player.volume_db = -12.0
	add_child(_hum_player)

	for _i in range(8):
		var p := AudioStreamPlayer.new()
		p.volume_db = sfx_volume_db
		add_child(p)
		_sfx_pool.append(p)

		var sp := AudioStreamPlayer2D.new()
		sp.volume_db = sfx_volume_db
		sp.max_distance = 1600.0
		add_child(sp)
		_spatial_pool.append(sp)


func _process(delta: float) -> void:
	var step := minf(1.0, delta * 3.0)
	for i in range(_stem_players.size()):
		var p := _stem_players[i]
		var target := _stem_targets_db[i]
		if absf(p.volume_db - target) > 0.05:
			p.volume_db = lerpf(p.volume_db, target, step)
		elif p.volume_db != target:
			p.volume_db = target


func bind_session(session: GameSession) -> void:
	session.laser_fired.connect(func(_b: int, _c: int) -> void: play_sfx_at("sfx_laser", session.jetman.x))
	session.item_picked_up.connect(func() -> void: play_sfx("sfx_pickup_fuel"))
	session.module_attached.connect(func(mods: int) -> void:
		play_sfx("sfx_pickup_item")
		update_stem_layers(mods >= 3, session.rocket.fuel_pods)
	)
	session.fuel_attached.connect(func(fuel: int) -> void:
		play_sfx("sfx_pickup_fuel")
		update_stem_layers(true, fuel)
	)
	session.treasure_collected.connect(func(_k: int, _p: int) -> void: play_sfx("sfx_pickup_item"))
	session.alien_exploded.connect(func() -> void: play_sfx("sfx_explode_enemy"))
	session.jetfighter_exploded.connect(func() -> void: play_sfx("sfx_thruster"))
	session.jetman_died.connect(func(_p: int, _l: int) -> void: play_sfx("sfx_explode_player"))
	session.emp_triggered.connect(func() -> void: play_sfx("sfx_emp"))
	session.bonus_life_awarded.connect(func(_p: int) -> void: play_sfx("sfx_start"))
	session.rocket_launched.connect(func(new_lvl: int) -> void:
		play_sfx("stinger_launch")
		set_tier((new_lvl >> 2) & 0x03)
		update_stem_layers(false, 0)
	)
	session.rocket_crashed.connect(func(_lvl: int) -> void: play_sfx("sfx_explode_enemy"))
	session.rocket_landed.connect(func(_lvl: int) -> void:
		play_sfx("stinger_land")
		update_stem_layers(session.rocket.modules_attached >= 3, session.rocket.fuel_pods)
	)


func start_music(tier: int = 0) -> void:
	_music_started = true
	if _ambience_player.stream != null and not _ambience_player.playing:
		_ambience_player.play()
	for p in _stem_players:
		if p.stream != null and not p.playing:
			p.play()
	set_tier(tier)


func set_tier(tier: int) -> void:
	# Shift musical key & tempo cleanly across the 4 rocket tiers (U1..U4)
	var tier_pitches := [1.0, 1.05946, 0.94387, 1.12246]
	var pitch: float = tier_pitches[tier % 4]
	for p in _stem_players:
		p.pitch_scale = pitch


func update_stem_layers(assembled: bool, fuel_pods: int) -> void:
	_stem_targets_db[0] = music_volume_db
	_stem_targets_db[1] = (music_volume_db - 1.0) if assembled else -80.0
	_stem_targets_db[2] = (music_volume_db) if (assembled and fuel_pods >= 3) else -80.0
	_stem_targets_db[3] = (music_volume_db - 1.0) if (assembled and fuel_pods >= 5) else -80.0


func update_thrusters(rocket_thrusting: bool, jetman_thrusting: bool) -> void:
	if muted:
		_thruster_player.stop()
		_hum_player.stop()
		return
	if rocket_thrusting:
		if not _thruster_player.playing:
			_thruster_player.play()
	else:
		_thruster_player.stop()

	if jetpack_hum_enabled and jetman_thrusting:
		if not _hum_player.playing:
			_hum_player.play()
	else:
		_hum_player.stop()


func play_sfx_at(cue_name: String, logical_x: int) -> void:
	if muted or not _sfx_streams.has(cue_name):
		return
	for sp in _spatial_pool:
		if not sp.playing:
			sp.stream = _sfx_streams[cue_name]
			sp.volume_db = sfx_volume_db
			sp.position = Vector2(208.0 + float(logical_x) * 3.375, 360.0)
			sp.play()
			return


func play_sfx(cue_name: String) -> void:
	if muted or not _sfx_streams.has(cue_name):
		return
	for p in _sfx_pool:
		if not p.playing:
			p.stream = _sfx_streams[cue_name]
			p.volume_db = sfx_volume_db
			p.play()
			return


func toggle_mute() -> bool:
	muted = not muted
	AudioServer.set_bus_mute(0, muted)
	return muted
