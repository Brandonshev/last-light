shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx, depth_draw_never;

// One shader for every tide: water, lava, meltwater, acid.
uniform vec4 base_color : source_color = vec4(0.18, 0.55, 0.85, 0.82);
uniform vec4 deep_color : source_color = vec4(0.05, 0.2, 0.45, 0.92);
uniform vec4 foam_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float emission_strength = 0.0;
uniform float foam_width = 0.16;
uniform float wave_height = 0.06;
uniform float wave_speed = 1.0;
uniform float roughness_value = 0.15;
uniform float danger = 0.0;           // 0..1 pulses the shoreline when the tide is close
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	VERTEX.y += sin(world_pos.x * 0.9 + t * 1.3) * wave_height + cos(world_pos.z * 1.1 + t) * wave_height;
}

void fragment() {
	float t = TIME * wave_speed;
	// How far below the surface is the terrain behind this pixel?
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	behind.xyz /= behind.w;
	float depth = clamp(VERTEX.z - behind.z, 0.0, 10.0);

	float ripple = sin(world_pos.x * 2.3 + t * 2.0) * cos(world_pos.z * 2.1 - t * 1.6);
	float deep = smoothstep(0.05, 1.2, depth);
	vec3 col = mix(base_color.rgb, deep_color.rgb, deep) + ripple * 0.035;
	// Animated foam band where the liquid meets the land.
	float band = foam_width * (1.0 + 0.25 * sin(t * 3.0 + world_pos.x * 1.7 + world_pos.z * 1.3));
	float foam = 1.0 - smoothstep(0.0, band, depth);
	foam *= 0.55 + 0.25 * step(0.0, ripple);
	vec3 foam_col = mix(foam_color.rgb, vec3(1.0, 0.25, 0.15), danger * (0.5 + 0.5 * sin(TIME * 8.0)));
	col = mix(col, foam_col, foam);
	// A thin, bright glowing line exactly where the liquid touches a tile.
	float edge = 1.0 - smoothstep(0.0, 0.045, depth);
	// Glints that drift across the surface.
	float glint = pow(max(0.0, sin(world_pos.x * 3.1 + t * 1.7) * sin(world_pos.z * 2.7 - t * 1.3)), 80.0);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	col = mix(col, foam_color.rgb, fresnel * 0.2);
	ALBEDO = col;
	ALPHA = clamp(mix(base_color.a, deep_color.a, deep) + foam * 0.3, 0.0, 1.0);
	ROUGHNESS = roughness_value;
	EMISSION = col * emission_strength * (0.8 + ripple * 0.2) + foam_col * foam * (emission_strength * 0.6 + danger * 0.8)
		+ foam_col * edge * (0.55 + emission_strength * 0.5 + danger * 0.6) + foam_color.rgb * glint * 0.15;
}
