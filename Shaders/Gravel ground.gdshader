shader_type spatial;

// Gravel/Concrete ground shader - covers buildable area, hides grass

uniform vec3 base_color : source_color = vec3(0.45, 0.42, 0.38);
uniform vec3 dark_color : source_color = vec3(0.3, 0.28, 0.25);
uniform vec3 light_color : source_color = vec3(0.55, 0.52, 0.48);
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float noise_scale : hint_range(1.0, 100.0) = 25.0;
uniform float gravel_scale : hint_range(1.0, 50.0) = 15.0;
uniform float edge_softness : hint_range(0.0, 5.0) = 0.5;

// Hash function for noise
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Value noise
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

// Fractal brownian motion for more natural look
float fbm(vec2 p, int octaves) {
	float value = 0.0;
	float amplitude = 0.5;
	float frequency = 1.0;
	
	for (int i = 0; i < octaves; i++) {
		value += amplitude * noise(p * frequency);
		amplitude *= 0.5;
		frequency *= 2.0;
	}
	return value;
}

// Voronoi for gravel pebble effect
float voronoi(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	
	float min_dist = 1.0;
	
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 neighbor = vec2(float(x), float(y));
			vec2 point = hash(i + neighbor) * vec2(hash(i + neighbor + vec2(5.0, 3.0)));
			vec2 diff = neighbor + point - f;
			float dist = length(diff);
			min_dist = min(min_dist, dist);
		}
	}
	return min_dist;
}

void fragment() {
	vec2 world_uv = (UV * 2.0 - 1.0);
	vec2 scaled_uv = world_uv * noise_scale;
	vec2 gravel_uv = world_uv * gravel_scale;
	
	// Base noise for color variation
	float base_noise = fbm(scaled_uv, 4);
	
	// Gravel/pebble pattern
	float gravel = voronoi(gravel_uv);
	float gravel_detail = voronoi(gravel_uv * 2.5);
	
	// Combine for final variation
	float variation = base_noise * 0.6 + gravel * 0.25 + gravel_detail * 0.15;
	
	// Mix colors based on variation
	vec3 color = base_color;
	color = mix(dark_color, color, smoothstep(0.2, 0.5, variation));
	color = mix(color, light_color, smoothstep(0.6, 0.9, variation));
	
	// Add subtle specks
	float specks = step(0.92, hash(floor(gravel_uv * 8.0)));
	color = mix(color, light_color * 1.2, specks * 0.3);
	
	// Dark crevices between pebbles
	float crevice = smoothstep(0.0, 0.15, gravel);
	color = mix(dark_color * 0.7, color, crevice);
	
	ALBEDO = color;
	ROUGHNESS = roughness + (1.0 - gravel) * 0.1;
	METALLIC = 0.0;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
