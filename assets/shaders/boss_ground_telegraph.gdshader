shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// 3A「墨金赤焰」贴地技能法阵 & 擂台嵌金境界环着色器
// 采用 blend_mix 暗墨衬底 + HDR 赤金高亮核（保证 2008 强日照下同样锐利震撼，告别泛白发糊！）
// u_mode:
//   0 = 蓄力圆形云雷预警阵（外圈墨金云纹 + 内圈赤焰收缩波）
//   1 = 二阶段「裂地墨金重砸阵」（Voronoi 熔岩裂纹 + 旋转符文环 + 满蓄力白热爆闪）
//   2 = 36m 擂台外圈青石嵌金脉动环（替代塑料圆管）
//   3 = 重砸后残留 2.5s 渐隐地面焦裂灼痕
uniform vec4 u_color : source_color = vec4(1.0, 0.64, 0.16, 1.0);
uniform vec4 u_danger_color : source_color = vec4(1.0, 0.20, 0.08, 1.0);
uniform vec4 u_ink_color : source_color = vec4(0.07, 0.04, 0.03, 1.0);
uniform float u_fill : hint_range(0.0, 1.0) = 0.0;
uniform float u_alpha : hint_range(0.0, 1.0) = 0.92;
uniform int u_mode = 0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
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

