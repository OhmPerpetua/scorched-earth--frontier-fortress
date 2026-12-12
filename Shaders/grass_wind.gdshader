shader_type spatial;

// Long grass swaying in the wind.
// No more discrete "arches": the wind is a continuous field covering the whole
// plane. Big gusts roll across the grass and ripple inside, like wind through
// wheat. Fine streaks stretched along the wind direction read as bent blades.
// Meant for a ground plane facing up (+Y).

group_uniforms grass;
uniform sampler2D grass_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform float texture_scale = 10.0;
uniform vec4 grass_color : source_color = vec4(0.2, 0.5, 0.2, 1.0);
uniform vec4 shadow_color : source_color = vec4(0.09, 0.28, 0.11, 1.0);      // grass bent away from the light
uniform vec4 highlight_color : source_color = vec4(0.62, 0.80, 0.38, 1.0);   // grass bent towards the light

group_uniforms wind;
uniform vec2 wind_direction = vec2(1.0, 0.0);              // world XZ direction the wind blows towards
uniform float wind_speed : hint_range(0.0, 10.0) = 2.0;    // world units per second
uniform float gust_scale : hint_range(0.005, 0.3) = 0.05;  // lower = bigger gusts
uniform float gust_stretch : hint_range(0.1, 1.0) = 0.35;  // lower = gusts wider across the wind
uniform float wave_coverage : hint_range(0.0, 1.0) = 0.35; // how much of the plane has waves (rest is calm grass)
uniform float ripple_frequency : hint_range(0.05, 4.0) = 0.8; // waves per world unit along the wind (higher = thinner)
uniform float ripple_irregularity : hint_range(0.0, 12.0) = 5.0;

group_uniforms blades;
uniform float blade_density : hint_range(0.2, 12.0) = 4.0;  // streaks per world unit across the wind
uniform float blade_length : hint_range(0.02, 1.0) = 0.1; // lower = longer streaks
uniform float blade_contrast : hint_range(0.0, 2.0) = 0.8;
uniform float detail_fade_start = 40.0;                    // streaks fade out with distance
uniform float detail_fade_end = 120.0;

group_uniforms lighting;
uniform float shadow_strength : hint_range(0.0, 1.0) = 0.6;
uniform float highlight_strength : hint_range(0.0, 1.0) = 0.55;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.5; // makes the waves catch the light, 0 = off

varying vec3 world_pos;

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

// Smooth gradient noise, 0..1 (centred on 0.5). Unlike value noise it has no
// flat patches or hard cell edges, which is what caused the cuts.
float gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	vec2 g00 = normalize(hash22(i) * 2.0 - 1.0 + 1e-4);
	vec2 g10 = normalize(hash22(i + vec2(1.0, 0.0)) * 2.0 - 1.0 + 1e-4);
	vec2 g01 = normalize(hash22(i + vec2(0.0, 1.0)) * 2.0 - 1.0 + 1e-4);
	vec2 g11 = normalize(hash22(i + vec2(1.0, 1.0)) * 2.0 - 1.0 + 1e-4);
	float n = mix(mix(dot(g00, f), dot(g10, f - vec2(1.0, 0.0)), u.x),
			mix(dot(g01, f - vec2(0.0, 1.0)), dot(g11, f - vec2(1.0, 1.0)), u.x), u.y);
	return clamp(n * 0.7 + 0.5, 0.0, 1.0);
}

// Each octave is rotated so the noise grid never lines up with the wind axes.
float fbm(vec2 p) {
	const mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += gnoise(p) * amp;
		p = rot * p * 2.03 + 17.0;
		amp *= 0.5;
	}
	return v / 0.875;
}

// x = across the wind, y = along the wind
vec2 to_wind_space(vec2 world_xz) {
	vec2 dir = normalize(wind_direction);
	return vec2(dot(world_xz, vec2(-dir.y, dir.x)), dot(world_xz, dir));
}

// 0..1 sway amount: 1 = blown towards the light, 0 = blown away
float sway(vec2 a, float t) {
	float travel = t * wind_speed;

	// Gust field, scrolling along the wind. Domain warp keeps it from looking regular.
	vec2 p = vec2(a.x * gust_scale * gust_stretch, (a.y - travel) * gust_scale);
	vec2 warp = vec2(fbm(p * 1.7 + 3.1), fbm(p * 1.7 + 7.9)) - 0.5;
	float gust = fbm(p + warp * 1.2);

	// Waves only exist inside gust patches, which are finite blobs: they fade in,
	// roll through and fade out. Outside a patch the grass is calm (0.5).
	float lo = mix(0.62, 0.40, wave_coverage);
	gust = smoothstep(lo, lo + 0.12, gust);

	// Ripples rolling downwind. Phase is bent by the warp so the crests curve.
	float phase = (a.y - travel * 1.4) * ripple_frequency + warp.x * ripple_irregularity;
	float ripple = sin(phase) * 0.5 + 0.5;

	return mix(0.5, ripple, gust);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 a = to_wind_space(world_pos.xz);
	float s = sway(a, TIME);

	vec3 tex = texture(grass_texture, UV * texture_scale).rgb;
	vec3 base = grass_color.rgb * tex;

	// Blade streaks: long thin noise, stretched along the wind and shifted sideways
	// by the sway so the blades look like they lean back and forth.
	float fade = 1.0 - smoothstep(detail_fade_start, detail_fade_end, length(VERTEX));
	vec2 q = vec2(a.x * blade_density + (s - 0.5) * 2.5,
			(a.y - TIME * wind_speed * 0.6) * blade_density * blade_length);
	float blades = gnoise(q) * 0.65 + gnoise(q * vec2(2.3, 1.7) + 9.0) * 0.35;
	float blade_term = (blades - 0.5) * blade_contrast * fade * 1.5;

	vec3 col = base;
	col = mix(col, shadow_color.rgb * tex, (1.0 - s) * (1.0 - s) * shadow_strength);
	col = mix(col, highlight_color.rgb * tex, s * s * highlight_strength * (0.6 + blades * 0.8));
	col *= 1.0 + blade_term * 0.6;

	// Waves catch the light: tilt the normal by the gradient of the sway.
	if (normal_strength > 0.0) {
		float e = 0.1;
		float sx = sway(to_wind_space(world_pos.xz + vec2(e, 0.0)), TIME);
		float sz = sway(to_wind_space(world_pos.xz + vec2(0.0, e)), TIME);
		vec3 n_world = normalize(vec3(-(sx - s) / e * normal_strength, 1.0, -(sz - s) / e * normal_strength));
		NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	}

	ALBEDO = col;
	ROUGHNESS = 0.8 - s * 0.15;
}
