// 复古胶片后处理 shader
//
// 设计意图：用后处理 shader 表达 2008 vs 2026 时代差异
// 2008：暖黄粗颗粒胶片感 + 明显暗角 + 偶发扫描线
// 2026：冷白细颗粒数字感 + 轻微暗角 + 无扫描线
//
// 通过 uniform 参数控制差异，两个时点用不同的参数值
// 注意：使用 screen_texture 读取屏幕内容，需要 render_mode unshaded
shader_type canvas_item;
render_mode unshaded;

// 屏幕纹理（自动注入，读取已渲染的画面）
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;

// 颗粒强度（0-1），2008=0.15，2026=0.05
uniform float grain_intensity : hint_range(0.0, 1.0) = 0.15;

// 颗粒大小（像素），2008=2.0，2026=1.0
uniform float grain_size : hint_range(0.5, 4.0) = 2.0;

// 暗角强度（0-1），2008=0.6，2026=0.2
uniform float vignette_intensity : hint_range(0.0, 1.0) = 0.6;

// 暗角半径（0-1），2008=0.7，2026=0.9
uniform float vignette_radius : hint_range(0.0, 1.0) = 0.7;

// 色调（RGB 乘法系数），2008=vec3(1.08, 1.02, 0.92)暖黄，2026=vec3(0.95, 0.98, 1.05)冷白
uniform vec3 color_tint = vec3(1.08, 1.02, 0.92);

// 扫描线强度（0-1），2008=0.3，2026=0.0
uniform float scanline_intensity : hint_range(0.0, 1.0) = 0.3;

// 扫描线频率（行数），2008=800，2026=0
uniform float scanline_frequency : hint_range(0.0, 2000.0) = 800.0;

// 柔焦强度（0-1），2008=0.1，2026=0.0
uniform float soft_focus : hint_range(0.0, 1.0) = 0.1;

// 饱和度调整，2008=1.15，2026=0.9
uniform float saturation : hint_range(0.0, 2.0) = 1.15;

// 时间（用于颗粒动画）
uniform float time = 0.0;

// 简单哈希噪声函数
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// 2D 噪声
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec3 color = texture(screen_texture, UV).rgb;

	// 1. 颗粒噪声（胶片颗粒感）
	if (grain_intensity > 0.0) {
		vec2 grain_uv = UV * SCREEN_PIXEL_SIZE * grain_size * 100.0;
		grain_uv += vec2(time * 0.5, time * 0.3);
		float grain = noise(grain_uv);
		grain = (grain - 0.5) * grain_intensity;
		color += vec3(grain);
	}

	// 2. 暗角效果（径向渐变）
	if (vignette_intensity > 0.0) {
		vec2 center = UV - 0.5;
		float dist = length(center);
		float vignette = smoothstep(vignette_radius, vignette_radius - 0.3, dist);
		vignette = mix(1.0, vignette, vignette_intensity);
		color *= vignette;
	}

	// 3. 色偏（用乘法色调，避免加法导致整体偏色）
	// 2008 暖黄：vec3(1.08, 1.02, 0.92)——轻微暖调
	// 2026 冷白：vec3(0.95, 0.98, 1.05)——轻微冷调
	color *= color_tint;

	// 4. 扫描线（仅 2008）
	if (scanline_intensity > 0.0 && scanline_frequency > 0.0) {
		float scanline = sin(UV.y * scanline_frequency) * 0.5 + 0.5;
		scanline = mix(1.0, scanline, scanline_intensity * 0.3);
		color *= scanline;
	}

	// 5. 柔焦（简单模糊采样）
	if (soft_focus > 0.0) {
		vec2 texel = SCREEN_PIXEL_SIZE * soft_focus * 2.0;
		vec3 blur = texture(screen_texture, UV + vec2(texel.x, 0.0)).rgb;
		blur += texture(screen_texture, UV - vec2(texel.x, 0.0)).rgb;
		blur += texture(screen_texture, UV + vec2(0.0, texel.y)).rgb;
		blur += texture(screen_texture, UV - vec2(0.0, texel.y)).rgb;
		blur /= 4.0;
		color = mix(color, blur, soft_focus * 0.5);
	}

	// 6. 饱和度调整
	float luminance = dot(color, vec3(0.299, 0.587, 0.114));
	color = mix(vec3(luminance), color, saturation);

	// 确保颜色在合法范围
	color = clamp(color, 0.0, 1.0);

	COLOR = vec4(color, 1.0);
}
