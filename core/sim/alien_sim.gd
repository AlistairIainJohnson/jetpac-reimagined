class_name AlienSim
extends RefCounted
## Pure 50 Hz simulation of the 6-slot alien pool and all 8 alien species AI ($5D50-$5D7F).

class AlienSlot:
	var active: bool = false
	var exploding: bool = false
	var explode_timer: int = 0
	var species: int = 0 # 0..7
	var x: int = 0
	var y: int = 0
	var fx: float = 0.0
	var fy: float = 0.0
	var prev_fx: float = 0.0
	var prev_fy: float = 0.0
	var dir_left: bool = false
	var dir_down: bool = true
	var vx: int = 2
	var vy: int = 0
	var sub_x: int = 0
	var sub_y: int = 0
	var timer: int = 0
	var state_flag: int = 0

var slots: Array[AlienSlot] = []
var _spawn_cooldown: int = 20


func _init() -> void:
	for _i in range(6):
		slots.append(AlienSlot.new())


func reset() -> void:
	for s in slots:
		s.active = false
		s.exploding = false
	_spawn_cooldown = 20


func step_all(level: int, frame_count: int, jetman: JetmanSim, lasers: LaserSim, rng: JetpacRng, mixed_waves: bool = false, anti_camp: bool = false, jetman_p2: JetmanSim = null, lasers_p2: LaserSim = null, meteor_storm: bool = false) -> Dictionary:
	var result := {
		"killed_points": 0,
		"killed_species": -1,
		"killer_idx": 0,
		"jetfighter_exploded": false,
		"alien_exploded": false,
		"jetman_hit": false,
		"jetman_p2_hit": false,
	}

	var base_species := level % 8
	var max_aliens := mini(6, 4 + (level >> 2))
	var active_count := 0
	for s in slots:
		if s.active:
			active_count += 1

	_spawn_cooldown -= 1
	if active_count < max_aliens and _spawn_cooldown <= 0:
		var spawn_species := base_species
		if mixed_waves and level >= 4 and (rng.next_byte() & 0x03) == 0:
			spawn_species = (base_species + 1 + (rng.next_byte() & 1)) % 8
		if meteor_storm and (rng.next_byte() & 1) == 0:
			spawn_species = 0 # Extra diagonal Meteors during end-of-tier Meteor Storm
		_spawn_alien(spawn_species, rng)
		_spawn_cooldown = maxi(16, 42 - (level * 2))

	for s in slots:
		if not s.active:
			continue
		s.prev_fx = s.fx
		s.prev_fy = s.fy
		if s.exploding:
			s.explode_timer -= 1
			if s.explode_timer <= 0:
				s.active = false
				s.exploding = false
			continue

		_step_species(s, frame_count, jetman, rng, anti_camp, meteor_storm)
		s.fx = fposmod(float(s.x) + (s.sub_x / 256.0), 256.0)
		s.fy = float(s.y) + (s.sub_y / 256.0)

		# Laser hit check (P1 or P2)
		var hit_p1 := lasers.check_hit(s.x, s.y, 18, 22)
		var hit_p2 := (not hit_p1) and lasers_p2 != null and lasers_p2.check_hit(s.x, s.y, 18, 22)
		if hit_p1 or hit_p2:
			var pts: int = JetpacConstants.ALIEN_SPECIES[s.species]["points"]
			result["killed_points"] += pts
			result["killed_species"] = s.species
			result["killer_idx"] = 1 if hit_p2 else 0
			if s.species == 3:
				result["jetfighter_exploded"] = true
			else:
				result["alien_exploded"] = true
			s.exploding = true
			s.explode_timer = 14
			continue

		# Jetman collision check (tight capsule-vs-circle matching rendered 3D sprites, no square corners)
		if jetman.alive and jetman.active:
			if JetpacConstants.capsule_circle_overlap(jetman.fx, jetman.fy - 16.0, jetman.fy - 4.0, 3.2, s.fx, s.fy - 8.0, 4.3):
				s.exploding = true
				s.explode_timer = 14
				result["jetman_hit"] = true
				result["alien_exploded"] = true
		if jetman_p2 != null and jetman_p2.alive and jetman_p2.active and not s.exploding:
			if JetpacConstants.capsule_circle_overlap(jetman_p2.fx, jetman_p2.fy - 16.0, jetman_p2.fy - 4.0, 3.2, s.fx, s.fy - 8.0, 4.3):
				s.exploding = true
				s.explode_timer = 14
				result["jetman_p2_hit"] = true
				result["alien_exploded"] = true

	return result


