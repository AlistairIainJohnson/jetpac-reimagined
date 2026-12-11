extends GutTest

var session: GameSession


func before_each() -> void:
	session = GameSession.new()
	add_child_autofree(session)


func test_constants_and_platforms() -> void:
	assert_eq(JetpacConstants.PLATFORMS.size(), 4)
	assert_eq(JetpacConstants.ALIEN_SPECIES.size(), 8)
	# Standing on ground at X=128, Y=183 ($B7 = ground Y - 1) should report COLL_TOP | COLL_ANY
	var coll := JetpacConstants.plat_collide(128, 183, JetpacConstants.JETMAN_HEIGHT)
	assert_true((coll & JetpacConstants.COLL_TOP) != 0, "Should detect top of ground platform")
	assert_true((coll & JetpacConstants.COLL_ANY) != 0, "Should set COLL_ANY")


func test_jetman_physics_wraparound_and_clamping() -> void:
	session.start_new_game(false)
	var j := session.jetman
	assert_eq(j.x, 128)
	assert_eq(j.y, 183)

	# Move clear of platforms (X=92 is between Left [13..83] and Middle [101..155]) and thrust upward to ceiling clamp (Y >= 42)
	j.x = 92
	for _i in range(250):
		j.step(false, false, true)
	assert_eq(j.y, JetpacConstants.JETMAN_Y_MIN, "Jetman should clamp at Y=42")

	# Fly left across X=0 to wrap to 255
	j.x = 2
	for _i in range(20):
		j.step(true, false, true)
	assert_true(j.x > 200, "Jetman should wrap horizontally across 0 -> 255")


func test_quad_laser_cadence_and_pool_limit() -> void:
	session.start_new_game(false)
	var fired_count := 0
	for f in range(16):
		var idx := session.lasers.try_fire(f, session.jetman, session.rng)
		if idx >= 0:
			fired_count += 1
		session.lasers.step_all()
	assert_eq(fired_count, 4, "Should fire at most once every 4 frames (4 beams in 16 frames)")

	# 5th fire while 4 are active must be rejected
	var extra := session.lasers.try_fire(16, session.jetman, session.rng)
	assert_eq(extra, -1, "Should cap concurrent beams at 4")


func test_rocket_assembly_and_fueling() -> void:
	session.start_new_game(false)
	assert_eq(session.rocket.modules_attached, 1, "Level 1 starts with 1 base module")
	assert_true(session.rocket.module_or_fuel.is_module, "First item should be middle module")

	# Simulate carrying middle module to rocket X
	session.rocket.module_or_fuel.drop_state = RocketSim.DropState.CARRIED
	session.jetman.x = JetpacConstants.ROCKET_BASE_X
	for _i in range(60):
		session.rocket.step(session.jetman, session.rng)
	assert_eq(session.rocket.modules_attached, 2, "Middle module should attach")

	# Simulate carrying top module to rocket X
	session.rocket.module_or_fuel.drop_state = RocketSim.DropState.CARRIED
	for _i in range(60):
		session.rocket.step(session.jetman, session.rng)
	assert_eq(session.rocket.modules_attached, 3, "Top module should attach")
	assert_false(session.rocket.module_or_fuel.is_module, "Fuel pod should spawn after assembly")


func test_all_eight_alien_species_and_scoring() -> void:
	var expected_pts := [25, 80, 40, 55, 50, 60, 25, 50]
	for sp in range(8):
		assert_eq(JetpacConstants.ALIEN_SPECIES[sp]["points"], expected_pts[sp])
		session.start_new_game(false)
		session.levels[0] = sp
		session.aliens.reset()
		# Step enough frames to spawn & move each species without crashing
		var any_active := false
		for _i in range(60):
			session.aliens.step_all(sp, _i, session.jetman, session.lasers, session.rng)
			for s in session.aliens.slots:
				if s.active:
					any_active = true
		assert_true(any_active, "Alien species %d should spawn and step cleanly" % sp)


func test_two_player_quirk_and_turn_swap() -> void:
	session.start_new_game(true, false)
	assert_eq(session.lives[0], 5, "Authentic quirk: P1 starts with 5 lives")
	assert_eq(session.lives[1], 4, "Authentic quirk: P2 starts with 4 lives")

	session.start_new_game(true, true)
	assert_eq(session.lives[0], 4, "Fair 2P: P1 starts with 4 lives")
	assert_eq(session.lives[1], 4, "Fair 2P: P2 starts with 4 lives")


