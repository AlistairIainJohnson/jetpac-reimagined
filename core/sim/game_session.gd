class_name GameSession
extends Node
## Pure 50 Hz Jetpac simulation orchestrator ($5CF0-$5DF9).

signal laser_fired(beam_idx: int, colour_idx: int)
signal item_picked_up()
signal module_attached(module_index: int)
signal fuel_attached(fuel_count: int)
signal treasure_collected(kind: int, points: int)
signal rocket_launched(new_level: int)
signal rocket_landed(level: int)
signal rocket_crashed(level: int)
signal alien_killed(species: int, points: int)
signal jetfighter_exploded()
signal alien_exploded()
signal jetman_died(player_idx: int, lives_remaining: int)
signal turn_switched(new_player: int)
signal score_changed(p1_score: int, p2_score: int, hi_score: int)
signal lives_changed(p1_lives: int, p2_lives: int)
signal game_over_reached(winner_or_player: int)

signal powerup_spawned(kind: int)
signal powerup_collected(kind: int)
signal emp_triggered()
signal bonus_life_awarded(player_idx: int)
signal combo_changed(multiplier: int)
signal boss_rush_completed(total_seconds: float)

enum PowerUpKind { NONE = 0, LASER_OVERCHARGE = 1, EMP_BOMB = 2 }
enum Mutator { NONE = 0, ZERO_G = 1, ONE_HIT_FUEL = 2, TIME_ATTACK = 3, BOSS_RUSH = 4 }

class PowerUpSlot:
	var active: bool = false
	var kind: int = PowerUpKind.NONE
	var x: int = 0
	var y: int = 0

var rng: JetpacRng = JetpacRng.new()
var jetman: JetmanSim = JetmanSim.new()
var jetman_p2: JetmanSim = JetmanSim.new()
var lasers: LaserSim = LaserSim.new()
var lasers_p2: LaserSim = LaserSim.new()
var rocket: RocketSim = RocketSim.new()
var aliens: AlienSim = AlienSim.new()
var powerup: PowerUpSlot = PowerUpSlot.new()

var mode_2p: bool = false
var coop_2p: bool = false
var fair_2p_lives: bool = false
var infinite_lives: bool = false
var mixed_waves: bool = false
var anti_camp: bool = false
var powerups_enabled: bool = false
var unlocked_tier: int = 0
var mutator: int = Mutator.NONE
var time_attack_ticks: int = 0

var pocket_emp: Array[int] = [0, 0]
var overcharge_timer: Array[int] = [0, 0]
var combo_mult: int = 1
var _combo_timer: int = 0
var _next_bonus_score: Array[int] = [10000, 10000]
var _powerup_timer: int = 240
var active_player: int = 0
var scores: Array[int] = [0, 0]
var hi_score: int = 0
var lives: Array[int] = [JetpacConstants.STARTING_LIVES, JetpacConstants.STARTING_LIVES]
var levels: Array[int] = [0, 0]
var frame_count: int = 0
var begin_delay: int = 0
var playing: bool = false
var is_game_over: bool = false

var _inactive_rocket_snap: Dictionary = {}
var _respawn_timer: int = 0
var _respawn_timers_coop: Array[int] = [0, 0]


func start_new_game(two_player: bool, fair_lives: bool = false, start_tier: int = 0, use_enhanced: bool = false, use_coop: bool = false, use_infinite_lives: bool = false, use_mutator: int = Mutator.NONE) -> void:
	mode_2p = two_player
	coop_2p = two_player and use_coop
	fair_2p_lives = fair_lives or use_enhanced or coop_2p
	infinite_lives = use_infinite_lives
	mutator = use_mutator
	time_attack_ticks = 0
	mixed_waves = use_enhanced
	anti_camp = use_enhanced
	powerups_enabled = use_enhanced
	jetman.zero_g_drift = (mutator == Mutator.ZERO_G)
	jetman_p2.zero_g_drift = (mutator == Mutator.ZERO_G)
	var start_level := clampi(start_tier, 0, 3) * 4
	if mutator == Mutator.BOSS_RUSH:
		start_level = 3 # Jump straight into U1 climax (Lvl 4 -> 8 -> 12 -> 16)

	rng.reset()
	scores = [0, 0]
	levels = [start_level, start_level]
	# Authentic Spectrum quirk: P1 receives initial new-rocket bonus life at game start; P2 does not
	var p1_start_lives := JetpacConstants.STARTING_LIVES + (0 if fair_2p_lives else 1)
	lives = [p1_start_lives, JetpacConstants.STARTING_LIVES]
	active_player = 0
	frame_count = 0
	begin_delay = JetpacConstants.BEGIN_DELAY_2P if mode_2p else JetpacConstants.BEGIN_DELAY_1P
	playing = true
	is_game_over = false
	_respawn_timer = 0
	_respawn_timers_coop = [0, 0]
	pocket_emp = [0, 0]
	overcharge_timer = [0, 0]
	combo_mult = 1
	_combo_timer = 0
	_next_bonus_score = [10000, 10000]
	powerup.active = false
	_powerup_timer = 240

	jetman.reset()
	jetman_p2.reset()
	jetman_p2.active = coop_2p
	jetman_p2.x = 104
	lasers.reset()
	lasers_p2.reset()
	aliens.reset()
	rocket.setup_level(start_level, rng)
	_inactive_rocket_snap = rocket.snapshot()

	score_changed.emit(scores[0], scores[1], hi_score)
	lives_changed.emit(lives[0], lives[1])


