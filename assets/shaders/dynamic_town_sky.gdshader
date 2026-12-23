shader_type sky;

uniform vec3 sky_top_color : source_color = vec3(0.24, 0.50, 0.84);
uniform vec3 sky_horizon_color : source_color = vec3(0.74, 0.84, 0.94);
uniform vec3 ground_bottom_color : source_color = vec3(0.16, 0.22, 0.16);
uniform vec3 ground_horizon_color : source_color = vec3(0.56, 0.64, 0.56);

uniform vec3 sun_direction = vec3(0.35, 0.65, -0.66);
uniform vec3 sun_color : source_color = vec3(1.0, 0.94, 0.78);
uniform float sun_visibility : hint_range(0.0, 1.0) = 1.0;

uniform vec3 moon_direction = vec3(-0.35, -0.55, 0.75);
uniform vec3 moon_color : source_color = vec3(0.88, 0.93, 1.0);
uniform float moon_visibility : hint_range(0.0, 1.0) = 0.0;

uniform float star_visibility : hint_range(0.0, 1.0) = 0.0;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.25;
uniform vec3 cloud_color : source_color = vec3(0.96, 0.96, 0.98);

float hash31(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = fract(sin(dot(i, vec2(127.1, 311.7))) * 43758.5453);
	float b = fract(sin(dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7))) * 43758.5453);
	float c = fract(sin(dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
	float d = fract(sin(dot(i + vec2(1.0, 1.0), vec2(127.1, 311.7))) * 43758.5453);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm_clouds(vec2 uv) {
	float v = 0.0;
	float amp = 0.52;
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(uv);
		uv = uv * 2.04 + vec2(17.3, 9.1);
		amp *= 0.5;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float y = dir.y;

	vec3 col;
	if (y >= 0.0) {
		float h_t = pow(1.0 - clamp(y, 0.0, 1.0), 2.6);
		col = mix(sky_top_color, sky_horizon_color, h_t);
	} else {
		float g_t = pow(1.0 - clamp(-y, 0.0, 1.0), 3.0);
		col = mix(ground_bottom_color, ground_horizon_color, g_t);
	}

	// 1. 夜晚星空（按球面格子生成清晰闪烁星点，多云/阴雨时自动减弱）
	if (y > 0.02 && star_visibility > 0.01) {
		vec3 star_cell = floor(dir * 210.0);
		float h = hash31(star_cell);
		if (h > 0.992) {
			vec3 cell_center = normalize(star_cell + vec3(0.5));
			float ang_dist = length(dir - cell_center);
			float star_dot = smoothstep(0.0042, 0.0008, ang_dist);
			float twinkle = 0.68 + 0.32 * sin(TIME * (1.8 + fract(h * 91.3) * 3.2) + h * 62.8);
			float horizon_fade = smoothstep(0.02, 0.24, y);
			vec3 star_tint = mix(vec3(0.84, 0.90, 1.0), vec3(1.0, 0.94, 0.80), fract(h * 37.0));
			col += star_tint * star_dot * twinkle * horizon_fade * star_visibility * 1.45;
		}
	}

	// 2. 白天太阳圆盘 + 温暖光晕
	if (sun_visibility > 0.01) {
		vec3 sdir = normalize(sun_direction);
		float sdot = max(dot(dir, sdir), 0.0);
		float sun_disc = smoothstep(0.9986, 0.9994, sdot);
		float sun_halo = pow(sdot, 18.0) * 0.42 + pow(sdot, 140.0) * 0.65;
		float above_h = smoothstep(-0.04, 0.06, y);
		col += sun_color * (sun_halo + sun_disc * 3.8) * sun_visibility * above_h;
	}

	// 3. 夜晚月亮圆盘 + 银白月晕与轻微月海纹理
	if (moon_visibility > 0.01) {
		vec3 mdir = normalize(moon_direction);
		float mdot = max(dot(dir, mdir), 0.0);
		float moon_disc = smoothstep(0.9988, 0.99935, mdot);
		float moon_halo = pow(mdot, 36.0) * 0.22 + pow(mdot, 220.0) * 0.35;
		float above_h = smoothstep(-0.02, 0.06, y);
		float crater = 0.84 + 0.16 * value_noise(dir.xy * 45.0 + dir.zz * 30.0);
		col += moon_color * (moon_halo + moon_disc * 2.4 * crater) * moon_visibility * above_h;
	}

	// 4. 轻量程序化云层（随天气动态调整云量与明暗）
	if (y > 0.03 && cloud_coverage > 0.02) {
		vec2 cloud_uv = dir.xz / (y + 0.22) * 1.15 + vec2(TIME * 0.006, TIME * 0.0025);
		float n = fbm_clouds(cloud_uv);
		float thresh = mix(0.68, 0.26, cloud_coverage);
		float cloud_mask = smoothstep(thresh, thresh + 0.24, n) * smoothstep(0.03, 0.22, y);
		col = mix(col, cloud_color, cloud_mask * mix(0.55, 0.92, cloud_coverage));
	}

	COLOR = col;
}