func _spawn_alien(species: int, rng: JetpacRng) -> void:
	for s in slots:
		if not s.active:
			s.active = true
			s.exploding = false
			s.species = species
			s.dir_left = (rng.next_byte() & 1) == 1
			s.x = 248 if s.dir_left else 8
			s.y = 44 + (rng.next_byte() % 120)
			s.fx = float(s.x)
			s.fy = float(s.y)
			s.prev_fx = s.fx
			s.prev_fy = s.fy
			s.dir_down = (rng.next_byte() & 0x80) != 0
			s.vx = 1
			s.vy = 1 if (species == 0 or species == 6) and (rng.next_byte() & 3) == 0 else 0
			s.sub_x = 0
			s.sub_y = 0
			s.timer = 0
			s.state_flag = 0
			return


func _step_species(s: AlienSlot, frame_count: int, jetman: JetmanSim, rng: JetpacRng, anti_camp: bool = false, meteor_storm: bool = false) -> void:
	match s.species:
		0, 6: # Meteor & Spacecraft ($6D9C) - smooth subpixel glide
			var storm_mult := 480 if meteor_storm else 320
			s.sub_x += (storm_mult if not s.dir_left else -storm_mult)
			var mx := int(s.sub_x / 256.0)
			s.sub_x -= mx * 256
			s.x = (s.x + mx) & 0xFF
			s.sub_y += s.vy * 180
			var my := int(s.sub_y / 256.0)
			s.sub_y -= my * 256
			s.y = (s.y + my)
			if s.y > JetpacConstants.JETMAN_Y_MAX:
				s.y = JetpacConstants.ALIEN_Y_MIN
			if (JetpacConstants.plat_collide(s.x, s.y, 24) & JetpacConstants.COLL_ANY) != 0:
				s.exploding = true
				s.explode_timer = 12
		1: # Squidgy ($6A35)
			var coll := JetpacConstants.plat_collide(s.x, s.y, 24)
			if (coll & JetpacConstants.COLL_ANY) != 0:
				if (coll & JetpacConstants.COLL_TOP) != 0:
					s.dir_down = false
				elif (coll & JetpacConstants.COLL_BOTTOM) != 0:
					s.dir_down = true
				else:
					s.dir_left = not s.dir_left
			s.x = (s.x + (-1 if s.dir_left else 1)) & 0xFF
			s.y += 1 if s.dir_down else -1
			if s.y < 36:
				s.y = 36
				s.dir_down = true
			elif s.y > JetpacConstants.JETMAN_Y_MAX:
				s.y = JetpacConstants.JETMAN_Y_MAX
				s.dir_down = false
		2: # Sphere ($6BF8)
			var coll := JetpacConstants.plat_collide(s.x, s.y, 24)
			if (coll & JetpacConstants.COLL_ANY) != 0:
				if (coll & JetpacConstants.COLL_TOP) != 0:
					s.dir_down = false
				elif (coll & JetpacConstants.COLL_BOTTOM) != 0:
					s.dir_down = true
				else:
					s.dir_left = not s.dir_left
			if s.state_flag == 0 and (rng.next_byte() & 0x0F) == 0:
				s.state_flag = 1
				s.timer = (frame_count & 0x1F) + 16
				s.dir_down = (rng.next_byte() & 0x80) != 0
			if s.state_flag == 1:
				s.y += 1 if s.dir_down else -1
				if s.y < JetpacConstants.ALIEN_Y_MIN:
					s.y = JetpacConstants.ALIEN_Y_MIN
					s.dir_down = true
				elif s.y > JetpacConstants.JETMAN_Y_MAX:
					s.y = JetpacConstants.JETMAN_Y_MAX
					s.dir_down = false
				s.timer -= 1
				if s.timer <= 0:
					s.state_flag = 0
			s.x = (s.x + (-1 if s.dir_left else 1)) & 0xFF
		3: # Jet Fighter ($63A3)
			var dx := 0
			var dy := 0
			if s.state_flag == 1:
				s.timer -= 1
				if s.timer <= 0:
					s.exploding = true
					s.explode_timer = 12
					return
				dx = -2 if s.dir_left else 2
				dy = -1 if jetman.y < s.y else 1
			else:
				if (rng.next_byte() & 0x1F) == 0 or absi((jetman.y - 12) - s.y) <= 2:
					s.state_flag = 1
					s.timer = ((frame_count) & 0x7F) | 0x20
					s.dir_left = jetman.x < s.x
				dy = 1 if (frame_count & 0x40) != 0 else -1
			s.x = (s.x + dx) & 0xFF
			s.y += dy
			if s.y < JetpacConstants.ALIEN_Y_MIN or (JetpacConstants.plat_collide(s.x, s.y, 24) & JetpacConstants.COLL_ANY) != 0:
				s.exploding = true
				s.explode_timer = 12
		4, 7: # UFO & Frog chasers ($6AB8)
			var coll := JetpacConstants.plat_collide(s.x, s.y, 24)
			if (coll & JetpacConstants.COLL_ANY) != 0:
				if anti_camp and jetman.x >= 180 and jetman.y <= 56:
					# Anti-camp nudge: climb over right-platform ledge toward Jetman
					s.dir_down = jetman.y > s.y
					s.dir_left = jetman.x < s.x
				elif (coll & JetpacConstants.COLL_TOP) != 0:
					s.dir_down = false
				elif (coll & JetpacConstants.COLL_BOTTOM) != 0:
					s.dir_down = true
				else:
					s.dir_left = (coll & JetpacConstants.COLL_PLAT_LEFT) == 0
			# Smooth horizontal chase
			if jetman.x >= s.x:
				s.vx = mini(s.vx + 1, 15) if not s.dir_left else maxi(s.vx - 1, 0)
				if s.vx == 0:
					s.dir_left = false
			else:
				s.vx = mini(s.vx + 1, 15) if s.dir_left else maxi(s.vx - 1, 0)
				if s.vx == 0:
					s.dir_left = true
			s.sub_x += (s.vx << 5) * (-1 if s.dir_left else 1)
			var sx := int(s.sub_x / 256.0)
			s.sub_x -= sx * 256
			s.x = (s.x + sx) & 0xFF
			# Smooth vertical chase
			if jetman.y >= s.y:
				s.vy = mini(s.vy + 1, 15) if s.dir_down else maxi(s.vy - 1, 0)
				if s.vy == 0:
					s.dir_down = true
			else:
				s.vy = mini(s.vy + 1, 15) if not s.dir_down else maxi(s.vy - 1, 0)
				if s.vy == 0:
					s.dir_down = false
			s.sub_y += (s.vy << 5) * (1 if s.dir_down else -1)
			var sy := int(s.sub_y / 256.0)
			s.sub_y -= sy * 256
			s.y = clampi(s.y + sy, JetpacConstants.ALIEN_Y_MIN, JetpacConstants.JETMAN_Y_MAX)
		5: # Crossed Ship ($6CBE)
			var coll := JetpacConstants.plat_collide(s.x, s.y, 24)
			if (coll & JetpacConstants.COLL_ANY) != 0:
				if (coll & JetpacConstants.COLL_TOP) != 0:
					s.dir_down = false
					s.vy = (rng.next_byte() & 0x3F) + 8
				elif (coll & JetpacConstants.COLL_BOTTOM) != 0:
					s.dir_down = true
				else:
					s.dir_left = not s.dir_left
			s.x = (s.x + (-1 if s.dir_left else 1)) & 0xFF
			var arc_step := (s.vy << 1) * (1 if s.dir_down else -1)
			s.sub_y += arc_step
			var sy := int(s.sub_y / 256.0)
			s.sub_y -= sy * 256
			s.y = clampi(s.y + sy, JetpacConstants.ALIEN_Y_MIN, JetpacConstants.JETMAN_Y_MAX)
			if s.y <= JetpacConstants.ALIEN_Y_MIN:
				s.dir_down = true
			if s.dir_down:
				s.vy = mini(s.vy + 1, 255)
			else:
				s.vy -= 1
				if s.vy <= 0:
					s.dir_down = true