func trigger_emp(player_idx: int = 0) -> bool:
	if not powerups_enabled or pocket_emp[player_idx] <= 0:
		return false
	pocket_emp[player_idx] -= 1
	var cleared_pts := 0
	for s in aliens.slots:
		if s.active and not s.exploding:
			s.exploding = true
			s.explode_timer = 14
			var pts: int = JetpacConstants.ALIEN_SPECIES[s.species]["points"]
			cleared_pts += pts
	if cleared_pts > 0:
		_add_score(cleared_pts)
	emp_triggered.emit()
	alien_exploded.emit()
	return true


func step_tick(in_left: bool, in_right: bool, in_up: bool, in_fire: bool, in_drop: bool = false) -> void:
	if not playing or is_game_over:
		return

	frame_count += 1
	rng.next_byte()
	if mutator == Mutator.TIME_ATTACK or mutator == Mutator.BOSS_RUSH:
		time_attack_ticks += 1

	if _combo_timer > 0:
		_combo_timer -= 1
		if _combo_timer == 0 and combo_mult > 1:
			combo_mult = 1
			combo_changed.emit(1)

	if begin_delay > 0:
		begin_delay -= 1

	if _respawn_timer > 0:
		_respawn_timer -= 1
		lasers.step_all()
		if _respawn_timer == 0:
			_handle_turn_or_respawn()
		return

	jetman.step(in_left, in_right, in_up)

	if in_fire and jetman.alive and jetman.active:
		var fire_frame := (frame_count & ~2) if overcharge_timer[active_player] > 0 else frame_count
		var fired := lasers.try_fire(fire_frame, jetman, rng)
		if fired >= 0:
			laser_fired.emit(fired, lasers.beams[fired].colour_idx)
	lasers.step_all()
	if overcharge_timer[active_player] > 0:
		overcharge_timer[active_player] -= 1

	# Single-slot falling power-up (Refuelled enhancement)
	if powerups_enabled:
		_step_powerup()

	var rev := rocket.step(jetman, rng, null, powerups_enabled, in_drop, false)
	if rev["picked_up"]:
		var bonus := 500 if rev["midair_catch"] else 0
		_add_score(JetpacConstants.SCORE_MODULE_OR_FUEL + bonus)
		item_picked_up.emit()
	if rev["module_attached"]:
		module_attached.emit(rocket.modules_attached)
	if rev["fuel_attached"]:
		fuel_attached.emit(rocket.fuel_pods)
	if rev["treasure_collected"]:
		var t_pts := 500 if (powerups_enabled and (levels[active_player] & 3) == 3) else JetpacConstants.SCORE_TREASURE
		_add_score(t_pts)
		treasure_collected.emit(rocket.treasure.kind, t_pts)
	if rev["launched"]:
		if mutator == Mutator.BOSS_RUSH:
			if levels[active_player] >= 15:
				is_game_over = true
				playing = false
				boss_rush_completed.emit(time_attack_ticks / 50.0)
				return
			levels[active_player] += 4
		else:
			levels[active_player] += 1
		lives[active_player] += 1
		lives_changed.emit(lives[0], lives[1])
		aliens.reset()
		lasers.reset()
		rocket.setup_level(levels[active_player], rng, true)
		rocket.state = RocketSim.RocketState.LANDING
		rocket.y = JetpacConstants.ALIEN_Y_MIN
		rocket.prev_y = rocket.y
		rocket_launched.emit(levels[active_player])
	if rev["crashed"]:
		rocket_crashed.emit(levels[active_player])
	if rev["landed"]:
		jetman.reset()
		rocket_landed.emit(levels[active_player])

	# One-Hit Fuel mutator: stray laser fire detonates uncollected fuel pods
	if mutator == Mutator.ONE_HIT_FUEL and rocket.module_or_fuel.active and not rocket.module_or_fuel.is_module and rocket.module_or_fuel.drop_state == RocketSim.DropState.NEW:
		if lasers.check_hit(rocket.module_or_fuel.x, rocket.module_or_fuel.y, 14, 14):
			rocket.module_or_fuel.active = false
			alien_exploded.emit()
			rocket.spawn_fuel_pod(rng, powerups_enabled)

	if rocket.state == RocketSim.RocketState.PAD:
		var storm := powerups_enabled and (levels[active_player] & 3) == 3
		var aev := aliens.step_all(levels[active_player], frame_count, jetman, lasers, rng, mixed_waves, anti_camp, null, null, storm)
		if aev["killed_points"] > 0:
			var pts: int = aev["killed_points"]
			if powerups_enabled:
				pts *= combo_mult
				combo_mult = mini(4, combo_mult + 1)
				_combo_timer = 125
				combo_changed.emit(combo_mult)
			_add_score(pts)
			alien_killed.emit(aev["killed_species"], pts)
		if aev["jetfighter_exploded"]:
			jetfighter_exploded.emit()
		if aev["alien_exploded"]:
			alien_exploded.emit()
		if aev["jetman_hit"] and jetman.alive:
			jetman.alive = false
			if not infinite_lives:
				lives[active_player] -= 1
			lives_changed.emit(lives[0], lives[1])
			jetman_died.emit(active_player, lives[active_player])
			_respawn_timer = 50


