class_name PlayfieldView
extends Node2D
## Signal-driven HD 2D renderer for the 256x192 logical Jetpac playfield.

const LOGICAL_SCALE: float = 3.375 # 256 * 3.375 = 864, 192 * 3.375 = 648
const PLAYFIELD_OFFSET := Vector2(208.0, 60.0)
const SPRITE_SCALE: float = LOGICAL_SCALE / 12.0 # Sprites are 12x logical pixels

var _session: GameSession
var _textures: Dictionary = {}
var _jetman_tex: Array[Texture2D] = [] # [walk1, walk2, fly1, fly2]
var _rocket_tex: Array = []            # [4][3] Texture2D
var _alien_tex: Array[Texture2D] = []  # [8] Texture2D
var _treasure_tex: Array[Texture2D] = [] # [5] Texture2D
var _fuel_tex: Texture2D
var _powerup_tex: Array[Texture2D] = [] # [overcharge, emp]
var _last_nebula_tier: int = -1
var _laser_last_col: Array[int] = [-1, -1, -1, -1, -1, -1, -1, -1]

var _backdrop: ColorRect
var _playfield_root: Node2D
var _jetman_sprite: Sprite2D
var _jetman_thruster: GPUParticles2D
var _jetman_p2_sprite: Sprite2D
var _jetman_p2_thruster: GPUParticles2D
var _rocket_parts: Array[Sprite2D] = []
var _rocket_thruster: GPUParticles2D
var _rocket_core_plume: GPUParticles2D
var _item_sprite: Sprite2D
var _top_pending_sprite: Sprite2D
var _treasure_sprite: Sprite2D
var _powerup_sprite: Sprite2D
var _alien_sprites: Array[Sprite2D] = []
var _laser_rects: Array[ColorRect] = []
var _laser_p2_rects: Array[ColorRect] = []
var _explosion_particles: GPUParticles2D
var _dust_particles: GPUParticles2D
var _drop_beacon: ColorRect
var _fuel_bar_bg: ColorRect
var _fuel_bar_fill: ColorRect
var _jetman_light: PointLight2D
var _explosion_light: PointLight2D
var _laser_light: PointLight2D
var _hitstop_timer: float = 0.0
var _shake_amp: float = 0.0
var _crash_scatter_t: float = 0.0


func _ready() -> void:
	_load_textures()
	_build_scene_nodes()


func bind_session(session: GameSession) -> void:
	_session = session
	_session.alien_exploded.connect(_on_explosion)
	_session.jetfighter_exploded.connect(_on_explosion)
	_session.jetman_died.connect(func(_p: int, _l: int) -> void: _on_explosion())
	_session.rocket_crashed.connect(func(_lvl: int) -> void:
		_explosion_particles.position = Vector2(JetpacConstants.ROCKET_BASE_X * LOGICAL_SCALE, (JetpacConstants.ROCKET_BASE_Y - 16) * LOGICAL_SCALE)
		_explosion_particles.restart()
		_explosion_light.position = _explosion_particles.position
		_explosion_light.energy = 2.0
		_explosion_light.visible = true
		_shake_amp = 7.5
		_crash_scatter_t = 1.0
	)