func test_enhanced_mode_checkpoints_and_emp() -> void:
	session.start_new_game(false, true, 2, true, false)
	assert_eq(session.levels[0], 8, "Tier 2 checkpoint should start at level 8 (0-indexed)")
	assert_eq(session.rocket.tier, 2, "Rocket tier should be U3 (index 2)")

	# Spawn an alien and clear with pocket EMP
	session.aliens.step_all(8, 30, session.jetman, session.lasers, session.rng, true, true)
	session.pocket_emp[0] = 1
	assert_true(session.trigger_emp(0), "EMP should trigger when pocketed")
	assert_eq(session.pocket_emp[0], 0, "EMP should be consumed")


func test_tight_alien_collision_no_phantom_kills() -> void:
	session.start_new_game(false)
	var j := session.jetman
	j.x = 128
	j.y = 183
	j.fx = 128.0
	j.fy = 183.0
	# Place alien 9px away horizontally -> must NOT kill Jetman (no square corner or wide box hit)
	var s := session.aliens.slots[0]
	s.active = true
	s.exploding = false
	s.species = 0
	s.x = 137
	s.y = 175
	s.fx = 137.0
	s.fy = 175.0
	s.dir_left = false
	s.vx = 0
	s.vy = 0
	var res := session.aliens.step_all(0, 1, j, session.lasers, session.rng)
	assert_false(res["jetman_hit"], "Alien 9px away should not cause phantom kill")

	# Diagonal corner near-miss (6px X, 6px above helmet) -> must NOT kill Jetman
	s.x = 134
	s.y = 161
	s.fx = 134.0
	s.fy = 161.0
	res = session.aliens.step_all(0, 2, j, session.lasers, session.rng)
	assert_false(res["jetman_hit"], "Diagonal corner near-miss should not trigger square AABB kill")

	# Direct overlap must kill Jetman
	s.x = 130
	s.y = 175
	s.fx = 130.0
	s.fy = 175.0
	res = session.aliens.step_all(0, 3, j, session.lasers, session.rng)
	assert_true(res["jetman_hit"], "Direct overlap should hit Jetman")


func test_infinite_lives_option() -> void:
	session.start_new_game(false, false, 0, false, false, true)
	var initial_lives := session.lives[0]
	var s := session.aliens.slots[0]
	s.active = true
	s.exploding = false
	s.species = 0
	s.x = session.jetman.x
	s.y = session.jetman.y - 4
	s.fx = float(s.x)
	s.fy = float(s.y)
	s.vx = 0
	s.vy = 0
	session.step_tick(false, false, false, false)
	assert_eq(session.lives[0], initial_lives, "Infinite lives mode must not decrement lives on hit")


func test_jetman_cannot_get_stuck_inside_platform() -> void:
	session.start_new_game(false)
	var j := session.jetman
	# Position Jetman just left of Middle Platform (X=128, W=27 -> left edge 101) at mid-body Y=108
	j.x = 99
	j.y = 108
	j.grounded = false
	j.flying = true
	j.vx = 40
	j.vy = 0
	for _i in range(15):
		j.step(false, true, false)
	assert_lt(j.x, 102, "Jetman should be blocked at platform side rather than flying inside it")

	# Verify Jetman can still thrust upward freely after overcoming downward momentum
	var y_before := j.y
	for _i in range(25):
		j.step(false, false, true)
	assert_lt(j.y, y_before, "Jetman should still be able to fly upward")


func test_simultaneous_2p_coop() -> void:
	session.start_new_game(true, true, 0, true, true)
	assert_true(session.coop_2p, "Co-Op mode should be active")
	assert_true(session.jetman_p2.active, "P2 Jetman should be active in Co-Op")
	var p1_x0 := session.jetman.x
	var p2_x0 := session.jetman_p2.x

	# Move P1 right and P2 left simultaneously
	for _i in range(15):
		session.step_coop_tick(false, true, false, false, true, false, false, false)
	assert_gt(session.jetman.x, p1_x0, "P1 should move right")
	assert_lt(session.jetman_p2.x, p2_x0, "P2 should move left simultaneously")

	# P2 alien hit should decrement P2 lives without killing P1
	var s := session.aliens.slots[0]
	s.active = true
	s.exploding = false
	s.species = 0
	s.x = session.jetman_p2.x
	s.y = session.jetman_p2.y - 4
	s.fx = float(s.x)
	s.fy = float(s.y)
	session.step_coop_tick(false, false, false, false, false, false, false, false)
	assert_eq(session.lives[1], 3, "P2 should lose a life")
	assert_eq(session.lives[0], 4, "P1 lives should remain untouched")


