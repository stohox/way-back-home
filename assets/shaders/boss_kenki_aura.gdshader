shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded;

// 3A「墨金赤焰」霸王战气轮廓光叠加层（完整保留底层 4K 龙鳞金甲与脸谱质感）
// 一阶段：克制暗金边缘战气；二阶段：赤焰沸腾动态噪点脉动；破绽眩晕：璀璨明金提示
uniform vec4 u_rim_color : source_color = vec4(1.0, 0.62, 0.16, 1.0);
uniform vec4 u_phase2_color : source_color = vec4(1.0, 0.24, 0.08, 1.0);
uniform vec4 u_stun_color : source_color = vec4(1.0, 0.90, 0.42, 1.0);
uniform float u_rim_power : hint_range(1.0, 6.0) = 3.8;
uniform float u_rim_intensity : hint_range(0.0, 4.0) = 0.68;
uniform float u_hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform float u_phase2 : hint_range(0.0, 1.0) = 0.0;
uniform float u_stun : hint_range(0.0, 1.0) = 0.0;
uniform float u_dissolve : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 19.19);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void fragment() {
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, u_rim_power);

	// 向上升腾的炽焰噪点纹理，使二阶段战气具备流动燃烧感而非死板单色边
	float flame_n = vnoise(vec2(UV.x * 8.0, UV.y * 8.0 - TIME * (2.6 + u_phase2 * 2.8)));
	float pulse = 0.86 + 0.14 * sin(TIME * (4.2 + u_phase2 * 5.0));

	vec3 base_rim = mix(u_rim_color.rgb, u_phase2_color.rgb, u_phase2 * (0.45 + 0.55 * flame_n));
	vec3 rim_col = mix(base_rim, u_stun_color.rgb, u_stun);
	float rim_str = u_rim_intensity * (1.0 + u_phase2 * 1.15) * mix(0.75, 1.35, flame_n) * pulse;

	// 受击瞬间 0.08s 白金受击反馈 + 消散期间金红焚烬余辉
	vec3 glow = rim_col * fresnel * rim_str
		+ vec3(1.0, 0.94, 0.78) * u_hit_flash * 1.85
		+ u_phase2_color.rgb * u_phase2 * fresnel * 0.45 * flame_n;

	float dissolve_burn = smoothstep(0.05, 0.45, u_dissolve) * (1.0 - smoothstep(0.75, 1.0, u_dissolve));
	glow += vec3(1.4, 0.55, 0.12) * dissolve_burn * smoothstep(0.35, 0.85, flame_n);
	glow *= (1.0 - clamp(u_dissolve, 0.0, 1.0));

	ALBEDO = glow;
	ALPHA = clamp(length(glow) * 0.85, 0.0, 1.0);
}