func _load_textures() -> void:
	var names := [
		"jetman_walk_r1", "jetman_walk_r2", "jetman_fly_r1", "jetman_fly_r2",
		"fuel_pod", "platform_ledge", "platform_ground",
		"powerup_overcharge", "powerup_emp",
		"alien_meteor", "alien_squidgy", "alien_sphere", "alien_jet_fighter",
		"alien_ufo", "alien_crossed_ship", "alien_spacecraft", "alien_frog",
	]
	for t in ["u1", "u2", "u3", "u4"]:
		for p in ["bottom", "middle", "top"]:
			names.append("rocket_%s_%s" % [t, p])
	for i in range(5):
		names.append("treasure_%d" % i)

	for n in names:
		var path := "res://assets/sprites/%s.png" % n
		var tex := load(path) as Texture2D
		if tex != null:
			var norm_path := "res://assets/sprites/%s_n.png" % n
			if ResourceLoader.exists(norm_path):
				var norm_tex := load(norm_path) as Texture2D
				if norm_tex != null:
					var ct := CanvasTexture.new()
					ct.diffuse_texture = tex
					ct.normal_texture = norm_tex
					_textures[n] = ct
					continue
			_textures[n] = tex

	# Pre-resolve indexed texture arrays for zero-allocation _process() lookups
	_jetman_tex = [
		_textures.get("jetman_walk_r1"),
		_textures.get("jetman_walk_r2"),
		_textures.get("jetman_fly_r1"),
		_textures.get("jetman_fly_r2"),
	]
	_rocket_tex.clear()
	for t in ["u1", "u2", "u3", "u4"]:
		_rocket_tex.append([
			_textures.get("rocket_%s_bottom" % t),
			_textures.get("rocket_%s_middle" % t),
			_textures.get("rocket_%s_top" % t),
		])
	_alien_tex.clear()
	for sp in JetpacConstants.ALIEN_SPECIES:
		_alien_tex.append(_textures.get("alien_%s" % sp["id"]))
	_treasure_tex.clear()
	for i in range(5):
		_treasure_tex.append(_textures.get("treasure_%d" % i))
	_fuel_tex = _textures.get("fuel_pod")
	_powerup_tex = [_textures.get("powerup_overcharge"), _textures.get("powerup_emp")]


