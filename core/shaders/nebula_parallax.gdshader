shader_type canvas_item;

uniform sampler2D nebula_noise : repeat_enable, filter_linear;
uniform vec3 neb_a = vec3(0.10, 0.14, 0.38);
uniform vec3 neb_b = vec3(0.32, 0.08, 0.36);
uniform float scroll_speed = 0.015;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;
	float t = TIME * scroll_speed;

	// Fast 2-tap tileable noise lookup replaces 32-tap procedural FBM
	float n1 = texture(nebula_noise, uv * 1.4 + vec2(t, t * 0.3)).r;
	float n2 = texture(nebula_noise, uv * 2.4 - vec2(t * 1.4, -t * 0.2)).r;
	vec3 col = vec3(0.02, 0.02, 0.06)
		+ neb_a * smoothstep(0.35, 0.85, n1) * 0.55
		+ neb_b * smoothstep(0.40, 0.90, n2) * 0.45;

	// Two parallax star layers
	vec2 suv1 = uv * vec2(110.0, 62.0) + vec2(t * 12.0, 0.0);
	vec2 sid1 = floor(suv1);
	vec2 sf1 = fract(suv1) - 0.5;
	if (hash21(sid1) > 0.965) {
		float d = length(sf1);
		float twinkle = 0.65 + 0.35 * sin(TIME * 3.0 + hash21(sid1 + 7.0) * 18.0);
		col += vec3(0.85, 0.92, 1.0) * smoothstep(0.28, 0.02, d) * twinkle;
	}

	vec2 suv2 = uv * vec2(65.0, 38.0) + vec2(t * 24.0, 0.0);
	vec2 sid2 = floor(suv2);
	vec2 sf2 = fract(suv2) - 0.5;
	if (hash21(sid2 + 31.0) > 0.982) {
		float d2 = length(sf2);
		col += vec3(1.0, 0.85, 0.7) * smoothstep(0.32, 0.02, d2) * 0.9;
	}

	COLOR = vec4(col, 1.0);
}
