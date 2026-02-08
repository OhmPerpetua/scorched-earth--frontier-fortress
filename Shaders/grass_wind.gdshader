shader_type spatial;

// Grass texture
uniform sampler2D grass_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 grass_color : source_color = vec4(0.2, 0.5, 0.2, 1.0);
uniform vec4 arch_color : source_color = vec4(0.75, 0.85, 0.65, 1.0);

// Arch settings
uniform float move_speed = 2.0;
uniform float arch_intensity = 0.5;
uniform vec2 move_direction = vec2(1.0, 0.0);  // Direction arches move (opposing tip)

// Arch shape
uniform float arch_spacing = 12.0;    // Distance between arch rows
uniform float arch_curvature = 0.15;  // How curved the arch is
uniform float arch_thickness = 0.08;  // Base thickness of the arch
uniform float arch_width = 20.0;      // Width of individual arches
uniform float horizontal_spacing = 25.0;  // Distance between arches horizontally

// Randomization
uniform float deform_amount = 2.0;    // Horizontal deformation strength
uniform float deform_scale = 0.3;     // Scale of deformation noise

// Texture tiling
uniform float texture_scale = 10.0;

varying vec3 world_pos;

// Hash functions for randomization
float hash(float p) {
    return fract(sin(p * 127.1) * 43758.5453);
}

float hash2(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Smooth noise for deformation
float noise(float p) {
    float i = floor(p);
    float f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(hash(i), hash(i + 1.0), f);
}

// 2D noise
float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    
    float a = hash2(i);
    float b = hash2(i + vec2(1.0, 0.0));
    float c = hash2(i + vec2(0.0, 1.0));
    float d = hash2(i + vec2(1.0, 1.0));
    
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Single arch function
// Returns intensity at position, arch_id is for unique randomization
float singleArch(vec2 pos, float arch_y_center, float arch_id, float time) {
    // Random properties for this arch
    float rand1 = hash(arch_id * 17.3);
    float rand2 = hash(arch_id * 31.7);
    float rand3 = hash(arch_id * 53.1);
    
    // Randomize arch width for each instance
    float this_arch_width = arch_width * (0.6 + rand1 * 0.8);
    
    // Randomize x offset so arches don't align perfectly
    float x_offset = (rand2 - 0.5) * arch_spacing * 2.0;
    
    // Randomize curvature slightly
    float this_curvature = arch_curvature * (0.7 + rand3 * 0.6);
    
    // Position relative to arch center
    float local_x = pos.x + x_offset;
    
    // Add deformation along horizontal axis (waviness)
    float deform = (noise(local_x * deform_scale + arch_id * 10.0) - 0.5) * deform_amount;
    deform += (noise(local_x * deform_scale * 2.3 + arch_id * 20.0) - 0.5) * deform_amount * 0.5;
    
    // Calculate arch curve: parabola shape curving toward movement
    // The tip points opposite to movement direction
    float normalized_x = local_x / this_arch_width;
    
    // Only render within arch width
    if (abs(normalized_x) > 1.0) return 0.0;
    
    // Parabola: curves up in the middle, down at edges
    // The arch tip points backward (opposite to move_direction)
    float arch_curve = (1.0 - normalized_x * normalized_x) * this_curvature * arch_spacing;
    
    // Y position of the arch spine at this X
    float arch_spine_y = arch_y_center + arch_curve + deform;
    
    // Distance from current position to the arch spine
    float dist_to_spine = abs(pos.y - arch_spine_y);
    
    // Thickness varies: thicker in middle, thinner at ends
    // Uses smooth falloff based on normalized_x position
    float thickness_factor = 1.0 - normalized_x * normalized_x;  // 1 at center, 0 at edges
    thickness_factor = pow(thickness_factor, 0.5);  // Adjust curve
    float current_thickness = arch_thickness * arch_spacing * thickness_factor;
    
    // Smooth edge falloff
    float arch_value = 1.0 - smoothstep(current_thickness * 0.5, current_thickness, dist_to_spine);
    
    // Fade out at the ends of the arch for smooth tips
    float end_fade = smoothstep(0.0, 0.2, 1.0 - abs(normalized_x));
    arch_value *= end_fade;
    
    return arch_value;
}

void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
    vec2 world_uv = world_pos.xz;
    
    // Sample grass texture
    vec2 tiled_uv = UV * texture_scale;
    vec4 tex_color = texture(grass_texture, tiled_uv);
    vec3 base_color = grass_color.rgb * tex_color.rgb;
    
    // Transform coordinates to align with movement direction
    vec2 move_dir = normalize(move_direction);
    vec2 perp_dir = vec2(-move_dir.y, move_dir.x);
    
    // Project world position onto movement axes
    float along_move = dot(world_uv, move_dir);
    float across_move = dot(world_uv, perp_dir);
    
    vec2 aligned_pos = vec2(across_move, along_move);
    
    // Moving offset - arches move in move_direction (tips point opposite)
    float time_offset = TIME * move_speed;
    aligned_pos.y -= time_offset;
    
    // Calculate which row of arches we're near
    float row = floor(aligned_pos.y / arch_spacing);
    
    // Accumulate arch contributions (check nearby rows to avoid cutoff)
    float total_arch = 0.0;
    
    for (float r = -1.0; r <= 1.0; r += 1.0) {
        float current_row = row + r;
        float row_y = current_row * arch_spacing + arch_spacing * 0.5;
        
        // Multiple arches per row with different offsets
        for (float a = 0.0; a < 3.0; a += 1.0) {
            float arch_id = current_row * 7.0 + a * 13.0;
            
            // Stagger arches within the row - spread further apart on z axis
            float stagger_x = (hash(arch_id + 100.0) - 0.5) * horizontal_spacing * 13.0;
            float stagger_y = (hash(arch_id + 200.0) - 0.5) * arch_spacing * 0.3;
            
            vec2 arch_pos = aligned_pos - vec2(stagger_x, stagger_y);
            
            float arch_val = singleArch(arch_pos, row_y, arch_id, TIME);
            
            // Prevent overlap: use max instead of add
            total_arch = max(total_arch, arch_val);
        }
    }
    
    // Clamp final value
    total_arch = clamp(total_arch, 0.0, 1.0);
    
    // Mix colors
    vec3 final_color = mix(base_color, arch_color.rgb, total_arch * arch_intensity);
    
    ALBEDO = final_color;
    ROUGHNESS = 0.75 - total_arch * 0.1;
}