func _build_scene_nodes() -> void:
	# Full-screen parallax nebula backdrop (1280x720) with baked tileable noise texture
	_backdrop = ColorRect.new()
	_backdrop.size = Vector2(1280, 720)
	var neb_mat := ShaderMaterial.new()
	neb_mat.shader = load("res://core/shaders/nebula_parallax.gdshader")
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.fractal_octaves = 3
	noise.frequency = 0.015
	var ntex := NoiseTexture2D.new()
	ntex.width = 256
	ntex.height = 256
	ntex.seamless = true
	ntex.noise = noise
	neb_mat.set_shader_parameter("nebula_noise", ntex)
	_backdrop.material = neb_mat
	add_child(_backdrop)

	_playfield_root = Node2D.new()
	_playfield_root.position = PLAYFIELD_OFFSET
	add_child(_playfield_root)

	# Subtle playfield border frame
	var border := ReferenceRect.new()
	border.size = Vector2(256.0 * LOGICAL_SCALE, 192.0 * LOGICAL_SCALE)
	border.border_color = Color(0.25, 0.55, 0.9, 0.28)
	border.border_width = 2.0
	border.editor_only = false
	_playfield_root.add_child(border)

	# Platforms aligned to $6003 top surfaces
	for plat in JetpacConstants.PLATFORMS:
		var spr := Sprite2D.new()
		var is_ground: bool = plat["id"] == "ground"
		spr.texture = _textures.get("platform_ground" if is_ground else "platform_ledge")
		spr.centered = false
		var px: float = float(plat["x"]) - float(plat["width"])
		var py: float = float(plat["y"])
		spr.position = Vector2(px * LOGICAL_SCALE, py * LOGICAL_SCALE)
		var target_w: float = float(plat["width"]) * 2.0 * LOGICAL_SCALE
		if spr.texture != null:
			spr.scale = Vector2(target_w / spr.texture.get_width(), SPRITE_SCALE)
		_playfield_root.add_child(spr)

	# Rocket parts (0=bottom, 1=middle, 2=top)
	for i in range(3):
		var rspr := Sprite2D.new()
		rspr.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
		_playfield_root.add_child(rspr)
		_rocket_parts.append(rspr)

	# Rocket thruster plumes (outer golden-orange flame + bright white-blue core)
	_rocket_thruster = _make_thruster_particles(Color(1.0, 0.52, 0.12), 64, 0.55, 42.0, 145.0, 7.0)
	_playfield_root.add_child(_rocket_thruster)
	_rocket_core_plume = _make_thruster_particles(Color(0.85, 0.95, 1.0), 40, 0.35, 18.0, 180.0, 5.0)
	_playfield_root.add_child(_rocket_core_plume)

	# Items & powerups
	_item_sprite = Sprite2D.new()
	_item_sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	_playfield_root.add_child(_item_sprite)

	_top_pending_sprite = Sprite2D.new()
	_top_pending_sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	_playfield_root.add_child(_top_pending_sprite)

	_treasure_sprite = Sprite2D.new()
	_treasure_sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	_playfield_root.add_child(_treasure_sprite)

	_powerup_sprite = Sprite2D.new()
	_powerup_sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	_playfield_root.add_child(_powerup_sprite)

	# Quad-laser beams (P1 + P2 Co-Op)
	var laser_shader := load("res://core/shaders/plasma_laser.gdshader")
	for _i in range(4):
		var lr := ColorRect.new()
		lr.visible = false
		var lmat := ShaderMaterial.new()
		lmat.shader = laser_shader
		lr.material = lmat
		_playfield_root.add_child(lr)
		_laser_rects.append(lr)

		var lr2 := ColorRect.new()
		lr2.visible = false
		var lmat2 := ShaderMaterial.new()
		lmat2.shader = laser_shader
		lr2.material = lmat2
		_playfield_root.add_child(lr2)
		_laser_p2_rects.append(lr2)

	# 6 Alien sprites
	for _i in range(6):
		var aspr := Sprite2D.new()
		aspr.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
		aspr.visible = false
		_playfield_root.add_child(aspr)
		_alien_sprites.append(aspr)

	# Jetman & thruster (cassette art: bright golden-orange flame)
	_jetman_thruster = _make_thruster_particles(Color(1.0, 0.68, 0.22), 20)
	_playfield_root.add_child(_jetman_thruster)

	_jetman_sprite = Sprite2D.new()
	_jetman_sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	_playfield_root.add_child(_jetman_sprite)

	# Player 2 Jetman & thruster (Co-Op, golden-amber suit tint)
	_jetman_p2_thruster = _make_thruster_particles(Color(0.35, 0.92, 1.0), 20)
	_playfield_root.add_child(_jetman_p2_thruster)

	_jetman_p2_sprite = Sprite2D.new()
	_jetman_p2_sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	_jetman_p2_sprite.modulate = Color(1.0, 0.82, 0.50)
	_jetman_p2_sprite.visible = false
	_playfield_root.add_child(_jetman_p2_sprite)

	# Shared explosion burst & lunar ground-effect dust
	_explosion_particles = _make_thruster_particles(Color(1.0, 0.85, 0.3), 24)
	_explosion_particles.one_shot = true
	_explosion_particles.explosiveness = 0.9
	_playfield_root.add_child(_explosion_particles)

	_dust_particles = _make_thruster_particles(Color(0.85, 0.80, 0.65, 0.7), 16, 0.35, 75.0, 45.0, 4.0)
	_playfield_root.add_child(_dust_particles)

	# Holographic fuel drop-beacon
	_drop_beacon = ColorRect.new()
	_drop_beacon.visible = false
	_drop_beacon.size = Vector2(8.0 * LOGICAL_SCALE, 180.0 * LOGICAL_SCALE)
	_drop_beacon.color = Color(0.25, 0.95, 1.0, 0.18)
	_playfield_root.add_child(_drop_beacon)

	# Diegetic vertical fuel bar directly on the rocket hull
	_fuel_bar_bg = ColorRect.new()
	_fuel_bar_bg.size = Vector2(6.0, 96.0)
	_fuel_bar_bg.color = Color(0.08, 0.12, 0.16, 0.85)
	_fuel_bar_bg.visible = false
	_playfield_root.add_child(_fuel_bar_bg)

	_fuel_bar_fill = ColorRect.new()
	_fuel_bar_fill.size = Vector2(4.0, 0.0)
	_fuel_bar_fill.color = Color(0.18, 0.95, 0.45)
	_fuel_bar_fill.visible = false
	_playfield_root.add_child(_fuel_bar_fill)

	# Dynamic PointLight2D rim/glow lights for thruster & explosions
	var light_tex := _make_radial_light_texture()
	_jetman_light = PointLight2D.new()
	_jetman_light.texture = light_tex
	_jetman_light.color = Color(1.0, 0.72, 0.30)
	_jetman_light.energy = 0.0
	_jetman_light.texture_scale = 1.6
	_jetman_light.visible = false
	_playfield_root.add_child(_jetman_light)

	_explosion_light = PointLight2D.new()
	_explosion_light.texture = light_tex
	_explosion_light.color = Color(1.0, 0.55, 0.25)
	_explosion_light.energy = 0.0
	_explosion_light.texture_scale = 2.4
	_explosion_light.visible = false
	_playfield_root.add_child(_explosion_light)

	_laser_light = PointLight2D.new()
	_laser_light.texture = light_tex
	_laser_light.color = Color(0.35, 1.0, 1.0)
	_laser_light.energy = 0.0
	_laser_light.texture_scale = 1.8
	_laser_light.visible = false
	_playfield_root.add_child(_laser_light)


