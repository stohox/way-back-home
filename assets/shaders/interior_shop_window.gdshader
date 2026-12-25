shader_type spatial;
render_mode specular_schlick_ggx;

// 轻量化 1F 商铺视差室内映射着色器（Interior Mapping）
// 零新增多边形：通过世界坐标空间伪造货架/餐桌/柜台/天花暖灯的 3D 室内纵深感，
// 配合夜间 19:00 后自动点亮暖黄灯光，彻底消除“纯白空壳橱窗”塑料感。
uniform float room_width = 3.8;
uniform float room_height = 3.0;
uniform float room_depth = 3.2;
uniform float night_factor : hint_range(0.0, 1.0) = 0.0;
uniform vec3 glass_tint : source_color = vec3(0.76, 0.84, 0.88);
uniform vec3 warm_light : source_color = vec3(1.0, 0.82, 0.54);

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 view_dir = normalize(v_world_pos - CAMERA_POSITION_WORLD);
	vec3 n = normalize(v_world_normal);

	// 沿墙面切线构建局部室内格坐标
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 right = normalize(cross(up, abs(n.y) > 0.9 ? vec3(1.0, 0.0, 0.0) : n));
	vec3 back = -n;

	float u_raw = dot(v_world_pos, right) / max(0.5, room_width);
	float v_raw = clamp((v_world_pos.y - 0.15) / max(0.5, room_height), 0.02, 0.98);
	float room_id = floor(u_raw) + floor(dot(v_world_pos, n) * 0.25) * 17.0;
	float rnd = hash21(vec2(room_id, 3.7));
	vec2 room_uv = vec2(fract(u_raw), v_raw);

	// 射线投射至伪造盒体四壁（后墙 / 天花 / 地面 / 侧墙）
	vec3 rdir = vec3(dot(view_dir, right), view_dir.y, dot(view_dir, back));
	float tz = rdir.z > 0.001 ? 1.0 / rdir.z : 100.0;
	float ty = rdir.y > 0.001 ? (1.0 - room_uv.y) / rdir.y : (rdir.y < -0.001 ? -room_uv.y / rdir.y : 100.0);
	float tx = rdir.x > 0.001 ? (1.0 - room_uv.x) / rdir.x : (rdir.x < -0.001 ? -room_uv.x / rdir.x : 100.0);

	float d_hit = min(tz * (room_depth / room_width), min(ty, tx));
	vec3 hit = vec3(room_uv.x, room_uv.y, 0.0) + rdir * d_hit;

	vec3 interior_col = vec3(0.22, 0.19, 0.16);
	float lit_strength = mix(0.28 + 0.18 * step(0.35, rnd), 1.05, night_factor);
	// 部分铺面夜晚已拉闸歇业保持昏暗，增强街道真实参差感
	float is_open = step(0.18, rnd);
	lit_strength *= mix(0.35, 1.0, is_open);

	if (ty < tx && ty < tz * (room_depth / room_width)) {
		if (rdir.y > 0.0) {
			// 天花板与吸顶荧光灯管
			float lamp = smoothstep(0.36, 0.12, length(vec2(hit.x - 0.5, fract(hit.z) - 0.5)));
			vec3 ceil_c = vec3(0.42, 0.40, 0.38);
			interior_col = mix(ceil_c * 0.45, warm_light * 1.45, lamp * lit_strength);
		} else {
			// 瓷砖/水泥地面与暖光倒影
			float tile = mod(floor(hit.x * 4.0) + floor(hit.z * 4.0), 2.0);
			interior_col = mix(vec3(0.16, 0.14, 0.12), vec3(0.23, 0.20, 0.17), tile) * (0.5 + 0.5 * lit_strength);
		}
	} else if (tx < tz * (room_depth / room_width)) {
		// 侧墙 + 货架色带
		float shelf = step(0.55, fract(hit.y * 4.2));
		interior_col = mix(vec3(0.26, 0.22, 0.18), vec3(0.38, 0.26, 0.18), shelf * 0.6) * (0.45 + 0.55 * lit_strength);
	} else {
		// 后墙：按铺面随机切换「小卖部彩货架 / 暖灯土菜馆 / 快递包裹架」
		vec3 wall_base = rnd < 0.36
			? vec3(0.28, 0.24, 0.20)
			: (rnd < 0.70 ? vec3(0.30, 0.20, 0.16) : vec3(0.24, 0.26, 0.30));
		float bands = smoothstep(0.15, 0.25, fract(hit.y * 5.0));
		float box_id = hash21(floor(vec2(hit.x * 7.0, hit.y * 5.0)) + room_id);
		vec3 goods = rnd < 0.36
			? mix(vec3(0.58, 0.22, 0.18), vec3(0.68, 0.56, 0.24), box_id)
			: (rnd < 0.70 ? mix(vec3(0.38, 0.24, 0.16), vec3(0.64, 0.42, 0.20), box_id) : mix(vec3(0.42, 0.34, 0.24), vec3(0.56, 0.48, 0.34), box_id));
		interior_col = mix(wall_base, goods, bands * step(0.14, hit.y) * step(hit.y, 0.76)) * (0.42 + 0.62 * lit_strength);
		// 室内竖向柜台剪影
		interior_col *= mix(0.62, 1.0, smoothstep(0.18, 0.26, hit.y));
	}

	// 玻璃 Fresnel 外部天光反射，保留窗户材质真实感
	float fresnel = pow(1.0 - max(0.0, dot(n, -view_dir)), 3.0);
	float refl_amount = mix(0.28, 0.14, night_factor) + fresnel * 0.42;
	vec3 sky_refl = mix(glass_tint * 0.72, vec3(0.10, 0.14, 0.22), night_factor);
	vec3 final_col = mix(interior_col, sky_refl, clamp(refl_amount, 0.0, 0.78));

	// 竖向铝框分割线
	float mullion = smoothstep(0.48, 0.50, abs(room_uv.x - 0.5));
	final_col = mix(final_col, vec3(0.16, 0.18, 0.20), mullion * 0.85);

	ALBEDO = final_col;
	EMISSION = interior_col * night_factor * is_open * 0.82 * (1.0 - mullion * 0.9);
	ROUGHNESS = 0.14;
	METALLIC = 0.08;
	SPECULAR = 0.65;
}
