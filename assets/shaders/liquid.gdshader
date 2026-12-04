shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx;

// One shader for every tide: water, lava, meltwater, acid.
uniform vec4 base_color : source_color = vec4(0.18, 0.55, 0.85, 0.82);
uniform vec4 foam_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float emission_strength = 0.0;
uniform float wave_height = 0.06;
uniform float wave_speed = 1.0;
uniform float roughness_value = 0.15;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	VERTEX.y += sin(world_pos.x * 0.9 + t * 1.3) * wave_height + cos(world_pos.z * 1.1 + t) * wave_height;
}

void fragment() {
	float t = TIME * wave_speed;
	float ripple = sin(world_pos.x * 2.3 + t * 2.0) * cos(world_pos.z * 2.1 - t * 1.6);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 col = base_color.rgb + ripple * 0.04;
	col = mix(col, foam_color.rgb, fresnel * 0.25);
	ALBEDO = col;
	ALPHA = base_color.a;
	ROUGHNESS = roughness_value;
	METALLIC = 0.0;
	EMISSION = base_color.rgb * emission_strength * (0.8 + ripple * 0.2);
}
