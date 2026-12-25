shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha, specular_schlick_ggx;

// 田六村夏日风吹稻浪着色器（世界空间行进风波 + 稻穗起伏 + 金绿层次变色）
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform float alpha_scissor : hint_range(0.1, 0.9) = 0.36;
uniform float wave_strength : hint_range(0.0, 0.6) = 0.22;
uniform float wave_speed : hint_range(0.5, 4.0) = 2.05;
uniform vec3 tint_lush : source_color = vec3(0.92, 1.02, 0.84);
uniform vec3 tint_golden : source_color = vec3(1.08, 1.02, 0.72);

varying float v_wave_crest;
varying float v_height_t;

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_height_t = clamp(VERTEX.y / 0.98, 0.0, 1.0);
	float bend_mask = v_height_t * v_height_t;

	// 行进风阵波纹扫过稻田
	float w1 = sin(world_pos.x * 0.13 + world_pos.z * 0.09 - TIME * wave_speed);
	float w2 = sin(world_pos.x * 0.29 - world_pos.z * 0.21 - TIME * (wave_speed * 1.38));
	float gust = w1 * 0.68 + w2 * 0.32;
	v_wave_crest = gust * 0.5 + 0.5;

	VERTEX.x += gust * wave_strength * bend_mask;
	VERTEX.z += gust * wave_strength * 0.52 * bend_mask;
	VERTEX.y -= abs(gust) * 0.07 * bend_mask;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	if (tex.a < alpha_scissor) {
		discard;
	}
	vec3 field_tint = mix(tint_lush, tint_golden, v_wave_crest * 0.52 + v_height_t * 0.28);
	// 根部压暗产生自然环境遮蔽，穗尖受光更透亮
	float ao = mix(0.64, 1.08, v_height_t);
	ALBEDO = tex.rgb * field_tint * ao;
	ROUGHNESS = 0.78;
	METALLIC = 0.0;
	SPECULAR = 0.20;
	BACKLIGHT = vec3(0.28, 0.38, 0.12) * v_height_t;
}
