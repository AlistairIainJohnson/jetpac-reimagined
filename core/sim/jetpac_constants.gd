class_name JetpacConstants
extends RefCounted
## Canonical Z80 constants and collision helpers extracted from jetpac.skool.

const SCREEN_W: int = 256
const SCREEN_H: int = 192
const JETMAN_Y_MIN: int = 42
const JETMAN_Y_MAX: int = 192
const ALIEN_Y_MIN: int = 40

const BEGIN_DELAY_1P: int = 128
const BEGIN_DELAY_2P: int = 255
const STARTING_LIVES: int = 4
const FUEL_PODS_REQUIRED: int = 6

const JETMAN_SPAWN_X: int = 128
const JETMAN_SPAWN_Y: int = 183
const JETMAN_WIDTH: int = 18
const JETMAN_HEIGHT: int = 36

const MAX_WALK_VX: int = 32
const MAX_FLY_VX: int = 64
const MAX_VY: int = 63

const ROCKET_BASE_X: int = 168
const ROCKET_BASE_Y: int = 183
const ROCKET_MID_X: int = 128
const ROCKET_MID_Y: int = 95
const ROCKET_TOP_X: int = 48
const ROCKET_TOP_Y: int = 71
const FUEL_SPAWN_Y: int = 32

## Platform definitions from $6003: {id, x, y, width}
const PLATFORMS: Array[Dictionary] = [
	{"id": "middle", "x": 128, "y": 96, "width": 27},
	{"id": "ground", "x": 120, "y": 184, "width": 136},
	{"id": "left",   "x": 48,  "y": 72, "width": 35},
	{"id": "right",  "x": 208, "y": 48, "width": 35},
]

const DROP_COLUMNS: Array[int] = [
	8, 32, 40, 48, 56, 64, 88, 96, 120, 128, 136, 192, 224, 8, 88, 96
]

const LASER_COLOURS: Array[Color] = [
	Color(1.0, 1.0, 1.0, 1.0),   # $47 bright white
	Color(1.0, 0.25, 1.0, 1.0),  # $43 bright magenta
	Color(1.0, 0.25, 1.0, 1.0),  # $43 bright magenta
	Color(0.25, 1.0, 1.0, 1.0),  # $45 bright cyan
]

const ROCKET_TIER_NAMES: Array[String] = [
	"U1 Apollo",
	"U2 Space Shuttle",
	"U3 Cargo Transport",
	"U4 Starliner",
]

## Eight alien waves cycling every 8 levels ($690E & $70C2).
const ALIEN_SPECIES: Array[Dictionary] = [
	{"id": "meteor",       "name": "Meteor",       "points": 25},
	{"id": "squidgy",      "name": "Squidgy",      "points": 80},
	{"id": "sphere",       "name": "Sphere",       "points": 40},
	{"id": "jet_fighter",  "name": "Jet Fighter",  "points": 55},
	{"id": "ufo",          "name": "UFO",          "points": 50},
	{"id": "crossed_ship", "name": "Crossed Ship", "points": 60},
	{"id": "spacecraft",   "name": "Spacecraft",   "points": 25},
	{"id": "frog",         "name": "Frog",         "points": 50},
]

const SCORE_MODULE_OR_FUEL: int = 100
const SCORE_TREASURE: int = 250

## Collision bitflags matching Z80 $75E8 (register E).
const COLL_ANY: int = 0x04
const COLL_EDGE: int = 0x08
const COLL_BOTTOM: int = 0x10
const COLL_PLAT_LEFT: int = 0x40
const COLL_TOP: int = 0x80


static func plat_collide(actor_x: int, actor_y: int, actor_height: int) -> int:
	## Replicates $75E8 PlatformCollisionCheckAll in 256x192 space.
	var ax := actor_x & 0xFF
	for plat in PLATFORMS:
		var e: int = 0
		var px: int = plat["x"]
		var py: int = plat["y"]
		var pw: int = plat["width"]

		var dx: int = (px - ax)
		if dx > 127:
			dx -= 256
		elif dx < -128:
			dx += 256

		if dx < 0:
			dx = -dx
			e |= COLL_PLAT_LEFT

		if dx >= pw:
			continue

		if dx + 18 >= pw:
			e |= COLL_EDGE

		var dy: int = actor_y - py + 2
		if dy < 0:
			continue

		if dy < 2:
			e |= COLL_TOP | COLL_ANY
			return e
		if dy < actor_height:
			e |= COLL_BOTTOM | COLL_ANY
			return e
		if dy - 2 < actor_height:
			e |= COLL_BOTTOM | COLL_ANY
			return e

	return 0


static func boxes_overlap(ax: int, ay: int, aw: int, ah: int, bx: int, by: int, bw: int, bh: int) -> bool:
	## Axis-aligned overlap in 256x192 space with horizontal wraparound.
	var dx := absi((ax & 0xFF) - (bx & 0xFF))
	if dx > 128:
		dx = 256 - dx
	var max_w := (aw + bw) >> 1
	if dx >= max_w:
		return false
	return ay < by + bh and ay + ah > by


static func capsule_circle_overlap(cap_x: float, cap_y0: float, cap_y1: float, cap_r: float, cir_x: float, cir_y: float, cir_r: float) -> bool:
	## Tight rounded capsule-vs-circle overlap in 256x192 space (no square corners).
	var dx := absf(fposmod(cap_x, 256.0) - fposmod(cir_x, 256.0))
	if dx > 128.0:
		dx = 256.0 - dx
	var closest_y := clampf(cir_y, minf(cap_y0, cap_y1), maxf(cap_y0, cap_y1))
	var dy := cir_y - closest_y
	var r_sum := cap_r + cir_r
	return (dx * dx + dy * dy) < (r_sum * r_sum)
