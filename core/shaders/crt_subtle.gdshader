shader_type canvas_item;

uniform bool enabled = false;
uniform float scanline_strength = 0.14;
uniform float vignette_strength = 0.22;

void fragment() {
	if (!enabled) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		float scan = sin(UV.y * 720.0 * 3.14159) * 0.5 + 0.5;
		float line_alpha = scan * scanline_strength;
		vec2 d = UV - vec2(0.5);
		float vig = dot(d, d) * vignette_strength * 2.5;
		COLOR = vec4(0.0, 0.0, 0.05, clamp(line_alpha + vig, 0.0, 0.45));
	}
}
