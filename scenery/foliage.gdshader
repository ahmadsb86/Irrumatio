shader_type spatial;
render_mode world_vertex_coords, diffuse_lambert_wrap, specular_disabled;

// Clay trees and bushes that move in the wind and glow against the sun.
// INSTANCE_CUSTOM (from plants.py): rgb = tint of the leaves, a = how much it gives way.

#include "wind.gdshaderinc"

uniform float flutter : hint_range(0.0, 0.3) = 0.055;
uniform float glow : hint_range(0.0, 3.0) = 1.0;

varying flat float leaf;

void vertex() {
	// Bark is the only colour with more blue than green, also where it is shaded.
	leaf = step(COLOR.b, COLOR.g);
	vec3 foot = MODEL_MATRIX[3].xyz;
	float gust = gust_at(foot.xz);
	float up = max(VERTEX.y - foot.y, 0.0);
	// By position only: the corners of neighbouring facets must stay together.
	float ripple = dot(VERTEX, vec3(1.3, 1.9, 1.1)) + TIME * 3.4;
	VERTEX += bend(foot.xz, up, gust, INSTANCE_CUSTOM.a);
	VERTEX += vec3(sin(ripple), 0.7 * sin(ripple * 1.3 + 1.0), cos(ripple * 0.9)) * flutter * leaf * (0.35 + gust);
	COLOR.rgb = to_linear(COLOR.rgb * mix(vec3(1.0), INSTANCE_CUSTOM.rgb, leaf));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * clay_light(NORMAL, LIGHT, VIEW, leaf * glow);
}
