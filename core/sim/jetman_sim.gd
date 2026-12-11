class_name JetmanSim
extends RefCounted
## Pure 50 Hz simulation of Jetman physics ($5D00-$5D07, $744C, $757F).

var active: bool = true
var alive: bool = true
var x: int = JetpacConstants.JETMAN_SPAWN_X
var y: int = JetpacConstants.JETMAN_SPAWN_Y
var fx: float = float(JetpacConstants.JETMAN_SPAWN_X)
var fy: float = float(JetpacConstants.JETMAN_SPAWN_Y)
var prev_fx: float = float(JetpacConstants.JETMAN_SPAWN_X)
var prev_fy: float = float(JetpacConstants.JETMAN_SPAWN_Y)
var vx: int = 0
var vy: int = 0
var facing_left: bool = false
var flying: bool = false
var walking: bool = false
var walk_frame: int = 0
var thrusting: bool = false
var grounded: bool = true
var zero_g_drift: bool = false

var _sub_x: int = 0
var _sub_y: int = 0


func reset() -> void:
	active = true
	alive = true
	x = JetpacConstants.JETMAN_SPAWN_X
	y = JetpacConstants.JETMAN_SPAWN_Y
	fx = float(x)
	fy = float(y)
	prev_fx = fx
	prev_fy = fy
	vx = 0
	vy = 0
	facing_left = false
	flying = false
	walking = false
	walk_frame = 0
	thrusting = false
	grounded = true
	_sub_x = 0
	_sub_y = 0


func step(in_left: bool, in_right: bool, in_up: bool) -> void:
	prev_fx = fx
	prev_fy = fy
	if not active or not alive:
		return

	thrusting = in_up

	if in_left and not in_right:
		facing_left = true
		var max_vx := JetpacConstants.MAX_FLY_VX if flying else JetpacConstants.MAX_WALK_VX
		vx = maxi(vx - 6, -max_vx)
		walking = grounded
	elif in_right and not in_left:
		facing_left = false
		var max_vx := JetpacConstants.MAX_FLY_VX if flying else JetpacConstants.MAX_WALK_VX
		vx = mini(vx + 6, max_vx)
		walking = grounded
	else:
		walking = false
		if grounded:
			vx = int(vx * 0.65)
			if absi(vx) < 2:
				vx = 0
		else:
			if vx > 0:
				vx = maxi(0, vx - 1)
			elif vx < 0:
				vx = mini(0, vx + 1)

	if in_up:
		grounded = false
		flying = true
		vy = maxi(vy - 4, -JetpacConstants.MAX_VY)
	else:
		if not grounded:
			vy = mini(vy + (1 if zero_g_drift else 3), JetpacConstants.MAX_VY)

	_sub_x += vx * 8
	var step_x := int(_sub_x / 256.0)
	_sub_x -= step_x * 256
	var next_x := (x + step_x) & 0xFF

	# Block horizontal entry into the side of a platform when vertically overlapping it
	var coll_x := JetpacConstants.plat_collide(next_x, y, JetpacConstants.JETMAN_HEIGHT)
	if (coll_x & JetpacConstants.COLL_BOTTOM) != 0:
		next_x = x
		vx = 0
		_sub_x = 0
	x = next_x

	_sub_y += vy * 8
	var step_y := int(_sub_y / 256.0)
	_sub_y -= step_y * 256
	var next_y := y + step_y

	if next_y < JetpacConstants.JETMAN_Y_MIN:
		next_y = JetpacConstants.JETMAN_Y_MIN
		vy = 0
	elif next_y > JetpacConstants.JETMAN_Y_MAX:
		next_y = JetpacConstants.JETMAN_Y_MAX
		vy = 0

	var coll := JetpacConstants.plat_collide(x, next_y, JetpacConstants.JETMAN_HEIGHT)
	if (coll & JetpacConstants.COLL_TOP) != 0 and vy >= 0:
		for plat in JetpacConstants.PLATFORMS:
			var dx := absi(x - int(plat["x"]))
			if dx > 128:
				dx = 256 - dx
			if dx < int(plat["width"]) and absi(next_y - (int(plat["y"]) - 1)) <= 3:
				next_y = int(plat["y"]) - 1
				break
		vy = 0
		grounded = true
		flying = false
	elif (coll & JetpacConstants.COLL_BOTTOM) != 0 and vy < 0:
		vy = 0
		next_y = y
	else:
		if grounded:
			var support := JetpacConstants.plat_collide(x, next_y, JetpacConstants.JETMAN_HEIGHT)
			if (support & JetpacConstants.COLL_TOP) == 0:
				grounded = false
				flying = true

	y = next_y
	fx = fposmod(float(x) + (_sub_x / 256.0), 256.0)
	fy = float(y) + (_sub_y / 256.0)
	if grounded:
		fy = float(y)
	if grounded and absi(vx) > 1:
		walk_frame = (walk_frame + 1) & 15
	else:
		walk_frame = 0
