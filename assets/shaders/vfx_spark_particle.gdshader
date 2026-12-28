shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// 柔和菱形星尘 / 拉丝火星粒子着色器（彻底告别方块贴片！）
uniform float u_hdr_boost : hint_range(0.5, 6.0) = 2.6;
uniform int u_spark_style = 0; // 0 = 宝箱柔和菱形星光, 1 = Boss 飞溅拉丝火星

void vertex() {
	// 始终朝向摄像机（兼容 GPUParticles3D 缩放）
	mat4 m = MODELVIEW_MATRIX;
	float sx = length(vec3(MODEL_MATRIX[0].x, MODEL_MATRIX[0].y, MODEL_MATRIX[0].z));
	float sy = length(vec3(MODEL_MATRIX[1].x, MODEL_MATRIX[1].y, MODEL_MATRIX[1].z));
	m[0] = vec4(sx, 0.0, 0.0, 0.0);
	m[1] = vec4(0.0, sy, 0.0, 0.0);
	m[2] = vec4(0.0, 0.0, sx, 0.0);
	MODELVIEW_MATRIX = m;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float glow = 0.0;
	if (u_spark_style == 0) {
		// 柔和菱形十字星芒 + 圆心柔辉（宝箱上升金尘）
		float r = length(p);
		float core = exp(-r * r * 6.5);
		float star = exp(-abs(p.x) * 8.0 - abs(p.y) * 2.6) * 0.65
			+ exp(-abs(p.y) * 8.0 - abs(p.x) * 2.6) * 0.45;
		glow = clamp(core + star, 0.0, 1.4) * (1.0 - smoothstep(0.72, 1.0, r));
	} else {
		// 锐利细长拉丝火星（中间炽热、两头尖细消隐）
		vec2 sp = vec2(p.x * 2.4, p.y * 1.15);
		float d = length(sp);
		float streak = exp(-d * d * 5.2);
		float tip = 1.0 - smoothstep(0.75, 1.0, abs(p.y));
		glow = streak * tip;
	}
	if (glow < 0.02) {
		discard;
	}
	ALBEDO = COLOR.rgb * glow * u_hdr_boost;
	ALPHA = clamp(COLOR.a * glow, 0.0, 1.0);
}
