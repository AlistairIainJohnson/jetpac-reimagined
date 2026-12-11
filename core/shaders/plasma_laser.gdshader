shader_type canvas_item;

uniform vec4 beam_color : source_color = vec4(0.25, 1.0, 1.0, 1.0);

void fragment() {
	float center_dist = abs(UV.y - 0.5) * 2.0;
	float core = smoothstep(0.55, 0.0, center_dist);
	float pulse = 0.75 + 0.25 * sin(UV.x * 48.0 - TIME * 40.0);
	float seg = step(0.18, fract(UV.x * 10.0 - TIME * 4.0));
	float alpha = core * pulse * (0.45 + 0.55 * seg);
	vec3 col = mix(beam_color.rgb, vec3(1.0), core * 0.65);
	COLOR = vec4(col, alpha);
}