func step_coop_tick(p1_l: bool, p1_r: bool, p1_u: bool, p1_f: bool, p2_l: bool, p2_r: bool, p2_u: bool, p2_f: bool, p1_drop: bool = false, p2_drop: bool = false) -> void:
	if not playing or is_game_over:
		return

	frame_count += 1
	rng.next_byte()
	if mutator == Mutator.TIME_ATTACK or mutator == Mutator.BOSS_RUSH:
		time_attack_ticks += 1

	if _combo_timer > 0:
		_combo_timer -= 1
		if _combo_timer == 0 and combo_mult > 1:
			combo_mult = 1
			combo_changed.emit(1)

	# Individual respawn timers in Co-Op
	for idx in range(2):
		if _respawn_timers_coop[idx] > 0:
			_respawn_timers_coop[idx] -= 1
			if _respawn_timers_coop[idx] == 0 and lives[idx] > 0:
				var jm := jetman if idx == 0 else jetman_p2
				jm.reset()
				if idx == 1:
					jm.x = 104
					jm.fx = 104.0
					jm.prev_fx = 104.0

	if jetman.active and jetman.alive:
		jetman.step(p1_l, p1_r, p1_u)
		if p1_f:
			var f1 := (frame_count & ~2) if overcharge_timer[0] > 0 else frame_count
			var fired1 := lasers.try_fire(f1, jetman, rng)
			if fired1 >= 0:
				laser_fired.emit(fired1, lasers.beams[fired1].colour_idx)

	if jetman_p2.active and jetman_p2.alive:
		jetman_p2.step(p2_l, p2_r, p2_u)
		if p2_f:
			var f2 := (frame_count & ~2) if overcharge_timer[1] > 0 else frame_count
			var fired2 := lasers_p2.try_fire(f2, jetman_p2, rng)
			if fired2 >= 0:
				laser_fired.emit(fired2, lasers_p2.beams[fired2].colour_idx)

	lasers.step_all()
	lasers_p2.step_all()
	for idx in range(2):
		if overcharge_timer[idx] > 0:
			overcharge_timer[idx] -= 1

	# Competitive Refuelled touch: shooting the other player makes them drop a carried fuel pod/module
	if rocket.module_or_fuel.active and rocket.module_or_fuel.drop_state == RocketSim.DropState.CARRIED:
		if rocket.module_or_fuel.carrier_idx == 0 and jetman.alive and lasers_p2.check_hit(jetman.x, jetman.y, 14, 22):
			rocket.module_or_fuel.drop_state = RocketSim.DropState.NEW
		elif rocket.module_or_fuel.carrier_idx == 1 and jetman_p2.alive and lasers.check_hit(jetman_p2.x, jetman_p2.y, 14, 22):
			rocket.module_or_fuel.drop_state = RocketSim.DropState.NEW

	if powerups_enabled:
		_step_powerup()

	var rev := rocket.step(jetman, rng, jetman_p2, powerups_enabled, p1_drop, p2_drop)
	if rev["picked_up"]:
		var bonus := 500 if rev["midair_catch"] else 0
		_add_score_for(rev["picker_idx"], JetpacConstants.SCORE_MODULE_OR_FUEL + bonus)
		item_picked_up.emit()
	if rev["module_attached"]:
		module_attached.emit(rocket.modules_attached)
	if rev["fuel_attached"]:
		fuel_attached.emit(rocket.fuel_pods)
	if rev["treasure_collected"]:
		_add_score_for(rev["treasure_picker"], JetpacConstants.SCORE_TREASURE)
		treasure_collected.emit(rocket.treasure.kind, JetpacConstants.SCORE_TREASURE)
	if rev["launched"]:
		levels[0] += 1
		levels[1] = levels[0]
		if lives[0] > 0:
			lives[0] += 1
		if lives[1] > 0:
			lives[1] += 1
		lives_changed.emit(lives[0], lives[1])
		aliens.reset()
		lasers.reset()
		lasers_p2.reset()
		rocket.setup_level(levels[0], rng, true)
		rocket.state = RocketSim.RocketState.LANDING
		rocket.y = JetpacConstants.ALIEN_Y_MIN
		rocket.prev_y = rocket.y
		rocket_launched.emit(levels[0])
	if rev["crashed"]:
		rocket_crashed.emit(levels[0])
	if rev["landed"]:
		if lives[0] > 0:
			jetman.reset()
		if lives[1] > 0:
			jetman_p2.reset()
			jetman_p2.x = 104
			jetman_p2.fx = 104.0
			jetman_p2.prev_fx = 104.0
		rocket_landed.emit(levels[0])

	if rocket.state == RocketSim.RocketState.PAD:
		var aev := aliens.step_all(levels[0], frame_count, jetman, lasers, rng, mixed_waves, anti_camp, jetman_p2, lasers_p2)
		if aev["killed_points"] > 0:
			_add_score_for(aev["killer_idx"], aev["killed_points"])
			alien_killed.emit(aev["killed_species"], aev["killed_points"])
		if aev["jetfighter_exploded"]:
			jetfighter_exploded.emit()
		if aev["alien_exploded"]:
			alien_exploded.emit()
		if aev["jetman_hit"] and jetman.alive:
			_kill_coop_player(0, jetman)
		if aev["jetman_p2_hit"] and jetman_p2.alive:
			_kill_coop_player(1, jetman_p2)


