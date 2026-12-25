shader_type spatial;
render_mode specular_schlick_ggx;

// 蕲水河谷地形宏观地貌 + 乡土草土微观 PBR 细节融合着色器
// 保留原地形 UV 宏观分区（河床/沙洲/田埂/远山绿意），叠加世界坐标草地泥土微观纹理与法线凹凸
uniform sampler2D macro_tex : source_color, filter_linear_mipmap;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_rough : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_uv_scale = 0.24;
uniform float detail_blend : hint_range(0.0, 1.0) = 0.56;
uniform float normal_depth : hint_range(0.0, 1.8) = 0.85;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 macro_col = texture(macro_tex, UV).rgb;
	vec2 w_uv = v_world_pos.xz * detail_uv_scale;
	vec3 det_col = texture(detail_albedo, w_uv).rgb;
	// 叠加二次低频平铺以彻底消除周期重复纹
	vec3 det_col_far = texture(detail_albedo, v_world_pos.xz * (detail_uv_scale * 0.23) + vec2(0.37, 0.71)).rgb;
	vec3 det_mix = mix(det_col, det_col_far, 0.35);

	// 河滩沙洲（y < -3.0 且偏黄）减弱草地细节叠色，保留金黄细沙质感
	float is_sand = smoothstep(-2.4, -3.5, v_world_pos.y) * smoothstep(0.45, 0.70, macro_col.r);
	// 随距离平滑衰减近景细节对比，防止远处闪烁
	float dist = length(v_world_pos.xz - CAMERA_POSITION_WORLD.xz);
	float near_fade = 1.0 - smoothstep(45.0, 210.0, dist);

	// 以柔和 Overlay/Multiply 方式注入自然泥草深浅肌理，压低过亮荧光绿
	vec3 natural_macro = macro_col * vec3(0.84, 0.80, 0.82);
	vec3 detailed = mix(natural_macro, natural_macro * (det_mix * 1.95), detail_blend * (1.0 - is_sand * 0.82));
	// 近处直接混入部分真实泥土草叶色彩
	detailed = mix(detailed, det_mix * 0.92, 0.32 * near_fade * (1.0 - is_sand * 0.9));

	ALBEDO = detailed;
	NORMAL_MAP = texture(detail_normal, w_uv).rgb;
	NORMAL_MAP_DEPTH = normal_depth * (0.28 + 0.72 * near_fade) * (1.0 - is_sand * 0.5);
	ROUGHNESS = clamp(mix(0.92, texture(detail_rough, w_uv).r, 0.55), 0.65, 0.98);
	METALLIC = 0.0;
	SPECULAR = 0.16;
}