func _make_thruster_particles(col: Color, amount: int, life: float = 0.32, spread_deg: float = 28.0, vel_max: float = 85.0, scale_max: float = 6.0) -> GPUParticles2D:
	var p := GPUParticles2D.new()
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	var mat := ParticleProcessMaterial.new()
	mat.direction = Vector3(0, 1, 0)
	mat.spread = spread_deg
	mat.initial_velocity_min = 35.0
	mat.initial_velocity_max = vel_max
	mat.scale_min = 3.0
	mat.scale_max = scale_max
	mat.color = col
	p.process_material = mat
	return p


func _make_radial_light_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 128
	tex.height = 128
	return tex


func _on_explosion() -> void:
	if _session == null:
		return
	_explosion_particles.position = Vector2(_session.jetman.x * LOGICAL_SCALE, (_session.jetman.y - 12) * LOGICAL_SCALE)
	_explosion_particles.restart()
	_explosion_light.position = _explosion_particles.position
	_explosion_light.energy = 1.6
	_explosion_light.visible = true
	_hitstop_timer = 0.025
	Engine.time_scale = 0.25
	_shake_amp = maxf(_shake_amp, 4.5)


func _lerp_wrap_x(a: float, b: float, t: float) -> float:
	var dx := b - a
	if dx > 128.0:
		dx -= 256.0
	elif dx < -128.0:
		dx += 256.0
	return fposmod(a + dx * t, 256.0)


