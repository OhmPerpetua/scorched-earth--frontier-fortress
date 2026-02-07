shader_type spatial;
render_mode unshaded, cull_front;

// Outline shader - renders a scaled-up version of the mesh behind the original
// Uses uniform scaling from center to avoid gaps at corners/edges

uniform sampler2D texture_albedo : source_color, filter_linear_mipmap_anisotropic;
uniform float texture_scale = 2.0;
uniform vec4 outline_color : source_color = vec4(0.2, 0.8, 1.0, 1.0);
uniform float outline_scale : hint_range(1.0, 2.0) = 1.05;
uniform float pulse_speed : hint_range(0.0, 5.0) = 2.0;
uniform float pulse_amount : hint_range(0.0, 1.0) = 0.3;

// Triplanar function to map texture around mesh
vec4 triplanar_texture(sampler2D p_sampler, vec3 p_weights, vec3 p_triplanar_pos) {
	vec4 samp = vec4(0.0);
	samp += texture(p_sampler, p_triplanar_pos.xy) * p_weights.z;
	samp += texture(p_sampler, p_triplanar_pos.xz) * p_weights.y;
	samp += texture(p_sampler, p_triplanar_pos.zy) * p_weights.x;
	return samp;
}

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	// Scale vertices uniformly from center - keeps mesh connected
	VERTEX *= outline_scale;
	
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 triplanar_pos = v_world_pos * texture_scale;
	vec3 weights = abs(v_world_normal);
	weights /= weights.x + weights.y + weights.z;
	
	vec4 col = triplanar_texture(texture_albedo, weights, triplanar_pos);
	
	// Pulsing glow effect
	float pulse = sin(TIME * pulse_speed) * 0.5 + 0.5;
	float alpha = outline_color.a * (1.0 - pulse_amount + pulse * pulse_amount);
	
	// Blend texture with outline color
	ALBEDO = mix(col.rgb, outline_color.rgb, 0.5);
	ALPHA = alpha;
}