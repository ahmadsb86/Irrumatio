shader_type spatial;
render_mode world_vertex_coords, diffuse_lambert_wrap, specular_disabled;

// Grass, reeds and flowers: soft shaded, dark at the foot, and sinking into the ground
// far away, before their visibility_range ends.
// INSTANCE_CUSTOM (from plants.py): rgb = tint, a = how much it gives way.

#include "wind.gdshaderinc"

uniform float glow : hint_range(0.0, 3.0) = 0.4;
uniform float gone_from = 105.0;
uniform float gone_at = 135.0;
uniform float foot_dark : hint_range(0.0, 1.0) = 0.5;

varying flat float thin;

void vertex() {
	vec3 foot = MODEL_MATRIX[3].xyz;
	float up = max(VERTEX.y - foot.y, 0.0);
	float tip = clamp(up / length(MODEL_MATRIX[1].xyz), 0.0, 1.0);
	float gust = gust_at(foot.xz);
	VERTEX = mix(foot, VERTEX, smoothstep(gone_at, gone_from, distance(CAMERA_POSITION_WORLD, foot)));
	VERTEX += bend(foot.xz, up, gust, INSTANCE_CUSTOM.a);
	// Blades lit one by one would glitter: mostly they take the light of the ground.
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.6));
	// A gust lays the blades over and their pale side shows, a wave that runs over a field.
	COLOR.rgb = to_linear(COLOR.rgb * INSTANCE_CUSTOM.rgb) * mix(1.0 - foot_dark, 0.88 + 0.4 * gust, tip);
	thin = tip * glow;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * clay_light(NORMAL, LIGHT, VIEW, thin);
}
