// SmokeCloud's look: matte clay puffs, cream where the sun falls and lilac in the
// shade, slowly swelling. Drawn from both sides: from inside it is a flat, calm
// cream that no light or shadow touches, so a camera in the cloud sees only cloud.
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert_wrap;

// Under full, or the sun would burn the facets out to one white.
uniform float brightness = 0.5;
// Lifts the shaded side off the floors' purple.
uniform vec3 shade_glow : source_color = vec3(0.63, 0.61, 0.77);
uniform vec3 inside_low : source_color = vec3(0.86, 0.79, 0.8);
uniform vec3 inside_high : source_color = vec3(0.96, 0.89, 0.8);
// How much the puffs swell, as a share of their distance from the middle. Only
// outwards, so the box stays filled.
uniform float swell = 0.03;
uniform float swell_speed = 0.55;

void vertex() {
	// Bulges roll slowly over the cloud, each cloud at its own time.
	float when = TIME * swell_speed + dot(MODEL_MATRIX[3].xyz, vec3(1.7, 2.3, 1.1));
	float wave = sin(VERTEX.x * 4.5 + when) * sin(VERTEX.z * 4.1 - when * 0.8) * 0.6;
	wave += sin(VERTEX.y * 5.0 - when * 1.3 + VERTEX.x * 2.0) * 0.4;
	VERTEX *= 1.0 + swell * (0.5 + 0.5 * wave);
	// Painted twice as light as they should look, like the teleport shapes.
	COLOR.rgb = pow(COLOR.rgb, vec3(4.4));
}

void fragment() {
	ROUGHNESS = 1.0;
	if (FRONT_FACING) {
		ALBEDO = COLOR.rgb * brightness;
		EMISSION = shade_glow * COLOR.r;
	} else {
		vec3 world_view = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		ALBEDO = vec3(0.0);
		EMISSION = mix(inside_low, inside_high, 0.5 - 0.5 * world_view.y);
	}
}
