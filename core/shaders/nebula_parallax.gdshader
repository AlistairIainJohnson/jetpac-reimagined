shader_type canvas_item;

uniform int tier = 0;
uniform float scroll_speed = 0.015;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * noise(p);
		p *= 2.05;
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 uv = UV;
	float t = TIME * scroll_speed;

	// Tier-specific planetary nebula colors
	vec3 bg_col = vec3(0.02, 0.02, 0.06);
	vec3 neb_a = vec3(0.10, 0.14, 0.38);
	vec3 neb_b = vec3(0.32, 0.08, 0.36);
	if (tier == 1) {
		neb_a = vec3(0.35, 0.08, 0.12);
		neb_b = vec3(0.18, 0.05, 0.28);
	} else if (tier == 2) {
		neb_a = vec3(0.30, 0.18, 0.05);
		neb_b = vec3(0.10, 0.22, 0.28);
	} else if (tier == 3) {
		neb_a = vec3(0.05, 0.26, 0.34);
		neb_b = vec3(0.26, 0.10, 0.40);
	}

	float n1 = fbm(uv * 3.0 + vec2(t, t * 0.3));
	float n2 = fbm(uv * 5.5 - vec2(t * 1.4, -t * 0.2));
	vec3 col = bg_col + neb_a * smoothstep(0.35, 0.85, n1) * 0.55 + neb_b * smoothstep(0.4, 0.9, n2) * 0.45;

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
