shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;

uniform bool is_head = false;
uniform vec3 upper_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float upper_blend = 0.0;
uniform vec3 lower_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float lower_blend = 0.0;
uniform vec3 hair_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float skin_warmth = 1.0;

uniform float infection_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 grime_tint : source_color = vec3(0.24, 0.27, 0.19);
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform float boss_aura_strength : hint_range(0.0, 2.5) = 0.0;
uniform vec3 boss_aura_color : source_color = vec3(0.88, 0.14, 0.08);
uniform float roughness_floor = 0.55;

varying vec3 v_model_pos;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3d(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash31(i + vec3(0,0,0)), hash31(i + vec3(1,0,0)), f.x),
			mix(hash31(i + vec3(0,1,0)), hash31(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash31(i + vec3(0,0,1)), hash31(i + vec3(1,0,1)), f.x),
			mix(hash31(i + vec3(0,1,1)), hash31(i + vec3(1,1,1)), f.x), f.y),
		f.z
	);
}

void vertex() {
	v_model_pos = VERTEX;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	vec3 col = tex.rgb;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));

	// 识别暖色皮肤像素（面部、颈部、手部与短袖露出的小臂），收紧阈值避免米白/卡其衣物误判产生斑驳
	float skin_score = smoothstep(0.14, 0.22, col.r - col.b)
		* smoothstep(1.10, 1.22, col.r / max(col.g, 0.001))
		* smoothstep(0.36, 0.48, col.r);
	float chroma = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
	float is_white_tee = smoothstep(0.68, 0.84, lum) * (1.0 - smoothstep(0.03, 0.10, chroma));

	if (is_head) {
		float hair_mask = (1.0 - skin_score) * (1.0 - smoothstep(0.14, 0.28, lum));
		col = mix(col, col * hair_tint, hair_mask * 0.7);
		vec3 warm_skin = vec3(col.r * skin_warmth, col.g * mix(1.0, skin_warmth, 0.55), col.b / max(0.85, skin_warmth));
		col = mix(col, clamp(warm_skin, 0.0, 1.0), skin_score * 0.35);
	} else {
		// 胸腹部衣物区（非领口且非外侧手腕）不视为皮肤，避免卡其开衫被半染色
		float chest_cloth_guard = (1.0 - smoothstep(0.15, 0.21, abs(v_model_pos.x)))
			* smoothstep(0.84, 0.94, v_model_pos.y)
			* (1.0 - smoothstep(1.22, 1.32, v_model_pos.y));
		skin_score *= (1.0 - chest_cloth_guard);
		float non_skin = 1.0 - clamp(skin_score, 0.0, 1.0);
		float shoe_mask = smoothstep(0.11, 0.19, v_model_pos.y);
		float upper_mask = smoothstep(0.72, 0.84, v_model_pos.y);
		float lower_mask = shoe_mask * (1.0 - upper_mask);

		// 保留亮白内搭T恤洁净感，避免沾染外套目标色
		float tee_damp = 1.0 - is_white_tee;
		vec3 recolored_upper = mix(col, clamp(lum * upper_tint * 1.45, 0.0, 1.0), upper_blend * tee_damp);
		vec3 recolored_lower = mix(col, clamp(lum * lower_tint * 1.38, 0.0, 1.0), lower_blend);

		col = mix(col, recolored_upper, upper_mask * non_skin);
		col = mix(col, recolored_lower, lower_mask * non_skin);

		vec3 warm_hand = vec3(col.r * skin_warmth, col.g * mix(1.0, skin_warmth, 0.55), col.b / max(0.85, skin_warmth));
		col = mix(col, clamp(warm_hand, 0.0, 1.0), skin_score * 0.35);
	}

	// 生存模式丧尸感染覆盖：肤色青灰腐败、衣物褪色污渍、暗红血斑
	if (infection_amount > 0.001) {
		float g_noise = noise3d(v_model_pos * 7.5) * 0.65 + noise3d(v_model_pos * 19.0) * 0.35;
		float blood_mask = smoothstep(0.68, 0.82, g_noise) * smoothstep(0.45, 1.35, v_model_pos.y);
		float desat_lum = dot(col, vec3(0.299, 0.587, 0.114));
		vec3 faded_cloth = mix(col, vec3(desat_lum) * grime_tint * 1.85, 0.65);
		vec3 corpse_skin = vec3(desat_lum * 0.66, desat_lum * 0.78, desat_lum * 0.62);
		vec3 infected = mix(faded_cloth, corpse_skin, clamp(skin_score + (is_head ? 0.35 : 0.0), 0.0, 1.0));
		infected = mix(infected, vec3(0.32, 0.04, 0.03), blood_mask * 0.68);
		col = mix(col, infected, infection_amount);
	}

	ALBEDO = mix(col, vec3(1.0, 0.86, 0.74), hit_flash);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	float r_tex = texture(roughness_tex, UV).g;
	ROUGHNESS = max(roughness_floor + infection_amount * 0.22, r_tex);
	METALLIC = 0.0;
	SPECULAR = mix(0.28, 0.14, infection_amount);
	vec3 boss_rim = vec3(0.0);
	if (boss_aura_strength > 0.001) {
		float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float fresnel = pow(1.0 - ndv, 3.2);
		float pulse = 0.82 + 0.18 * sin(TIME * 3.4 - v_model_pos.y * 4.5);
		float wisp = smoothstep(0.35, 0.85, noise3d(v_model_pos * 5.2 + vec3(0.0, -TIME * 1.1, 0.0)));
		boss_rim = boss_aura_color * fresnel * (0.65 + 0.55 * wisp) * pulse * boss_aura_strength;
	}
	EMISSION = vec3(1.0, 0.50, 0.32) * (hit_flash * 0.85) + boss_rim;
}
