shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;

// --- Shape ---
uniform float curvature : hint_range(0.0, 0.5) = 0.12;
uniform float corner_rounding : hint_range(0.0, 0.2) = 0.04;

// --- Chromatic aberration ---
uniform float aberration : hint_range(0.0, 0.02) = 0.0015;

// --- Scanlines ---
uniform float scanline_intensity : hint_range(0.0, 1.0) = 0.35;
uniform float scanline_count : hint_range(100.0, 1500.0) = 400.0;

// --- Vignette ---
uniform float vignette_strength : hint_range(0.0, 2.0) = 0.6;

// --- Blur (hides sharp edges). Value is in pixels at 1080p, scales with resolution. ---
uniform float blur_radius : hint_range(0.0, 4.0) = 1.5;

// --- Look ---
uniform float brightness : hint_range(0.5, 2.0) = 1.05;
uniform float noise_intensity : hint_range(0.0, 0.2) = 0.02;
uniform float flicker_intensity : hint_range(0.0, 0.2) = 0.0;

// --- Border ---
uniform vec3 mask_color : source_color = vec3(0.0, 0.0, 0.0);


// Barrel-distort UVs toward the corners.
vec2 curve_uv(vec2 uv, float amount) {
	vec2 c = uv - 0.5;
	return uv + c * dot(c, c) * amount;
}

// Sample the screen with RGB channels offset radially (CRT fringe).
vec3 sample_aberrated(vec2 uv, vec2 ab) {
	return vec3(
		texture(screen_texture, uv + ab).r,
		texture(screen_texture, uv).g,
		texture(screen_texture, uv - ab).b
	);
}

// 5-tap cross blur combined with chromatic aberration. Cheap but soft.
vec3 sample_blurred(vec2 uv, vec2 texel, float radius) {
	vec2 cc = uv - 0.5;
	vec2 ab = cc * length(cc) * aberration;
	vec2 t  = texel * radius;

	vec3 c  = sample_aberrated(uv, ab)                  * 0.28;
	c      += sample_aberrated(uv + vec2(t.x, 0.0), ab) * 0.18;
	c      += sample_aberrated(uv - vec2(t.x, 0.0), ab) * 0.18;
	c      += sample_aberrated(uv + vec2(0.0, t.y), ab) * 0.18;
	c      += sample_aberrated(uv - vec2(0.0, t.y), ab) * 0.18;
	return c;
}

void fragment() {
	vec2 screen_uv = SCREEN_UV;
	vec2 uv = curve_uv(screen_uv, curvature);

	vec2 screen_px = vec2(textureSize(screen_texture, 0));
	vec2 texel     = 1.0 / screen_px;

	// Blur radius scales with resolution so 1080p tuning looks consistent at 4K.
	float res_scale = max(screen_px.y / 1080.0, 0.5);
	float scaled_blur = blur_radius * res_scale;

	// Anything the curve pushed off-screen becomes border.
	bool inside = uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0;

	vec3 color = vec3(0.0);
	if (inside) {
		color = sample_blurred(uv, texel, scaled_blur);
	}

	// Scanlines
	float scanline = sin(uv.y * scanline_count * 3.14159265) * 0.5 + 0.5;
	color *= mix(1.0, scanline, scanline_intensity);

	// Vignette
	vec2 vc = screen_uv - 0.5;
	color *= clamp(1.0 - dot(vc, vc) * vignette_strength * 2.0, 0.0, 1.0);

	// Brightness
	color *= brightness;

	// Temporal noise
	float noise = fract(sin(dot(uv * screen_px + TIME * 60.0, vec2(12.9898, 78.233))) * 43758.5453);
	color += (noise - 0.5) * noise_intensity;

	// Flicker
	color *= 1.0 - flicker_intensity * (0.5 + 0.5 * sin(TIME * 60.0));

	// Rounded corners mask
	vec2 cc = screen_uv - 0.5;
	vec2 corner_dist = abs(cc) - (0.5 - corner_rounding);
	float corner_mask = 1.0 - smoothstep(-0.005, 0.005, length(max(corner_dist, 0.0)));

	// Soft fade at the curved border (hides the "cut" line)
	float edge = 0.015;
	float ex = smoothstep(0.0, edge, uv.x) * (1.0 - smoothstep(1.0 - edge, 1.0, uv.x));
	float ey = smoothstep(0.0, edge, uv.y) * (1.0 - smoothstep(1.0 - edge, 1.0, uv.y));

	float mask = corner_mask * ex * ey;
	COLOR = vec4(mix(mask_color, color, mask), 1.0);
}
