shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float grain_intensity : hint_range(0.0, 1.0) = 0.045;
uniform float grain_size : hint_range(0.5, 4.0) = 2.0;
uniform float vignette_intensity : hint_range(0.0, 1.0) = 0.24;
uniform float vignette_radius : hint_range(0.0, 1.0) = 0.78;
uniform vec3 color_tint = vec3(1.05, 1.01, 0.94);
uniform float scanline_intensity : hint_range(0.0, 1.0) = 0.05;
uniform float scanline_frequency : hint_range(0.0, 2000.0) = 720.0;
uniform float soft_focus : hint_range(0.0, 1.0) = 0.04;
uniform float saturation : hint_range(0.0, 2.0) = 1.06;
uniform float time = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 color = texture(screen_texture, SCREEN_UV).rgb;

	// 1. 温和柔焦（仅 2008 轻微胶片感）
	if (soft_focus > 0.001) {
		vec2 texel = SCREEN_PIXEL_SIZE * 1.4;
		vec3 blur = (
			texture(screen_texture, SCREEN_UV + vec2(texel.x, 0.0)).rgb +
			texture(screen_texture, SCREEN_UV - vec2(texel.x, 0.0)).rgb +
			texture(screen_texture, SCREEN_UV + vec2(0.0, texel.y)).rgb +
			texture(screen_texture, SCREEN_UV - vec2(0.0, texel.y)).rgb
		) * 0.25;
		color = mix(color, blur, soft_focus);
	}

	// 2. 色偏（2008 暖胶片 / 2026 清冷数字）
	color *= color_tint;

	// 3. 饱和度
	float lum = dot(color, vec3(0.299, 0.587, 0.114));
	color = mix(vec3(lum), color, saturation);

	// 4. 真实像素尺度细颗粒
	if (grain_intensity > 0.001) {
		vec2 px = floor((SCREEN_UV / max(SCREEN_PIXEL_SIZE, vec2(0.0001))) / max(grain_size, 0.5));
		float g = hash(px + vec2(floor(time * 24.0) * 17.3, floor(time * 24.0) * 9.7));
		color += vec3((g - 0.5) * grain_intensity);
	}

	// 5. 极淡扫描线（仅 2008）
	if (scanline_intensity > 0.001 && scanline_frequency > 0.0) {
		float sl = sin(SCREEN_UV.y * scanline_frequency * 3.14159) * 0.5 + 0.5;
		color *= mix(1.0, 0.94 + 0.06 * sl, scanline_intensity);
	}

	// 6. 柔和暗角
	if (vignette_intensity > 0.001) {
		float dist = length(SCREEN_UV - vec2(0.5));
		float vig = smoothstep(vignette_radius, vignette_radius - 0.42, dist);
		color *= mix(1.0, vig, vignette_intensity);
	}

	COLOR = vec4(clamp(color, 0.0, 1.0), 1.0);
}
