shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// 3A 东方宝匣光效着色器（支持 0=中空柔和升腾光幕 / 1=贴地流金回纹光阵 / 2=极细白金光芯）
// 关键 3A 技法：反向菲涅尔软轮廓 + 深度缓冲软接触 + 双层滚动 FBM 灵气流丝 + HDR 泛光核
uniform int u_mode = 0;
uniform vec4 u_core_color : source_color = vec4(1.0, 0.96, 0.84, 1.0);
uniform vec4 u_mid_color : source_color = vec4(1.0, 0.76, 0.28, 1.0);
uniform vec4 u_outer_color : source_color = vec4(0.86, 0.44, 0.08, 1.0);
uniform float u_intensity : hint_range(0.0, 5.0) = 1.55;
uniform float u_alpha : hint_range(0.0, 1.0) = 1.0;
uniform float u_scroll_speed : hint_range(0.0, 4.0) = 0.52;
uniform float u_depth_fade_dist : hint_range(0.05, 3.0) = 0.72;
uniform float u_burst : hint_range(0.0, 1.0) = 0.0;

uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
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
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(11.7, 7.3);
		a *= 0.5;
	}
	return v;
}

float compute_depth_fade(vec2 screen_uv, float frag_z, mat4 inv_proj, float fade_dist) {
	float raw_d = texture(depth_texture, screen_uv).r;
	vec4 scene_ndc = vec4(screen_uv * 2.0 - 1.0, raw_d, 1.0);
	vec4 scene_v = inv_proj * scene_ndc;
	float scene_z = -scene_v.z / max(abs(scene_v.w), 0.0001);
	vec4 frag_ndc = vec4(screen_uv * 2.0 - 1.0, frag_z, 1.0);
	vec4 frag_v = inv_proj * frag_ndc;
	float cur_z = -frag_v.z / max(abs(frag_v.w), 0.0001);
	return clamp((scene_z - cur_z) / max(fade_dist, 0.01), 0.0, 1.0);
}

void fragment() {
	if (u_mode == 1) {
		// 模式 1：贴地流金回纹光阵（脚下生辉，彻底不糊宝箱本体）
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		if (r > 1.0) {
			discard;
		}
		float ang = atan(p.y, p.x);
		// 中心镂空保留宝箱暗影层次，绕箱外沿一圈柔金光环
		float soft_bed = (1.0 - smoothstep(0.18, 0.96, r)) * smoothstep(0.10, 0.42, r) * 0.42;
		// 精致双层细环
		float ring_outer = exp(-pow((r - 0.84) / 0.028, 2.0)) * 0.95;
		float ring_inner = exp(-pow((r - 0.58) / 0.020, 2.0)) * 0.65;
		// 慢速旋转传统八卦/云雷装饰刻度
		float rot_ang = ang + TIME * 0.36;
		float ticks = smoothstep(0.55, 0.92, cos(rot_ang * 16.0)) * exp(-pow((r - 0.72) / 0.055, 2.0)) * 0.70;
		float counter_ticks = smoothstep(0.68, 0.95, cos((ang - TIME * 0.52) * 8.0)) * exp(-pow((r - 0.84) / 0.045, 2.0)) * 0.85;
		// 柔和流动金雾
		float swirl = fbm(vec2(ang * 2.5 + TIME * 0.25, r * 4.5 - TIME * 0.45));
		float radial_wisp = swirl * (1.0 - smoothstep(0.35, 0.98, r)) * smoothstep(0.18, 0.46, r) * 0.55;
		// 开箱瞬间向外扩散金波
		float burst_ring = exp(-pow((r - u_burst) / 0.06, 2.0)) * sin(u_burst * 3.14159) * 2.6;

		float pulse = 0.88 + 0.12 * sin(TIME * 3.2);
		float energy = (soft_bed + ring_outer + ring_inner + ticks + counter_ticks + radial_wisp) * pulse + burst_ring;
		vec3 col = mix(u_outer_color.rgb, u_mid_color.rgb, clamp(energy * 0.9, 0.0, 1.0));
		col = mix(col, u_core_color.rgb, clamp((energy - 0.85) * 0.9, 0.0, 1.0));
		float edge_mask = 1.0 - smoothstep(0.90, 1.0, r);
		ALBEDO = col * energy * u_intensity * edge_mask * u_alpha;
		ALPHA = clamp(energy * edge_mask * u_alpha, 0.0, 1.0);
	} else {
		// 模式 0（外层中空灵气幕）& 模式 2（极细白金光芯）
		// Godot CylinderMesh 默认 UV.y: 顶部=0 -> 底部=1，反转为 h: 底部=0 -> 顶部=1
		float h = 1.0 - UV.y;
		// 反向菲涅尔：两侧边缘柔和归零，告别塑料圆筒硬边！
		float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
		float edge_soft = pow(clamp(ndotv, 0.0, 1.0), u_mode == 2 ? 1.55 : 2.35);

		// 底部柔和起势（留出雕花宝箱下半身清晰不糊！）+ 顶部自然淡入天空
		float bottom_fade = smoothstep(0.0, u_mode == 2 ? 0.06 : 0.16, h);
		float top_fade = pow(clamp(1.0 - h, 0.0, 1.0), u_mode == 2 ? 1.75 : 2.15);

		// 双层竖向滚动丝缕噪点（营造空气感上升灵气丝）
		vec2 uv1 = vec2(UV.x * (u_mode == 2 ? 4.0 : 8.0), h * 2.4 - TIME * u_scroll_speed);
		vec2 uv2 = vec2(UV.x * (u_mode == 2 ? 7.0 : 14.0) + 0.37, h * 4.2 - TIME * (u_scroll_speed * 1.65));
		float n1 = fbm(uv1);
		float n2 = vnoise(uv2);
		float wisps = smoothstep(0.24, 0.84, n1 * 0.65 + n2 * 0.45);
		if (u_mode == 2) {
			wisps = mix(0.68, 1.15, wisps);
		}

		// 深度软接触，杜绝插地硬切线
		float dfade = compute_depth_fade(SCREEN_UV, FRAGCOORD.z, INV_PROJECTION_MATRIX, u_depth_fade_dist);

		float breath = 0.90 + 0.10 * sin(TIME * 2.8 + h * 4.0);
		float mask = edge_soft * bottom_fade * top_fade * wisps * dfade * breath * u_alpha;
		// 模式 0 在宝箱高度段自动减薄，确保龙纹雕花与 3D 提示字通透锐利
		if (u_mode == 0) {
			mask *= mix(0.45, 1.0, smoothstep(0.08, 0.24, h));
		}

		vec3 col = mix(u_outer_color.rgb, u_mid_color.rgb, clamp(wisps * 1.1, 0.0, 1.0));
		col = mix(col, u_core_color.rgb, clamp(pow(ndotv, 2.2) * (u_mode == 2 ? 0.95 : 0.45), 0.0, 1.0));
		// HDR > 1.3 触发 ACES 克制 Bloom
		float hdr_boost = u_mode == 2 ? (u_intensity * 2.0) : (u_intensity * 0.85);
		ALBEDO = col * mask * hdr_boost;
		ALPHA = clamp(mask, 0.0, 1.0);
	}
}
