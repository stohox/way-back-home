shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// 3A「黑神话 · 墨金赤焰」复合战斗技能着色器（一码多态，零贴图包体膨胀）
// u_mode:
//   0 = 方天画戟刀光弧带（UV.x=时间寿命 0新->1旧, UV.y=0戟柄->1白热刃尖）
//   1 = 月牙戟气波（弯曲弧面：UV.x=弧长, UV.y=0撕裂尾焰->1白热前刃）
//   2 = 重砸墨焰龙卷光柱（开口锥筒：螺旋侵蚀 + 反向菲涅尔软边 + 深度软接触）
//   3 = 贴地扩散冲击波环（Quad：高速径向撕裂气浪）
//   4 = 流动傀儡金丝（垂丝能量脉冲 + 微摆动）
uniform int u_mode = 0;
uniform vec4 u_core_color : source_color = vec4(1.0, 0.96, 0.84, 1.0);
uniform vec4 u_flame_color : source_color = vec4(1.0, 0.52, 0.10, 1.0);
uniform vec4 u_crimson_color : source_color = vec4(0.86, 0.12, 0.04, 1.0);
uniform vec4 u_ink_color : source_color = vec4(0.05, 0.03, 0.02, 1.0);
uniform float u_progress : hint_range(0.0, 1.0) = 0.0;
uniform float u_intensity : hint_range(0.0, 5.0) = 2.4;
uniform float u_alpha : hint_range(0.0, 1.0) = 1.0;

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
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.52;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = p * 2.05 + vec2(9.1, 5.7);
		a *= 0.48;
	}
	return v;
}

float soft_depth(vec2 screen_uv, float frag_z, mat4 inv_proj, float dist_m) {
	float raw_d = texture(depth_texture, screen_uv).r;
	vec4 s_v = inv_proj * vec4(screen_uv * 2.0 - 1.0, raw_d, 1.0);
	float sz = -s_v.z / max(abs(s_v.w), 0.0001);
	vec4 f_v = inv_proj * vec4(screen_uv * 2.0 - 1.0, frag_z, 1.0);
	float fz = -f_v.z / max(abs(f_v.w), 0.0001);
	return clamp((sz - fz) / max(dist_m, 0.01), 0.0, 1.0);
}

void vertex() {
	if (u_mode == 4) {
		// 傀儡金丝轻微灵气飘摆
		float sway = sin(TIME * 3.8 + VERTEX.y * 0.75) * 0.035;
		VERTEX.x += sway;
	}
}