// Voronoi 裂纹距离场（边缘接近 0 -> 焦裂熔金缝隙！）
float voronoi_cracks(vec2 uv) {
	vec2 n = floor(uv);
	vec2 f = fract(uv);
	float md1 = 8.0;
	float md2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash22(n + g);
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md1) {
				md2 = md1;
				md1 = d;
			} else if (d < md2) {
				md2 = d;
			}
		}
	}
	return sqrt(md2) - sqrt(md1);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float dist = length(p);
	if (dist > 1.0) {
		discard;
	}
	float ang = atan(p.y, p.x);

	if (u_mode == 2) {
		// 模式 2：36m 擂台边缘嵌入青石的流动金墨境界环（不再是一根塑料管）
		float band = exp(-pow((dist - 0.962) / 0.017, 2.0));
		float outer_dark = exp(-pow((dist - 0.962) / 0.032, 2.0)) * 0.55;
		float flow = vnoise(vec2(ang * 14.0 + TIME * 0.45, dist * 30.0)) * 0.65
			+ vnoise(vec2(ang * 28.0 - TIME * 0.85, dist * 16.0)) * 0.35;
		float fret = smoothstep(0.45, 0.85, cos((ang + TIME * 0.06) * 48.0)) * exp(-pow((dist - 0.946) / 0.008, 2.0)) * 0.65;
		float vein = band * smoothstep(0.28, 0.82, flow) + fret;
		float pulse = 0.84 + 0.16 * sin(TIME * 2.2);
		vec3 col = mix(u_ink_color.rgb, u_color.rgb * 1.95 * pulse, clamp(vein * 1.35, 0.0, 1.0));
		col = mix(col, vec3(1.0, 0.95, 0.82) * 2.4, clamp((vein - 0.72) * 2.2, 0.0, 1.0));
		float a = clamp((outer_dark * 0.65 + vein * 0.92) * u_alpha, 0.0, 0.92);
		ALBEDO = col;
		ALPHA = a;
	} else if (u_mode == 3) {
		// 模式 3：重砸后地面焦黑灼痕 + 渐冷余烬裂纹
		float radial = 1.0 - smoothstep(0.28, 0.96, dist);
		float n_warp = vnoise(p * 4.5) * 0.22;
		float crack_d = voronoi_cracks(p * 4.2 + n_warp);
		float crack = smoothstep(0.085, 0.012, crack_d) * radial;
		float char_bed = smoothstep(0.95, 0.25, dist + n_warp * 0.7) * 0.72;
		float heat = clamp(1.0 - u_fill, 0.0, 1.0); // u_fill=0 刚砸下滚烫 -> 1 冷却消散
		vec3 ember = mix(u_danger_color.rgb * 1.9, vec3(1.0, 0.62, 0.14) * 2.2, clamp(heat * 1.1, 0.0, 1.0));
		vec3 col = mix(u_ink_color.rgb, ember, clamp(crack * heat * 1.5, 0.0, 1.0));
		float a = clamp((char_bed * 0.85 + crack * heat) * u_alpha * (1.0 - u_fill * 0.85), 0.0, 0.94);
		ALBEDO = col;
		ALPHA = a;
	} else {
		// 模式 0 & 1：蓄力预警法阵（暗墨衬底 + 炽金赤焰双层高对比）
		float n_flow = vnoise(vec2(ang * 5.0 + TIME * 1.2, dist * 7.5 - TIME * 2.2));
		// 1. 暗墨底衬（确保正午强光下法阵边界依然深邃清晰）
		float dark_disc = (1.0 - smoothstep(0.84, 0.99, dist)) * (0.28 + u_fill * 0.24);
		float dark_ring = exp(-pow((dist - 0.95) / 0.045, 2.0)) * 0.65;

		// 2. 炽金外轮廓 + 旋转云雷刻度（东方大将美学）
		float outer_ring = exp(-pow((dist - 0.955) / 0.018, 2.0)) * 1.35;
		float runes = smoothstep(0.42, 0.85, cos((ang + TIME * 0.55) * 24.0))
			* exp(-pow((dist - 0.895) / 0.022, 2.0)) * 0.85;

		// 3. 动态蓄力推进锋面（内波推进 + 噪点扰动流焰）
		float fill_front = exp(-pow((dist - u_fill) / 0.032, 2.0)) * (1.4 + u_fill * 1.1);
		float fill_glow = (1.0 - smoothstep(u_fill - 0.03, u_fill + 0.02, dist)) * (0.24 + n_flow * 0.22);

		float energy = outer_ring + runes + fill_front + fill_glow;

		if (u_mode == 1) {
			// 模式 1：二阶段「裂地墨金重砸」——旋转 Voronoi 熔金焦裂纹 + 内环符印
			float rot = TIME * 0.42;
			mat2 rm = mat2(vec2(cos(rot), -sin(rot)), vec2(sin(rot), cos(rot)));
			float crack_d = voronoi_cracks(rm * p * 4.4 + n_flow * 0.25);
			float cracks = smoothstep(0.085, 0.014, crack_d) * (1.0 - smoothstep(0.58, 0.96, dist));
			float inner_ring = exp(-pow((dist - 0.52) / 0.016, 2.0)) * (0.75 + u_fill * 0.85);
			energy += cracks * (0.75 + u_fill * 1.55) + inner_ring;
		}

		// 满蓄力前 12% 触发白热预警爆闪（清晰提醒闪避时机！）
		float final_flash = smoothstep(0.86, 1.0, u_fill) * (0.6 + 0.4 * sin(TIME * 38.0));
		float pulse = 0.90 + 0.10 * sin(TIME * 11.0);

		vec3 hot_col = mix(u_color.rgb, u_danger_color.rgb, clamp(u_fill * 0.72 + (1.0 - dist) * 0.20, 0.0, 0.85));
		vec3 hdr_energy = mix(hot_col * 1.85, vec3(1.0, 0.96, 0.82) * 3.1, clamp((energy - 1.15) * 0.55 + final_flash * 0.65, 0.0, 1.0));
		vec3 final_col = mix(u_ink_color.rgb, hdr_energy * pulse, clamp(energy * 0.82, 0.0, 1.0));

		float outer_clip = 1.0 - smoothstep(0.965, 1.0, dist);
		float final_a = clamp((dark_disc + dark_ring * 0.55 + energy * 0.68) * u_alpha * outer_clip, 0.0, 0.95);
		ALBEDO = final_col;
		ALPHA = final_a;
	}
}