func _kill_coop_player(idx: int, jm: JetmanSim) -> void:
	jm.alive = false
	if not infinite_lives:
		lives[idx] = maxi(0, lives[idx] - 1)
	lives_changed.emit(lives[0], lives[1])
	jetman_died.emit(idx, lives[idx])
	if lives[0] <= 0 and lives[1] <= 0:
		is_game_over = true
		playing = false
		game_over_reached.emit(0)
	elif lives[idx] > 0:
		_respawn_timers_coop[idx] = 50


func _add_score_for(idx: int, pts: int) -> void:
	scores[idx] += pts
	if scores[idx] > hi_score:
		hi_score = scores[idx]
	if powerups_enabled and scores[idx] >= _next_bonus_score[idx]:
		lives[idx] += 1
		_next_bonus_score[idx] += 10000
		lives_changed.emit(lives[0], lives[1])
		bonus_life_awarded.emit(idx)
	score_changed.emit(scores[0], scores[1], hi_score)


func _handle_turn_or_respawn() -> void:
	if lives[active_player] <= 0:
		if not mode_2p or lives[1 - active_player] <= 0:
			is_game_over = true
			playing = false
			game_over_reached.emit(active_player)
			return
		_swap_player()
	elif mode_2p and lives[1 - active_player] > 0:
		_swap_player()

	jetman.reset()
	lasers.reset()
	aliens.reset()


func _swap_player() -> void:
	var current_snap := rocket.snapshot()
	rocket.restore(_inactive_rocket_snap)
	_inactive_rocket_snap = current_snap
	active_player = 1 - active_player
	turn_switched.emit(active_player)


func _step_powerup() -> void:
	if not powerup.active:
		_powerup_timer -= 1
		if _powerup_timer <= 0:
			powerup.active = true
			powerup.kind = PowerUpKind.LASER_OVERCHARGE if (rng.next_byte() & 1) == 0 else PowerUpKind.EMP_BOMB
			powerup.x = JetpacConstants.DROP_COLUMNS[rng.next_byte() & 0x0F]
			powerup.y = JetpacConstants.FUEL_SPAWN_Y
			powerup_spawned.emit(powerup.kind)
		return

	var coll := JetpacConstants.plat_collide(powerup.x, powerup.y, 18)
	if (coll & JetpacConstants.COLL_ANY) == 0:
		powerup.y = mini(powerup.y + 1, JetpacConstants.JETMAN_Y_MAX)

	if jetman.alive and JetpacConstants.boxes_overlap(jetman.x, jetman.y - 16, 16, 28, powerup.x, powerup.y - 10, 14, 14):
		var kind := powerup.kind
		powerup.active = false
		_powerup_timer = 300
		if kind == PowerUpKind.LASER_OVERCHARGE:
			overcharge_timer[active_player] = 400
		elif kind == PowerUpKind.EMP_BOMB:
			pocket_emp[active_player] = mini(pocket_emp[active_player] + 1, 1)
		powerup_collected.emit(kind)


func _add_score(pts: int) -> void:
	_add_score_for(active_player, pts)
