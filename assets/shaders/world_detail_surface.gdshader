shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

// 世界坐标无缝平铺 PBR 材质着色器（用于乡道水泥/现代柏油/谷地草土，彻底消除纯色塑料面与过曝泛白）
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_r, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float uv_scale = 0.22;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.85;
uniform float roughness_bias : hint_range(0.2, 1.0) = 0.86;
uniform float macro_variation : hint_range(0.0, 0.35) = 0.12;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float smooth_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 w_uv = v_world_pos.xz * uv_scale;
	vec3 alb = texture(albedo_tex, w_uv).rgb * tint_color;
	// 宏观自然斑驳（破除远距离平铺重复感）
	float mac = smooth_noise(v_world_pos.xz * 0.032) * 0.65 + smooth_noise(v_world_pos.xz * 0.11) * 0.35;
	alb *= mix(1.0 - macro_variation, 1.0 + macro_variation * 0.7, mac);

	ALBEDO = alb;
	NORMAL_MAP = texture(normal_tex, w_uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	float r_tex = texture(roughness_tex, w_uv).r;
	ROUGHNESS = clamp(mix(r_tex, roughness_bias, 0.40), 0.35, 0.98);
	METALLIC = 0.0;
	SPECULAR = 0.28;
}
