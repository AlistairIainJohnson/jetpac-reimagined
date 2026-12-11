class_name RocketSim
extends RefCounted
## Pure 50 Hz simulation of rocket assembly, fueling, launch/landing, and treasures ($5D30-$5D47).

enum RocketState { PAD = 9, TAKEOFF = 10, LANDING = 11 }
enum DropState { UNUSED = 0, NEW = 1, CARRIED = 2, FALLING = 5, DROPPED = 7 }

class ItemSlot:
	var active: bool = false
	var is_module: bool = false
	var module_index: int = 0 # 1 = middle, 2 = top, 3 = fuel
	var x: int = 0
	var y: int = 0
	var prev_x: int = 0
	var prev_y: int = 0
	var drop_state: int = DropState.UNUSED
	var carrier_idx: int = 0

class TreasureSlot:
	var active: bool = false
	var kind: int = 0 # 0..4 (Gold bar, chemicals, diamond, etc.)
	var x: int = 0
	var y: int = 0
	var prev_x: int = 0
	var prev_y: int = 0

var state: int = RocketState.PAD
var x: int = JetpacConstants.ROCKET_BASE_X
var y: int = JetpacConstants.ROCKET_BASE_Y
var prev_y: int = JetpacConstants.ROCKET_BASE_Y
var modules_attached: int = 1
var fuel_pods: int = 0
var tier: int = 0
var crash_landing: bool = false

var module_or_fuel: ItemSlot = ItemSlot.new()
var top_module_pending: ItemSlot = ItemSlot.new()
var treasure: TreasureSlot = TreasureSlot.new()
var _treasure_timer: int = 180
var fuel_beacon_ticks: int = 0
var _pending_fuel_x: int = 0


func setup_level(level: int, rng: JetpacRng, from_launch: bool = false) -> void:
	state = RocketState.PAD
	x = JetpacConstants.ROCKET_BASE_X
	y = JetpacConstants.ROCKET_BASE_Y
	prev_y = y
	tier = (level >> 2) & 0x03
	fuel_pods = 0
	crash_landing = false
	_treasure_timer = 150 + (rng.next_byte() & 0x7F)
	treasure.active = false

	if (level & 0x03) == 0:
		if from_launch:
			# Descend intact and crash-break into 3 pieces on touchdown
			crash_landing = true
			modules_attached = 3
			module_or_fuel.active = false
			top_module_pending.active = false
		else:
			_spawn_assembly_pieces()
	else:
		modules_attached = 3
		top_module_pending.active = false
		spawn_fuel_pod(rng)


func _spawn_assembly_pieces() -> void:
	modules_attached = 1
	module_or_fuel.active = true
	module_or_fuel.is_module = true
	module_or_fuel.module_index = 1
	module_or_fuel.x = JetpacConstants.ROCKET_MID_X
	module_or_fuel.y = JetpacConstants.ROCKET_MID_Y
	module_or_fuel.prev_x = module_or_fuel.x
	module_or_fuel.prev_y = module_or_fuel.y
	module_or_fuel.drop_state = DropState.NEW

	top_module_pending.active = true
	top_module_pending.is_module = true
	top_module_pending.module_index = 2
	top_module_pending.x = JetpacConstants.ROCKET_TOP_X
	top_module_pending.y = JetpacConstants.ROCKET_TOP_Y
	top_module_pending.prev_x = top_module_pending.x
	top_module_pending.prev_y = top_module_pending.y
	top_module_pending.drop_state = DropState.NEW


func spawn_fuel_pod(rng: JetpacRng, use_beacon: bool = false) -> void:
	if fuel_pods >= JetpacConstants.FUEL_PODS_REQUIRED:
		module_or_fuel.active = false
		fuel_beacon_ticks = 0
		return
	var col_idx := rng.next_byte() & 0x0F
	var fx := JetpacConstants.DROP_COLUMNS[col_idx]
	if use_beacon:
		_pending_fuel_x = fx
		fuel_beacon_ticks = 30 # 0.6s holographic drop-beacon warning
		module_or_fuel.active = false
		return
	_activate_fuel_pod(fx)


func _activate_fuel_pod(fx: int) -> void:
	module_or_fuel.active = true
	module_or_fuel.is_module = false
	module_or_fuel.module_index = 3
	module_or_fuel.x = fx
	module_or_fuel.y = JetpacConstants.FUEL_SPAWN_Y
	module_or_fuel.prev_x = fx
	module_or_fuel.prev_y = JetpacConstants.FUEL_SPAWN_Y
	module_or_fuel.drop_state = DropState.NEW


