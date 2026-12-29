// Everything in the land below the arena. It is only a backdrop, so it is kept quiet: its
// colours are drawn toward one another, its facets catch the light more evenly, and a
// haze lies over it even close by, as if seen from high up. Only the land wears this, so
// floors, ramps and players far away stay as sharp and strong as near ones, which a blur
// or thicker fog for the whole picture could not do. All worked out once a corner: a
// pixel costs no more than plain clay.
shader_type spatial;
render_mode diffuse_lambert_wrap, specular_disabled;

uniform float glow : hint_range(0.0, 1.0) = 0.0;  // how much shines by itself (water, caves)
uniform float fade : hint_range(0.0, 1.0) = 0.18;  // colour taken out
uniform float flatten : hint_range(0.0, 1.0) = 0.45;  // facets turned toward the sky
uniform float veil : hint_range(0.0, 1.0) = 0.24;  // haze over the nearest ground
uniform vec3 veil_colour : source_color = vec3(0.56, 0.62, 0.56);

// The same as the fog in models/golden_hour.tres, so the mountains melt into the sky.
uniform vec3 haze : source_color = vec3(1.0, 0.617, 0.413);
uniform float haze_strength = 1.104;
uniform float haze_begin = 20.0;
uniform float haze_end = 615.0;
uniform float haze_curve = 0.6;

varying vec4 air;

void vertex() {
	vec3 c = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	COLOR.rgb = mix(c, vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), fade);

	vec3 up = normalize(transpose(mat3(MODEL_MATRIX)) * vec3(0.0, 1.0, 0.0));
	NORMAL = normalize(mix(normalize(NORMAL), up, flatten));

	float away = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float far = pow(smoothstep(haze_begin, haze_end, away), haze_curve);
	float all = 1.0 - (1.0 - far) * (1.0 - veil);
	air = vec4(mix(veil_colour, haze * haze_strength, far / max(all, 0.001)), all);
}

void fragment() {
	ALBEDO = COLOR.rgb * (1.0 - glow);
	EMISSION = COLOR.rgb * glow;
	ROUGHNESS = 1.0;
	FOG = air;
}