func _process(delta: float) -> void:
	if _hitstop_timer > 0.0:
		_hitstop_timer -= delta / maxf(0.05, Engine.time_scale)
		if _hitstop_timer <= 0.0:
			Engine.time_scale = 1.0
	if _crash_scatter_t > 0.0:
		_crash_scatter_t = maxf(0.0, _crash_scatter_t - delta / 0.65)
	if _session == null:
		return

	var alpha := Engine.get_physics_interpolation_fraction() if _session.playing else 1.0

	# Update nebula tier colors only when tier changes
	var cur_tier := _session.rocket.tier
	if cur_tier != _last_nebula_tier:
		_last_nebula_tier = cur_tier
		var neb_mat := _backdrop.material as ShaderMaterial
		if neb_mat != null:
			var pal_a := [Vector3(0.10, 0.14, 0.38), Vector3(0.35, 0.08, 0.12), Vector3(0.30, 0.18, 0.05), Vector3(0.05, 0.26, 0.34)]
			var pal_b := [Vector3(0.32, 0.08, 0.36), Vector3(0.18, 0.05, 0.28), Vector3(0.10, 0.22, 0.28), Vector3(0.26, 0.10, 0.40)]
			neb_mat.set_shader_parameter("neb_a", pal_a[cur_tier & 3])
			neb_mat.set_shader_parameter("neb_b", pal_b[cur_tier & 3])

	# Update Jetman (smooth subpixel + 50 Hz physics interpolation)
	var j := _session.jetman
	_jetman_sprite.visible = j.active and j.alive
	var jx := _lerp_wrap_x(j.prev_fx, j.fx, alpha)
	var jy := lerpf(j.prev_fy, j.fy, alpha)
	if _jetman_sprite.visible:
		var tidx := 2 if j.flying else 0
		if j.flying and ((_session.frame_count >> 2) & 1) == 1:
			tidx = 3
		elif not j.flying and (j.walking or absi(j.vx) > 1) and ((j.walk_frame >> 2) & 1) == 1:
			tidx = 1
		if _jetman_sprite.texture != _jetman_tex[tidx]:
			_jetman_sprite.texture = _jetman_tex[tidx]
		_jetman_sprite.flip_h = j.facing_left
		_jetman_sprite.position = Vector2(jx * LOGICAL_SCALE, (jy - 8.5) * LOGICAL_SCALE)

	_jetman_thruster.emitting = j.active and j.alive and j.thrusting
	_jetman_thruster.position = Vector2(jx * LOGICAL_SCALE, (jy - 1.0) * LOGICAL_SCALE)
	_jetman_light.visible = j.active and j.alive
	if _jetman_light.visible:
		_jetman_light.position = Vector2(jx * LOGICAL_SCALE, (jy - 8.0) * LOGICAL_SCALE)
		_jetman_light.energy = 1.1 if j.thrusting else 0.25
	if _explosion_light.visible:
		_explosion_light.energy = lerpf(_explosion_light.energy, 0.0, 0.16)
		if _explosion_light.energy < 0.02:
			_explosion_light.energy = 0.0
			_explosion_light.visible = false

	# Thruster ground-effect dust over ANY platform (ground or elevated ledges)
	var dust_y := -1.0
	if j.active and j.alive and j.thrusting:
		for plat in JetpacConstants.PLATFORMS:
			var py: float = float(plat["y"])
			var dx := absf(jx - float(plat["x"]))
			if dx > 128.0:
				dx = 256.0 - dx
			if dx < float(plat["width"]) and jy <= py + 2.0 and jy >= py - 18.0:
				dust_y = py - 1.0
				break
	_dust_particles.emitting = dust_y > 0.0
	if dust_y > 0.0:
		_dust_particles.position = Vector2(jx * LOGICAL_SCALE, dust_y * LOGICAL_SCALE)

	# Update Player 2 Jetman (Co-Op)
	var j2 := _session.jetman_p2
	_jetman_p2_sprite.visible = _session.coop_2p and j2.active and j2.alive
	var j2x := _lerp_wrap_x(j2.prev_fx, j2.fx, alpha)
	var j2y := lerpf(j2.prev_fy, j2.fy, alpha)
	if _jetman_p2_sprite.visible:
		var t2_idx := 2 if j2.flying else 0
		if j2.flying and ((_session.frame_count >> 2) & 1) == 1:
			t2_idx = 3
		elif not j2.flying and (j2.walking or absi(j2.vx) > 1) and ((j2.walk_frame >> 2) & 1) == 1:
			t2_idx = 1
		if _jetman_p2_sprite.texture != _jetman_tex[t2_idx]:
			_jetman_p2_sprite.texture = _jetman_tex[t2_idx]
		_jetman_p2_sprite.flip_h = j2.facing_left
		_jetman_p2_sprite.position = Vector2(j2x * LOGICAL_SCALE, (j2y - 8.5) * LOGICAL_SCALE)
	_jetman_p2_thruster.emitting = _session.coop_2p and j2.active and j2.alive and j2.thrusting
	_jetman_p2_thruster.position = Vector2(j2x * LOGICAL_SCALE, (j2y - 1.0) * LOGICAL_SCALE)

	# Update Rocket
	var r := _session.rocket
	var ry := lerpf(float(r.prev_y), float(r.y), alpha)
	var r_tier_tex: Array = _rocket_tex[r.tier & 3]
	for i in range(3):
		var rspr := _rocket_parts[i]
		rspr.visible = i < r.modules_attached
		if rspr.texture != r_tier_tex[i]:
			rspr.texture = r_tier_tex[i]
		rspr.position = Vector2(r.x * LOGICAL_SCALE, (ry - 8.0 - i * 16.0) * LOGICAL_SCALE)
		rspr.modulate = Color.WHITE

	var r_launching := (r.state == RocketSim.RocketState.TAKEOFF or r.state == RocketSim.RocketState.LANDING)
	_rocket_thruster.emitting = r_launching
	_rocket_thruster.position = Vector2(r.x * LOGICAL_SCALE, (ry + 2.0) * LOGICAL_SCALE)
	_rocket_core_plume.emitting = r_launching
	_rocket_core_plume.position = Vector2(r.x * LOGICAL_SCALE, (ry + 2.0) * LOGICAL_SCALE)

	# Holographic drop-beacon & diegetic fuel cells
	_drop_beacon.visible = r.fuel_beacon_ticks > 0
	if _drop_beacon.visible:
		_drop_beacon.position = Vector2((r._pending_fuel_x - 4) * LOGICAL_SCALE, 10.0 * LOGICAL_SCALE)
		_drop_beacon.modulate.a = 0.45 + 0.45 * sin(float(_session.frame_count) * 0.45)

	# Diegetic fuel bar on the assembled rocket hull (fills upward with green)
	var show_gauge := r.modules_attached >= 3
	_fuel_bar_bg.visible = show_gauge
	_fuel_bar_fill.visible = show_gauge
	if show_gauge:
		var gx := r.x * LOGICAL_SCALE - 3.0
		var gy := (ry - 34.0) * LOGICAL_SCALE
		var bar_h := 96.0
		_fuel_bar_bg.position = Vector2(gx, gy)
		var frac := clampf(float(r.fuel_pods) / float(JetpacConstants.FUEL_PODS_REQUIRED), 0.0, 1.0)
		var fill_h := (bar_h - 2.0) * frac
		_fuel_bar_fill.size = Vector2(4.0, fill_h)
		_fuel_bar_fill.position = Vector2(gx + 1.0, gy + (bar_h - 1.0) - fill_h)
		_fuel_bar_fill.color = Color(0.25, 1.0, 0.50) if r.fuel_pods < 6 else Color(0.45, 1.0, 0.35)

	if r_launching:
		_shake_amp = maxf(_shake_amp, 2.2)
	if _shake_amp > 0.05:
		_playfield_root.position = PLAYFIELD_OFFSET + Vector2(randf_range(-_shake_amp, _shake_amp), randf_range(-_shake_amp, _shake_amp))
		_shake_amp = lerpf(_shake_amp, 0.0, 0.18)
	else:
		_playfield_root.position = PLAYFIELD_OFFSET

	# Update active item / fuel pod (with crash-scatter spin & arc if active)
	var item := r.module_or_fuel
	_item_sprite.visible = item.active
	if item.active:
		var desired_item_tex: Texture2D = r_tier_tex[1 if item.module_index == 1 else 2] if item.is_module else _fuel_tex
		if _item_sprite.texture != desired_item_tex:
			_item_sprite.texture = desired_item_tex
		var ix := _lerp_wrap_x(float(item.prev_x), float(item.x), alpha)
		var iy := lerpf(float(item.prev_y), float(item.y), alpha)
		var target_pos := Vector2(ix * LOGICAL_SCALE, (iy - 8.0) * LOGICAL_SCALE)
		if _crash_scatter_t > 0.0 and item.is_module:
			var p := 1.0 - _crash_scatter_t
			var origin := Vector2(JetpacConstants.ROCKET_BASE_X * LOGICAL_SCALE, (JetpacConstants.ROCKET_BASE_Y - 24.0) * LOGICAL_SCALE)
			var arc := Vector2(0.0, -sin(p * PI) * 44.0 * LOGICAL_SCALE)
			_item_sprite.position = origin.lerp(target_pos, p) + arc
			_item_sprite.rotation = p * TAU * 2.0
		else:
			_item_sprite.position = target_pos
			_item_sprite.rotation = 0.0

	# Update pending top module (with crash-scatter spin & arc if active)
	_top_pending_sprite.visible = r.top_module_pending.active
	if r.top_module_pending.active:
		if _top_pending_sprite.texture != r_tier_tex[2]:
			_top_pending_sprite.texture = r_tier_tex[2]
		var top_pos := Vector2(r.top_module_pending.x * LOGICAL_SCALE, (r.top_module_pending.y - 8) * LOGICAL_SCALE)
		if _crash_scatter_t > 0.0:
			var p2 := 1.0 - _crash_scatter_t
			var origin2 := Vector2(JetpacConstants.ROCKET_BASE_X * LOGICAL_SCALE, (JetpacConstants.ROCKET_BASE_Y - 40.0) * LOGICAL_SCALE)
			var arc2 := Vector2(0.0, -sin(p2 * PI) * 58.0 * LOGICAL_SCALE)
			_top_pending_sprite.position = origin2.lerp(top_pos, p2) + arc2
			_top_pending_sprite.rotation = -p2 * TAU * 3.0
		else:
			_top_pending_sprite.position = top_pos
			_top_pending_sprite.rotation = 0.0

	# Update treasure
	_treasure_sprite.visible = r.treasure.active
	if r.treasure.active:
		var tr_tex := _treasure_tex[r.treasure.kind % 5]
		if _treasure_sprite.texture != tr_tex:
			_treasure_sprite.texture = tr_tex
		_treasure_sprite.position = Vector2(r.treasure.x * LOGICAL_SCALE, (r.treasure.y - 8) * LOGICAL_SCALE)

	# Update power-up
	_powerup_sprite.visible = _session.powerup.active
	if _session.powerup.active:
		var ptex := _powerup_tex[0 if _session.powerup.kind == GameSession.PowerUpKind.LASER_OVERCHARGE else 1]
		if _powerup_sprite.texture != ptex:
			_powerup_sprite.texture = ptex
		_powerup_sprite.position = Vector2(_session.powerup.x * LOGICAL_SCALE, (_session.powerup.y - 8) * LOGICAL_SCALE)

	# Update Quad-Laser beams (P1 + P2) & laser rim-light
	var any_laser := false
	for i in range(4):
		_update_laser_rect(_session.lasers.beams[i], _laser_rects[i], i)
		_update_laser_rect(_session.lasers_p2.beams[i], _laser_p2_rects[i], i + 4)
		if _session.lasers.beams[i].active and not any_laser:
			any_laser = true
			var b := _session.lasers.beams[i]
			_laser_light.visible = true
			_laser_light.position = Vector2(float(b.head_x) * LOGICAL_SCALE, float(b.y) * LOGICAL_SCALE)
			_laser_light.color = JetpacConstants.LASER_COLOURS[b.colour_idx]
			_laser_light.energy = 1.25
	if not any_laser and _laser_light.visible:
		_laser_light.energy = lerpf(_laser_light.energy, 0.0, 0.25)
		if _laser_light.energy < 0.02:
			_laser_light.energy = 0.0
			_laser_light.visible = false

	# Update 6 Alien slots (interpolated)
	for i in range(6):
		var slot := _session.aliens.slots[i]
		var aspr := _alien_sprites[i]
		aspr.visible = slot.active and not slot.exploding
		if aspr.visible:
			var atex := _alien_tex[slot.species & 7]
			if aspr.texture != atex:
				aspr.texture = atex
			aspr.flip_h = slot.dir_left
			var ax := _lerp_wrap_x(slot.prev_fx, slot.fx, alpha)
			var ay := lerpf(slot.prev_fy, slot.fy, alpha)
			aspr.position = Vector2(ax * LOGICAL_SCALE, (ay - 8.0) * LOGICAL_SCALE)


func _update_laser_rect(b: LaserSim.Beam, lr: ColorRect, slot_idx: int) -> void:
	lr.visible = b.active
	if b.active:
		var x1 := float(b.tail_x)
		var x2 := float(b.head_x)
		var min_x := minf(x1, x2)
		var span := maxf(8.0, absf(x2 - x1))
		if span > 128.0:
			span = 48.0
		lr.position = Vector2(min_x * LOGICAL_SCALE, (b.y - 3) * LOGICAL_SCALE)
		lr.size = Vector2(span * LOGICAL_SCALE, 6.0 * LOGICAL_SCALE)
		if _laser_last_col[slot_idx] != b.colour_idx:
			_laser_last_col[slot_idx] = b.colour_idx
			var lmat := lr.material as ShaderMaterial
			if lmat != null:
				lmat.set_shader_parameter("beam_color", JetpacConstants.LASER_COLOURS[b.colour_idx])
