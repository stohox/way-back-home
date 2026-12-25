shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never;

// 沿道路贴地流动的 GPS 导航指示光带（半透明青色箭头虚线，零阴影/零动态光源）
uniform vec4 route_color : source_color = vec4(0.18, 0.90, 1.0, 0.88);
uniform vec4 edge_color : source_color = vec4(0.05, 0.45, 0.62, 0.50);
uniform float scroll_speed = 1.65;
uniform float repeat_density = 0.42;

void fragment() {
	// UV.x ∈ [0,1] 为横向宽度，UV.y 为沿路累积米数
	float u_center = abs(UV.x - 0.5) * 2.0;
	float edge_fade = smoothstep(1.0, 0.72, u_center);

	// 向前流动的 V 型导向箭头
	float chevron_phase = fract((UV.y * repeat_density) - (TIME * scroll_speed) - (u_center * 0.34));
	float chevron = smoothstep(0.18, 0.30, chevron_phase) * smoothstep(0.76, 0.60, chevron_phase);
	float side_rail = smoothstep(0.72, 0.82, u_center) * smoothstep(0.98, 0.88, u_center);

	float alpha = max(chevron * 0.92 * edge_fade, side_rail * 0.55);
	vec3 col = mix(edge_color.rgb, route_color.rgb, clamp(chevron * 1.15 + side_rail * 0.3, 0.0, 1.0));

	ALBEDO = col;
	ALPHA = alpha * route_color.a;
}
