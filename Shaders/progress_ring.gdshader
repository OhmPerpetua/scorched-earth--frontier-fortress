shader_type spatial;
// Circular "loading" ring that always faces the camera and draws on top of the scene.
// progress 0..1 fills the ring clockwise, starting at 12 o'clock.
render_mode unshaded, cull_disabled, depth_test_disabled, blend_mix;

uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 fill_color : source_color = vec4(0.45, 0.9, 0.5, 1.0);
uniform vec4 track_color : source_color = vec4(0.12, 0.12, 0.12, 0.85);
uniform float inner_radius = 0.34;
uniform float outer_radius = 0.48;
uniform float backdrop_alpha = 0.45;

void vertex() {
	// Face the camera, but keep the node's position and scale.
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	mat4 face_camera = mat4(
		INV_VIEW_MATRIX[0] * scale.x,
		INV_VIEW_MATRIX[1] * scale.y,
		INV_VIEW_MATRIX[2] * scale.z,
		MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * face_camera;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = UV - vec2(0.5);
	float r = length(p);

	// 0 at 12 o'clock, growing clockwise to 1
	float a = atan(p.x, -p.y);
	float t = (a < 0.0 ? a + TAU : a) / TAU;

	float edge = 0.012;
	float ring = smoothstep(inner_radius - edge, inner_radius + edge, r)
		* (1.0 - smoothstep(outer_radius - edge, outer_radius + edge, r));
	float disc = (1.0 - smoothstep(inner_radius - edge, inner_radius, r)) * backdrop_alpha;

	vec4 col = mix(track_color, fill_color, step(t, progress));
	ALBEDO = mix(vec3(0.0), col.rgb, ring);
	ALPHA = max(col.a * ring, disc);
}
