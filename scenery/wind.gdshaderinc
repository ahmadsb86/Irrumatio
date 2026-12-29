// The wind and the light in leaves, shared by foliage.gdshader and grass.gdshader.
// Both use world_vertex_coords: positions are in metres of the world.

const vec2 WIND = vec2(0.86, 0.51);

// 0 = calm, 1 = a gust: broad bands with crooked fronts that travel over the land.
float gust_at(vec2 at) {
	float along = dot(at, WIND);
	float across = dot(at, vec2(-WIND.y, WIND.x));
	float front = sin(along * 0.085 - TIME * 0.95 + 1.6 * sin(across * 0.045 + TIME * 0.07));
	float swell = sin(along * 0.031 - TIME * 0.41 + across * 0.022);
	return smoothstep(-0.7, 1.7, front + 0.7 * swell);
}

// How far the wind moves a point `up` metres above the foot of a plant.
vec3 bend(vec2 foot, float up, float gust, float give) {
	// The foot stands still and the top goes furthest, along a curve like a real stem's.
	float reach = give * up * up / (up + 3.0);
	float own = foot.x * 1.31 + foot.y * 0.77; // or a wood would nod as one
	float lean = 0.055 * gust + 0.018 * sin(TIME * (1.5 + 0.3 * sin(own * 3.7)) + own) * (0.4 + gust);
	float aside = 0.014 * sin(TIME * 1.1 + own * 2.3) * (0.4 + gust);
	vec2 push = (WIND * lean + vec2(-WIND.y, WIND.x) * aside) * reach;
	return vec3(push.x, -dot(push, push) / max(2.0 * up, 0.1), push.y);
}

// Vertex colours are picked colours, as in StandardMaterial3D's vertex_color_is_srgb.
vec3 to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

// The engine's own diffuse_lambert_wrap at roughness 1, so plants match clay.tres, plus
// sunlight that comes through leaves (`thin`, 0..1) towards whoever looks at the sun.
vec3 clay_light(vec3 normal, vec3 light, vec3 view, float thin) {
	float facing = dot(normal, light);
	float against = max(dot(-view, light), 0.0);
	float edge = 1.0 - abs(dot(normal, view));
	float through = against * against * (0.45 + 0.55 * edge) + 0.18 * max(-facing, 0.0);
	return vec3((facing + 1.0) * 0.25) / PI + thin * through * vec3(0.2, 0.135, 0.07);
}