void fragment() {
	if (u_mode == 0) {
		// 0: 水墨赤焰刀光弧带（UV.x: 0新锋->1旧尾, UV.y: 0柄->1刃尖）
		float age = UV.x;
		float radial = UV.y;
		float brush = fbm(vec2(age * 6.5 - TIME * 4.5, radial * 5.0));
		float erode = smoothstep(age * 0.85, age * 0.85 + 0.28, brush + radial * 0.42);
		float tip_core = smoothstep(0.80, 0.97, radial) * (1.0 - smoothstep(0.35, 0.92, age));
		float body_mask = smoothstep(0.10, 0.42, radial) * (1.0 - smoothstep(0.65, 1.0, age)) * erode;
		vec3 col = mix(u_ink_color.rgb, u_crimson_color.rgb * 1.55, smoothstep(0.20, 0.58, radial + brush * 0.2));
		col = mix(col, u_flame_color.rgb * u_intensity, smoothstep(0.52, 0.86, radial));
		col = mix(col, u_core_color.rgb * (u_intensity * 1.45), tip_core);
		float a = clamp((body_mask * 0.92 + tip_core * 1.15) * u_alpha, 0.0, 0.98);
		if (a < 0.02) {
			discard;
		}
		ALBEDO = col;
		ALPHA = a;
	} else if (u_mode == 1) {
		// 1: 月牙戟气波（UV.x: 0..1 弧长, UV.y: 0后尾->1前锋）
		float arc_taper = sin(UV.x * 3.14159265);
		float blade_edge = smoothstep(0.72, 0.96, UV.y) * arc_taper;
		float n = fbm(vec2(UV.x * 5.0, UV.y * 4.5 - TIME * 7.5));
		float tail_erode = smoothstep(0.18 + (1.0 - UV.y) * 0.55, 0.88, n + UV.y * 0.45) * arc_taper;
		float ink_rim = smoothstep(0.14, 0.48, tail_erode) * (1.0 - smoothstep(0.55, 0.82, UV.y));
		vec3 col = mix(u_ink_color.rgb, u_crimson_color.rgb * 1.65, smoothstep(0.15, 0.55, UV.y));
		col = mix(col, u_flame_color.rgb * u_intensity, smoothstep(0.45, 0.82, UV.y + n * 0.15));
		col = mix(col, u_core_color.rgb * (u_intensity * 1.6), blade_edge);
		float a = clamp((tail_erode * 0.92 + blade_edge * 1.2 + ink_rim * 0.45) * u_alpha, 0.0, 0.98);
		if (a < 0.03) {
			discard;
		}
		ALBEDO = col;
		ALPHA = a;
	} else if (u_mode == 2) {
		// 2: 重砸墨焰螺旋龙卷光柱（螺旋扭转噪点 + 反向菲涅尔软边 + 深度软接触）
		float h = 1.0 - UV.y;
		float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
		float edge_soft = pow(clamp(ndotv, 0.0, 1.0), 1.75);
		float twist_u = UV.x * 6.0 + h * 2.6 - TIME * 1.9;
		float n = fbm(vec2(twist_u, h * 3.2 - TIME * 3.6));
		float erode = smoothstep(u_progress * 0.85, u_progress * 0.85 + 0.32, n + (1.0 - h) * 0.25);
		float v_fade = smoothstep(0.0, 0.10, h) * pow(clamp(1.0 - h, 0.0, 1.0), 1.35);
		float dfade = soft_depth(SCREEN_UV, FRAGCOORD.z, INV_PROJECTION_MATRIX, 0.55);
		float hot_core = pow(clamp(ndotv, 0.0, 1.0), 2.8) * (1.0 - h * 0.7) * (1.0 - u_progress);

		vec3 col = mix(u_ink_color.rgb, u_crimson_color.rgb * 1.7, smoothstep(0.22, 0.58, n));
		col = mix(col, u_flame_color.rgb * u_intensity, smoothstep(0.50, 0.82, n + hot_core * 0.4));
		col = mix(col, u_core_color.rgb * (u_intensity * 1.5), clamp(hot_core * 1.25, 0.0, 1.0));
		float a = clamp(erode * edge_soft * v_fade * dfade * (1.0 - u_progress) * u_alpha * 1.35, 0.0, 0.96);
		if (a < 0.02) {
			discard;
		}
		ALBEDO = col;
		ALPHA = a;
	} else if (u_mode == 3) {
		// 3: 贴地高速扩散冲击波环（带噪点撕裂与内热外墨层次）
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		if (r > 1.0) {
			discard;
		}
		float ang = atan(p.y, p.x);
		float n = fbm(vec2(ang * 4.5, r * 6.0 - u_progress * 5.0));
		float ring_r = mix(0.14, 0.94, u_progress);
		float band = exp(-pow((r - ring_r) / mix(0.11, 0.045, u_progress), 2.0));
		float jagged = smoothstep(0.22, 0.82, n + band * 0.45) * band;
		vec3 col = mix(u_ink_color.rgb, u_crimson_color.rgb * 1.6, smoothstep(0.15, 0.55, jagged));
		col = mix(col, u_flame_color.rgb * u_intensity, smoothstep(0.45, 0.82, jagged));
		col = mix(col, u_core_color.rgb * (u_intensity * 1.45), smoothstep(0.76, 0.96, jagged));
		float fade = (1.0 - smoothstep(0.65, 1.0, u_progress)) * (1.0 - smoothstep(0.92, 1.0, r));
		float a = clamp(jagged * fade * u_alpha * 1.4, 0.0, 0.96);
		if (a < 0.02) {
			discard;
		}
		ALBEDO = col;
		ALPHA = a;
	} else {
		// 4: 流动金焰傀儡丝
		float h4 = 1.0 - UV.y;
		float pulse_wave = smoothstep(0.35, 0.95, sin(h4 * 22.0 + TIME * 9.5) * 0.5 + 0.5);
		float v_end = smoothstep(0.0, 0.12, h4) * smoothstep(1.0, 0.72, h4);
		vec3 c4 = mix(u_flame_color.rgb * 1.6, u_core_color.rgb * 2.8, pulse_wave);
		ALBEDO = c4;
		ALPHA = clamp((0.38 + pulse_wave * 0.58) * v_end * u_alpha, 0.0, 0.95);
	}
}
