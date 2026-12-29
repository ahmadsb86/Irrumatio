// The clay clouds. Unshaded: a cloud is too far for the real lights to matter, and its
// colours have to stay quieter than the players whatever the sun is set to. Every colour is
// worked out once a corner, all three corners of a facet agree, so a pixel costs nothing.
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

uniform vec3 to_sun = vec3(0.312, 0.407, -0.858);
uniform vec3 lit : source_color = vec3(1.0, 0.8, 0.65);
uniform vec3 side : source_color = vec3(0.87, 0.55, 0.49);
uniform vec3 under : source_color = vec3(0.55, 0.32, 0.43);
// What clouds melt into: the sky's own horizon and middle colours.
uniform vec3 haze_low : source_color = vec3(1.0, 0.62, 0.38);
uniform vec3 haze_high : source_color = vec3(0.94, 0.53, 0.41);
uniform vec3 glow : source_color = vec3(1.0, 0.86, 0.6);
uniform float haze_near = 180.0;
uniform float haze_far = 460.0;

varying flat vec3 tint;

void vertex() {
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 middle = MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD;
	float away = length(middle);
	vec3 look = middle / away;
	float height = COLOR.r;  // of the facet in its cloud, 0 at the flat bottom

	vec3 c = mix(side, lit, smoothstep(-0.1, 0.85, dot(n, to_sun) + 0.25 * n.y));
	c = mix(c, under, smoothstep(0.35, -0.55, n.y) * (1.0 - 0.6 * height));
	float melt = mix(0.36, 0.66, smoothstep(haze_near, haze_far, away));
	melt += 0.08 * (1.0 - smoothstep(0.0, 0.45, height));
	vec3 haze = mix(haze_low, haze_high, smoothstep(0.0, 0.32, look.y));
	float near_sun = max(dot(look, to_sun), 0.0);
	haze += glow * (0.34 * pow(near_sun, 5.0) + 0.3 * pow(near_sun, 40.0));
	tint = mix(c, haze, melt);
}

void fragment() {
	ALBEDO = tint;
}
