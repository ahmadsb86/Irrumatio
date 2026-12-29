// The round puffs covering a smoke cloud (SmokePuffs): cream where the sun falls,
// lilac in the shade and in the creases between them. Each turns and swells slowly
// at its own time, never past the cloud's own reach.
//   INSTANCE_CUSTOM.x   a number of its own, 0..1
//   INSTANCE_CUSTOM.y   1 for a puff, 0 for the solid block under them
shader_type spatial;
render_mode specular_disabled, diffuse_lambert_wrap;

uniform vec3 cream : source_color = vec3(1.0, 0.93, 0.83);
uniform float brightness = 0.5;
uniform vec3 shade_glow : source_color = vec3(0.63, 0.61, 0.77);
uniform vec3 crease : source_color = vec3(0.86, 0.79, 0.9);
// The solid block's half size and how far the puffs get out (metres).
uniform float block = 0.75;
uniform float reach = 0.87;
uniform float shrink = 0.05;
uniform float pace = 0.5;

// Undoes the cloud's place and size (one for each cloud).
instance uniform vec3 to_cloud = vec3(0.0);
instance uniform float cloud_scale = 1.0;

varying vec3 at;
varying float tone;

void vertex() {
	float own = INSTANCE_CUSTOM.x;
	float when = TIME * pace * mix(0.7, 1.3, own) + own * 41.0 + dot(to_cloud, vec3(1.7, 2.3, 1.1));
	float angle = 0.35 * sin(when * 0.6) * INSTANCE_CUSTOM.y;
	mat3 turned = mat3(vec3(cos(angle), 0.0, -sin(angle)), vec3(0.0, 1.0, 0.0), vec3(sin(angle), 0.0, cos(angle)));
	VERTEX = turned * VERTEX * (1.0 - shrink * INSTANCE_CUSTOM.y * (0.5 + 0.5 * sin(when)));
	// Halfway to a ball's own normals: soft, with the facets still showing.
	NORMAL = normalize(mix(turned * NORMAL, normalize(VERTEX), 0.3 * INSTANCE_CUSTOM.y));
	// Where it is in the cloud, whatever the cloud's size right now.
	at = ((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - to_cloud) / cloud_scale;
	tone = mix(0.95, 1.03, fract(own * 7.0));
}

void fragment() {
	vec3 side = abs(at);
	float out_of = smoothstep(block - 0.02, reach - 0.02, max(side.x, max(side.y, side.z)));
	vec3 dye = mix(crease, vec3(1.0), out_of) * tone;
	ALBEDO = cream * dye * brightness;
	EMISSION = shade_glow * dye * 0.86;
	ROUGHNESS = 1.0;
}
