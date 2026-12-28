shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded;

// 仅作为 Additive 轮廓光/受击闪白叠加层使用，完整保留底层 4K PBR 盔甲与脸谱质感
uniform vec4 u_base_color : source_color = vec4(0.11, 0.15, 0.22, 1.0);
uniform vec4 u_rim_color : source_color = vec4(0.28, 0.90, 0.98, 1.0);
uniform vec4 u_stun_color : source_color = vec4(1.0, 0.80, 0.28, 1.0);
uniform float u_metallic : hint_range(0.0, 1.0) = 0.72;
uniform float u_roughness : hint_range(0.05, 1.0) = 0.28;
uniform float u_rim_power : hint_range(1.0, 6.0) = 4.2;
uniform float u_rim_intensity : hint_range(0.0, 4.0) = 0.42;
uniform float u_hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform float u_phase2 : hint_range(0.0, 1.0) = 0.0;
uniform float u_stun : hint_range(0.0, 1.0) = 0.0;
uniform float u_dissolve : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, u_rim_power);
	float pulse = 0.88 + 0.12 * sin(TIME * (4.2 + u_phase2 * 4.0));

	vec3 rim_col = mix(u_rim_color.rgb, u_stun_color.rgb, u_stun);
	float rim_str = u_rim_intensity * (1.0 + u_phase2 * 0.75) * pulse;
	vec3 glow = rim_col * fresnel * rim_str
		+ vec3(1.0, 0.92, 0.76) * u_hit_flash * 1.45
		+ rim_col * u_phase2 * 0.12 * pulse;

	// 消散退场期间淡出轮廓光
	glow *= (1.0 - clamp(u_dissolve, 0.0, 1.0));
	ALBEDO = glow;
	ALPHA = clamp(length(glow), 0.0, 1.0);
}
