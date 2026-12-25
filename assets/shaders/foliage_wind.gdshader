shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha, specular_schlick_ggx;

// 鄂东香樟/垂柳/竹林叶片风吹摇曳着色器（Alpha Scissor + 叶片微透光 + 世界风场波动）
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec3 tint_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float alpha_scissor : hint_range(0.1, 0.9) = 0.42;
uniform float wind_strength : hint_range(0.0, 0.5) = 0.11;
uniform float wind_speed : hint_range(0.2, 4.0) = 1.45;
uniform float roughness_val : hint_range(0.3, 1.0) = 0.74;
uniform vec3 backlight_color : source_color = vec3(0.26, 0.42, 0.14);

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float height_mask = clamp((VERTEX.y - 1.2) / 4.5, 0.0, 1.0);
	float gust = sin(world_pos.x * 0.22 + world_pos.z * 0.18 - TIME * wind_speed);
	float flutter = cos(world_pos.x * 1.4 + world_pos.y * 1.8 + TIME * (wind_speed * 2.1));
	float sway = (gust * 0.75 + flutter * 0.25) * wind_strength * height_mask;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.65;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	if (tex.a < alpha_scissor) {
		discard;
	}
	ALBEDO = tex.rgb * tint_color;
	ROUGHNESS = roughness_val;
	METALLIC = 0.0;
	SPECULAR = 0.22;
	BACKLIGHT = backlight_color;
}
