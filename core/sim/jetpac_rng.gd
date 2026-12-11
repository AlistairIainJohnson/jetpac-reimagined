class_name JetpacRng
extends RefCounted
## 16-bit xorshift PRNG matching jetpac-sms / Z80 period-65535 sequence.

var _seed: int = 0x2545
var value: int = 0


func reset(initial_seed: int = 0x2545) -> void:
	_seed = initial_seed & 0xFFFF
	if _seed == 0:
		_seed = 0x2545
	value = 0


func next_byte() -> int:
	var x: int = _seed
	x = (x ^ ((x << 7) & 0xFFFF)) & 0xFFFF
	x = (x ^ (x >> 9)) & 0xFFFF
	x = (x ^ ((x << 8) & 0xFFFF)) & 0xFFFF
	_seed = x
	value = x & 0xFF
	return value