func step(jetman: JetmanSim, rng: JetpacRng, jetman_p2: JetmanSim = null, use_enhanced: bool = false, p1_drop: bool = false, p2_drop: bool = false) -> Dictionary:
	prev_y = y
	module_or_fuel.prev_x = module_or_fuel.x
	module_or_fuel.prev_y = module_or_fuel.y
	## Returns event flags dict for GameSession to emit signals & add score.
	var events := {
		"picked_up": false,
		"midair_catch": false,
		"picker_idx": 0,
		"module_attached": false,
		"fuel_attached": false,
		"treasure_collected": false,
		"treasure_picker": 0,
		"launched": false,
		"landed": false,
		"crashed": false,
	}

	if fuel_beacon_ticks > 0:
		fuel_beacon_ticks -= 1
		if fuel_beacon_ticks == 0:
			_activate_fuel_pod(_pending_fuel_x)

	if state == RocketState.TAKEOFF:
		y -= 1
		if y < JetpacConstants.ALIEN_Y_MIN:
			state = RocketState.LANDING
			fuel_pods = 0
			events["launched"] = true
		return events

	if state == RocketState.LANDING:
		y += 2 if crash_landing else 1
		if y >= JetpacConstants.ROCKET_BASE_Y:
			y = JetpacConstants.ROCKET_BASE_Y
			state = RocketState.PAD
			if crash_landing:
				crash_landing = false
				_spawn_assembly_pieces()
				events["crashed"] = true
			events["landed"] = true
		return events

	# Rocket on pad: check if fully fueled and either Jetman boards it
	var board_p1 := jetman.alive and JetpacConstants.boxes_overlap(jetman.x, jetman.y - 18, 16, 32, x, y - 24, 16, 48)
	var board_p2 := jetman_p2 != null and jetman_p2.active and jetman_p2.alive and JetpacConstants.boxes_overlap(jetman_p2.x, jetman_p2.y - 18, 16, 32, x, y - 24, 16, 48)
	if fuel_pods >= JetpacConstants.FUEL_PODS_REQUIRED and (board_p1 or board_p2):
		state = RocketState.TAKEOFF
		jetman.active = false
		if jetman_p2 != null:
			jetman_p2.active = false
		return events

	# Step active module/fuel item (prioritize middle module before top module)
	var active_item := module_or_fuel
	if not active_item.active and top_module_pending.active:
		module_or_fuel.active = top_module_pending.active
		module_or_fuel.is_module = top_module_pending.is_module
		module_or_fuel.module_index = top_module_pending.module_index
		module_or_fuel.x = top_module_pending.x
		module_or_fuel.y = top_module_pending.y
		module_or_fuel.drop_state = top_module_pending.drop_state
		top_module_pending.active = false

	if active_item.active:
		_step_item(active_item, jetman, rng, events, jetman_p2, use_enhanced, p1_drop, p2_drop)

	# Step collectible treasure
	if not treasure.active:
		_treasure_timer -= 1
		if _treasure_timer <= 0:
			treasure.active = true
			treasure.kind = rng.next_byte() % 5
			treasure.x = JetpacConstants.DROP_COLUMNS[rng.next_byte() & 0x0F]
			treasure.y = JetpacConstants.FUEL_SPAWN_Y
	else:
		var tcoll := JetpacConstants.plat_collide(treasure.x, treasure.y, 24)
		if (tcoll & JetpacConstants.COLL_ANY) == 0:
			treasure.y = mini(treasure.y + 2, JetpacConstants.JETMAN_Y_MAX)
		if jetman.alive and JetpacConstants.boxes_overlap(jetman.x, jetman.y - 16, 16, 28, treasure.x, treasure.y - 12, 16, 16):
			treasure.active = false
			_treasure_timer = 180 + (rng.next_byte() & 0x7F)
			events["treasure_collected"] = true
			events["treasure_picker"] = 0
		elif jetman_p2 != null and jetman_p2.active and jetman_p2.alive and JetpacConstants.boxes_overlap(jetman_p2.x, jetman_p2.y - 16, 16, 28, treasure.x, treasure.y - 12, 16, 16):
			treasure.active = false
			_treasure_timer = 180 + (rng.next_byte() & 0x7F)
			events["treasure_collected"] = true
			events["treasure_picker"] = 1

	return events


