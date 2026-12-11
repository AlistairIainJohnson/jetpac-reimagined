class_name LaserSim
extends RefCounted
## Pure 50 Hz simulation of Jetman's quad-laser phaser ($5D08-$5D27, $6F70-$702C).

class Beam:
	var active: bool = false
	var y: int = 0
	var head_x: int = 0
	var tail_x: int = 0
	var erasers: Array[int] = [0, 0, 0]
	var length_rem: int = 0
	var colour_idx: int = 0
	var facing_left: bool = false
	var head_stopped: bool = false
	var age: int = 0

var beams: Array[Beam] = []


func _init() -> void:
	for i in range(4):
		beams.append(Beam.new())


func reset() -> void:
	for b in beams:
		b.active = false


func try_fire(frame_count: int, jetman: JetmanSim, rng: JetpacRng) -> int:
	if (frame_count & 3) != 0:
		return -1
	for i in range(4):
		if not beams[i].active:
			_init_beam(beams[i], jetman, rng)
			return i
	return -1


func _init_beam(b: Beam, jetman: JetmanSim, rng: JetpacRng) -> void:
	b.active = true
	b.facing_left = jetman.facing_left
	b.head_stopped = false
	b.age = 0
	b.y = jetman.y - 13

	var c: int = (jetman.x & 0xF8) | 0x05
	if jetman.facing_left:
		c = (c - 8) & 0xFF
	else:
		if (jetman.x & 0x07) != 0:
			c = (c + 8) & 0xFF
		c = (c + 16) & 0xFE

	b.head_x = c
	b.tail_x = c
	var masked := c & 0xFB
	b.erasers = [masked, masked, masked]

	var r1 := rng.next_byte()
	b.length_rem = (r1 & 0x38) | 0x84
	b.colour_idx = rng.next_byte() & 0x03


func step_all() -> void:
	for b in beams:
		if not b.active:
			continue
		b.age += 1
		var dir := -8 if b.facing_left else 8

		if not b.head_stopped:
			var next_hx := (b.head_x + dir) & 0xFF
			if b.y < 128 and _hits_platform(next_hx, b.y):
				b.head_stopped = true
			else:
				b.head_x = next_hx
				b.length_rem -= 8
				if (b.length_rem & 0xF8) == 0 or b.length_rem <= 0:
					b.head_stopped = true

		var caught := 0
		for e_idx in range(3):
			if (b.erasers[e_idx] & 0x04) == 0 and b.age >= (e_idx + 2) * 2:
				b.erasers[e_idx] = b.tail_x
			if (b.erasers[e_idx] & 0x04) != 0 or b.age >= (e_idx + 2) * 2:
				if ((b.erasers[e_idx] ^ b.head_x) & 0xF8) == 0:
					caught += 1
				else:
					b.erasers[e_idx] = (b.erasers[e_idx] + dir) & 0xFF

		if b.head_stopped and caught >= 3:
			b.active = false
		elif b.age > 45:
			b.active = false


func check_hit(target_x: int, target_y: int, target_w: int, target_h: int) -> bool:
	for b in beams:
		if not b.active:
			continue
		if b.y < target_y - target_h or b.y > target_y:
			continue
		var start_x := b.erasers[0] if b.age >= 4 else b.tail_x
		var steps := mini(b.age + 1, 20)
		var cur_x := start_x
		var dir := -8 if b.facing_left else 8
		for _s in range(steps):
			var dx := absi(cur_x - (target_x & 0xFF))
			if dx > 128:
				dx = 256 - dx
			if dx <= (target_w >> 1) + 4:
				b.head_stopped = true
				return true
			if ((cur_x ^ b.head_x) & 0xF8) == 0:
				break
			cur_x = (cur_x + dir) & 0xFF
	return false


func _hits_platform(lx: int, ly: int) -> bool:
	for plat in JetpacConstants.PLATFORMS:
		var py: int = plat["y"]
		if ly >= py and ly <= py + 4:
			var dx := absi(lx - int(plat["x"]))
			if dx > 128:
				dx = 256 - dx
			if dx < int(plat["width"]):
				return true
	return false
