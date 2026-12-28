shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 u_color : source_color = vec4(0.20, 0.90, 0.96, 1.0);
uniform vec4 u_danger_color : source_color = vec4(0.98, 0.26, 0.30, 1.0);
uniform float u_fill : hint_range(0.0, 1.0) = 0.0;
uniform float u_alpha : hint_range(0.0, 1.0) = 0.9;
uniform int u_mode = 0; // 0 = 圆形蓄力预警圈, 1 = 二阶段六边形冰霜晶格阵

float hex_dist(vec2 p) {
	p = abs(p);
	return max(dot(p, normalize(vec2(1.0, 1.7320508))), p.x);
}

float hex_grid(vec2 uv) {
	vec2 r = vec2(1.0, 1.7320508);
	vec2 h = r * 0.5;
	vec2 a = mod(uv, r) - h;
	vec2 b = mod(uv - h, r) - h;
	vec2 gv = dot(a, a) < dot(b, b) ? a : b;
	float d = 0.5 - hex_dist(gv);
	return smoothstep(0.065, 0.012, d);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float dist = length(p);
	if (dist > 1.0) {
		discard;
	}

	float outer_ring = smoothstep(0.92, 0.985, dist);
	float inner_wave = smoothstep(u_fill - 0.08, u_fill, dist) * (1.0 - smoothstep(u_fill, u_fill + 0.02, dist));
	float fill_area = (1.0 - smoothstep(u_fill - 0.02, u_fill + 0.01, dist)) * 0.26;

	vec3 col = mix(u_color.rgb, u_danger_color.rgb, clamp(u_fill * 0.65, 0.0, 0.65));
	float intensity = outer_ring * 1.15 + inner_wave * 1.45 + fill_area;

	if (u_mode == 1) {
		// 旋转六边形冰霜纹路（呼应魔偶剑鬼 02:18 霜域重砸）
		float ang = TIME * 0.45;
		mat2 rot = mat2(vec2(cos(ang), -sin(ang)), vec2(sin(ang), cos(ang)));
		float hex = hex_grid(rot * p * 5.2);
		float radial_fade = 1.0 - smoothstep(0.65, 1.0, dist);
		intensity += hex * (0.55 + u_fill * 0.95) * radial_fade;
		col = mix(u_color.rgb, vec3(0.75, 0.98, 1.0), hex * 0.55);
	}

	float pulse = 0.88 + 0.12 * sin(TIME * 10.0);
	ALBEDO = col * intensity * pulse;
	ALPHA = clamp(intensity * u_alpha * (1.0 - smoothstep(0.97, 1.0, dist)), 0.0, 1.0);
}