func _step_item(item: ItemSlot, jetman: JetmanSim, rng: JetpacRng, events: Dictionary, jetman_p2: JetmanSim = null, use_enhanced: bool = false, p1_drop: bool = false, p2_drop: bool = false) -> void:
	if item.drop_state == DropState.CARRIED:
		var carrier := jetman_p2 if (item.carrier_idx == 1 and jetman_p2 != null) else jetman
		if not carrier.alive:
			item.drop_state = DropState.NEW
			return
		item.x = carrier.x
		item.y = carrier.y
		var want_drop := (p2_drop if item.carrier_idx == 1 else p1_drop) and use_enhanced
		var dx := absi(item.x - x)
		if dx > 128:
			dx = 256 - dx
		if dx < 12 or want_drop:
			if dx < 12:
				item.x = x
			item.drop_state = DropState.FALLING
		return

	if item.drop_state == DropState.FALLING:
		item.y += 2
		var dx_r := absi(item.x - x)
		if dx_r > 128:
			dx_r = 256 - dx_r
		if dx_r < 12:
			var target_y := y - (modules_attached * 16 if item.is_module else 0)
			if item.y >= target_y or item.y >= y:
				item.active = false
				item.drop_state = DropState.UNUSED
				if item.is_module:
					modules_attached += 1
					events["module_attached"] = true
					if modules_attached >= 3 and not top_module_pending.active:
						spawn_fuel_pod(rng, use_enhanced)
				else:
					fuel_pods += 1
					events["fuel_attached"] = true
					if fuel_pods < JetpacConstants.FUEL_PODS_REQUIRED:
						spawn_fuel_pod(rng, use_enhanced)
		else:
			var fcoll := JetpacConstants.plat_collide(item.x, item.y, 24)
			if (fcoll & JetpacConstants.COLL_ANY) != 0 or item.y >= JetpacConstants.JETMAN_Y_MAX:
				item.drop_state = DropState.NEW
		return

	# NEW: fall until resting on platform
	var coll := JetpacConstants.plat_collide(item.x, item.y, 24)
	var resting := (coll & JetpacConstants.COLL_ANY) != 0
	if not resting:
		item.y = mini(item.y + 2, JetpacConstants.JETMAN_Y_MAX)

	if jetman.alive and JetpacConstants.boxes_overlap(jetman.x, jetman.y - 16, 16, 28, item.x, item.y - 12, 16, 16):
		item.drop_state = DropState.CARRIED
		item.carrier_idx = 0
		events["picked_up"] = true
		events["midair_catch"] = use_enhanced and (not item.is_module) and (not resting)
		events["picker_idx"] = 0
	elif jetman_p2 != null and jetman_p2.active and jetman_p2.alive and JetpacConstants.boxes_overlap(jetman_p2.x, jetman_p2.y - 16, 16, 28, item.x, item.y - 12, 16, 16):
		item.drop_state = DropState.CARRIED
		item.carrier_idx = 1
		events["picked_up"] = true
		events["midair_catch"] = use_enhanced and (not item.is_module) and (not resting)
		events["picker_idx"] = 1


func snapshot() -> Dictionary:
	return {
		"state": state,
		"x": x,
		"y": y,
		"modules_attached": modules_attached,
		"fuel_pods": fuel_pods,
		"tier": tier,
		"item_active": module_or_fuel.active,
		"item_is_module": module_or_fuel.is_module,
		"item_index": module_or_fuel.module_index,
		"item_x": module_or_fuel.x,
		"item_y": module_or_fuel.y,
		"item_drop": module_or_fuel.drop_state,
		"top_active": top_module_pending.active,
		"top_x": top_module_pending.x,
		"top_y": top_module_pending.y,
	}


func restore(snap: Dictionary) -> void:
	state = snap.get("state", RocketState.PAD)
	x = snap.get("x", JetpacConstants.ROCKET_BASE_X)
	y = snap.get("y", JetpacConstants.ROCKET_BASE_Y)
	modules_attached = snap.get("modules_attached", 1)
	fuel_pods = snap.get("fuel_pods", 0)
	tier = snap.get("tier", 0)
	module_or_fuel.active = snap.get("item_active", false)
	module_or_fuel.is_module = snap.get("item_is_module", false)
	module_or_fuel.module_index = snap.get("item_index", 0)
	module_or_fuel.x = snap.get("item_x", 0)
	module_or_fuel.y = snap.get("item_y", 0)
	module_or_fuel.drop_state = snap.get("item_drop", DropState.UNUSED)
	top_module_pending.active = snap.get("top_active", false)
	top_module_pending.x = snap.get("top_x", 0)
	top_module_pending.y = snap.get("top_y", 0)
	treasure.active = false