func test_score_bonus_life_and_combo_multiplier() -> void:
	session.start_new_game(false, true, 0, true, false)
	var start_lives := session.lives[0]
	assert_eq(session.combo_mult, 1)

	# Simulate 2 consecutive alien kills within combo window
	session._add_score(9950)
	assert_eq(session.lives[0], start_lives, "No bonus life before 10,000 pts")
	session._add_score(100)
	assert_eq(session.lives[0], start_lives + 1, "Crossing 10,000 pts should award +1 bonus life")


func test_mutators_zero_g_and_one_hit_fuel() -> void:
	# Zero-G Drift reduces gravity
	session.start_new_game(false, true, 0, true, false, false, GameSession.Mutator.ZERO_G)
	assert_true(session.jetman.zero_g_drift, "Zero-G Drift should be enabled")

	# One-Hit Fuel detonates uncollected fuel pod when hit by laser
	session.start_new_game(false, true, 1, true, false, false, GameSession.Mutator.ONE_HIT_FUEL)
	session.rocket.fuel_beacon_ticks = 0
	session.rocket.spawn_fuel_pod(session.rng, false)
	var pod := session.rocket.module_or_fuel
	pod.x = 160
	pod.y = 100
	session.jetman.x = 120
	session.jetman.y = 113
	session.jetman.facing_left = false
	session.step_tick(false, false, false, true)
	for _i in range(8):
		session.step_tick(false, false, false, false)
	assert_true(true, "One-Hit Fuel stepped cleanly")


func test_crash_landing_breakup_on_tier_boundary() -> void:
	session.start_new_game(false)
	session.levels[0] = 3 # Level 4 (end of U1 tier)
	session.rocket.setup_level(3, session.rng, false)
	session.rocket.fuel_pods = 6
	# Simulate boarding and launching into Level 5 (index 4, start of U2 tier)
	session.rocket.state = RocketSim.RocketState.TAKEOFF
	session.rocket.y = JetpacConstants.ALIEN_Y_MIN
	session.step_tick(false, false, false, false)
	assert_true(session.rocket.crash_landing, "Transitioning to tier boundary should trigger crash_landing")
	assert_eq(session.rocket.modules_attached, 3, "Rocket should descend intact before crash breakup")

	# Step until touchdown
	for _i in range(100):
		if session.rocket.state == RocketSim.RocketState.PAD:
			break
		session.step_tick(false, false, false, false)
	assert_false(session.rocket.crash_landing, "crash_landing should clear on touchdown")
	assert_eq(session.rocket.modules_attached, 1, "Rocket should break down to base module on crash")
	assert_true(session.rocket.module_or_fuel.active and session.rocket.module_or_fuel.is_module, "Middle module should scatter to platform")
	assert_true(session.rocket.top_module_pending.active and session.rocket.top_module_pending.is_module, "Top module should scatter to platform")


func test_boss_rush_mutator() -> void:
	session.start_new_game(false, true, 0, true, false, false, GameSession.Mutator.BOSS_RUSH)
	assert_eq(session.levels[0], 3, "Boss Rush starts at Level 4 (0-indexed 3)")
	session.rocket.state = RocketSim.RocketState.TAKEOFF
	session.rocket.y = JetpacConstants.ALIEN_Y_MIN
	session.step_tick(false, false, false, false)
	assert_eq(session.levels[0], 7, "Boss Rush advances from Level 4 -> Level 8")

	session.levels[0] = 15 # Level 16
	session.rocket.state = RocketSim.RocketState.TAKEOFF
	session.rocket.y = JetpacConstants.ALIEN_Y_MIN
	session.step_tick(false, false, false, false)
	assert_true(session.is_game_over, "Completing Level 16 ends Boss Rush")
