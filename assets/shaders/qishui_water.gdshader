shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

// 蕲水河动态水面着色器（双层流动波纹 + 菲涅尔天光反射 + 浅滩碧绿过渡 + 岸边泡沫）
uniform vec3 shallow_color : source_color = vec3(0.14, 0.42, 0.37);
uniform vec3 deep_color : source_color = vec3(0.04, 0.21, 0.24);
uniform vec3 sky_reflect_color : source_color = vec3(0.46, 0.62, 0.72);
uniform vec3 foam_color : source_color = vec3(0.82, 0.88, 0.88);
uniform float flow_speed = 0.55;
uniform float wave_scale = 0.18;
uniform float foam_amount = 0.35;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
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
		p = p * 2.07 + vec2(13.1, 7.7);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// 极轻微真实河面起伏（<= 3.5cm，避免穿帮桥墩与沙洲）
	float w1 = sin(v_world_pos.x * 0.24 + v_world_pos.z * 0.16 + TIME * 1.45);
	float w2 = cos(v_world_pos.x * 0.13 - v_world_pos.z * 0.28 + TIME * 1.12);
	VERTEX.y += (w1 + w2) * 0.018;
}

void fragment() {
	vec2 uv_w = v_world_pos.xz * wave_scale;
	// 沿河自东北向西南双向流动波纹
	vec2 flow_dir = normalize(vec2(-0.34, 0.94));
	vec2 uv1 = uv_w + flow_dir * (TIME * flow_speed * 0.22);
	vec2 uv2 = uv_w * 1.65 - vec2(-flow_dir.y, flow_dir.x) * (TIME * flow_speed * 0.14) + flow_dir * (TIME * flow_speed * 0.30);

	float h0 = fbm(uv1) * 0.55 + fbm(uv2) * 0.45;
	float hx = fbm(uv1 + vec2(0.08, 0.0)) * 0.55 + fbm(uv2 + vec2(0.08, 0.0)) * 0.45;
	float hz = fbm(uv1 + vec2(0.0, 0.08)) * 0.55 + fbm(uv2 + vec2(0.0, 0.08)) * 0.45;

	vec3 ripple_n = normalize(vec3((h0 - hx) * 2.2, 1.0, (h0 - hz) * 2.2));
	// 将世界波纹法线轻柔混入视图法线
	vec3 view_ripple = normalize((VIEW_MATRIX * vec4(ripple_n, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, view_ripple, 0.52));

	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 3.6);

	// 中心深青碧、岸侧偏浅绿，带流水波光层次
	float band = smoothstep(0.32, 0.72, h0);
	vec3 base_col = mix(deep_color, shallow_color, band * 0.62 + 0.18);
	// 水面太阳微闪烁与波脊轻泡沫
	float crest = smoothstep(0.66, 0.84, h0);
	base_col = mix(base_col, foam_color, crest * foam_amount * 0.35);

	ALBEDO = mix(base_col, sky_reflect_color, fresnel * 0.36);
	ROUGHNESS = mix(0.11, 0.24, crest);
	METALLIC = 0.04;
	SPECULAR = 0.65;
	ALPHA = mix(0.88, 0.97, fresnel);
}
