shader_type spatial;
render_mode specular_schlick_ggx;

// 远景稻田去“反光玻璃板”着色器
// 以哑光草绿/黄绿/浅金三段熟度块面 + 柔和风纹噪声替换生硬反光水面，与近处稻浪自然衔接。
uniform vec3 color_lush : source_color = vec3(0.24, 0.38, 0.16);
uniform vec3 color_mid : source_color = vec3(0.36, 0.44, 0.18);
uniform vec3 color_gold : source_color = vec3(0.50, 0.46, 0.22);
uniform vec3 color_ridge : source_color = vec3(0.26, 0.22, 0.16);

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// 田块级熟度随机色差（~28m 网格）
	vec2 plot_id = floor(v_world_pos.xz / 28.0);
	float plot_var = hash21(plot_id);
	// 细腻风波与草丛颗粒
	float n_mid = value_noise(v_world_pos.xz * 0.09);
	float n_fine = value_noise(v_world_pos.xz * 0.45);
	float wave = sin(v_world_pos.x * 0.11 + v_world_pos.z * 0.07 - TIME * 1.15) * 0.5 + 0.5;

	vec3 base_c = mix(color_lush, color_mid, smoothstep(0.15, 0.65, plot_var));
	base_c = mix(base_c, color_gold, smoothstep(0.62, 0.96, plot_var) * 0.72);
	base_c *= mix(0.84, 1.10, n_mid * 0.55 + n_fine * 0.30 + wave * 0.15);

	// 田块边缘微弱土埂压暗
	vec2 cell_uv = fract(v_world_pos.xz / 28.0);
	float edge = min(min(cell_uv.x, 1.0 - cell_uv.x), min(cell_uv.y, 1.0 - cell_uv.y));
	float ridge_mask = 1.0 - smoothstep(0.0, 0.032, edge);
	base_c = mix(base_c, color_ridge, ridge_mask * 0.65);

	ALBEDO = base_c;
	ROUGHNESS = clamp(0.88 + n_fine * 0.08, 0.86, 0.98);
	METALLIC = 0.0;
	SPECULAR = 0.08;
}
