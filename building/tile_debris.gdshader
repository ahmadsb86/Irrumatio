// TileDebris's flight: a broken tile's pieces start exactly where the tile was, are
// knocked away, tumble, land on the floor below if there is one, and shrink to nothing.
shader_type spatial;
render_mode world_vertex_coords, specular_disabled, diffuse_lambert_wrap, shadows_disabled;

instance uniform float age = 0.0;
// Which way the blow went, times how hard (m/s).
instance uniform vec3 blow = vec3(0.0);
// Metres down to the floor under the tile.
instance uniform float drop = 99.0;
instance uniform vec3 dye : source_color = vec3(1.0);
uniform float life = 0.6;

const float GRAVITY = 12.0;
const float DRAG = 1.4;
const float OUTWARD = 2.1;
const float UPWARD = 1.5;
const float SPIN = 9.0;
const float HOP = 0.28;
const float REST = 0.05;
const float NO_FLOOR = 20.0;
const float SHRINKS_FROM = 0.45;

mat3 turn(vec3 axis, float angle) {
	float s = sin(angle);
	float c = cos(angle);
	vec3 t = axis * (1.0 - c);
	return mat3(
		vec3(t.x * axis.x + c, t.x * axis.y + s * axis.z, t.x * axis.z - s * axis.y),
		vec3(t.y * axis.x - s * axis.z, t.y * axis.y + c, t.y * axis.z + s * axis.x),
		vec3(t.z * axis.x + s * axis.y, t.z * axis.y - s * axis.x, t.z * axis.z + c));
}

float chance(float number, float which) {
	return fract(sin(number * 91.7 + which * 47.3) * 4375.85);
}

float slowed(float t) {
	return (1.0 - exp(-DRAG * t)) / DRAG;
}

void vertex() {
	float t = clamp(age, 0.0, life);
	float number = CUSTOM0.w;
	vec3 middle = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	vec3 out_of = middle - (MODEL_MATRIX * vec4(0.0, -0.05, 0.0, 1.0)).xyz;
	// Pieces near the blow fly fastest.
	float near = 1.0 - smoothstep(0.0, 0.6, length(out_of));
	vec3 speed = normalize(out_of + vec3(0.001)) * OUTWARD * mix(0.55, 1.15, chance(number, 1.0));
	speed += blow * mix(0.5, 1.2, near) * mix(0.8, 1.2, chance(number, 2.0));
	speed.y += UPWARD * (chance(number, 3.0) - 0.25);
	vec3 way = vec3(speed.x * slowed(t), speed.y * t - 0.5 * GRAVITY * t * t, speed.z * slowed(t));
	float turned = t;
	float fall = max(drop - REST, 0.0);
	if (fall < NO_FLOOR && drop > 0.2) {
		float down = sqrt(max(speed.y * speed.y + 2.0 * GRAVITY * fall, 0.0));
		float lands = (speed.y + down) / GRAVITY;
		if (t > lands) {
			float still = min(t - lands, 2.0 * HOP * down / GRAVITY);
			float sofar = slowed(lands) + still * 0.4;
			way = vec3(speed.x * sofar, -fall + max(HOP * down * still - 0.5 * GRAVITY * still * still, 0.0), speed.z * sofar);
			turned = lands + still * 0.5;
		}
	}
	vec3 axis = normalize(cross(vec3(0.0, 1.0, 0.0), speed) + vec3(0.1, chance(number, 4.0) - 0.5, 0.13));
	mat3 rolled = turn(axis, SPIN * mix(0.4, 1.3, chance(number, 5.0)) * turned);
	float going = clamp((t / life - SHRINKS_FROM) / (1.0 - SHRINKS_FROM), 0.0, 1.0);
	// A hair smaller at once, so the cracks open on the first frame.
	float size = (1.0 - going * going) * mix(1.0, 0.88, clamp(t / 0.05, 0.0, 1.0));
	VERTEX = middle + way + rolled * (VERTEX - middle) * size;
	NORMAL = rolled * NORMAL;
}

void fragment() {
	ALBEDO = COLOR.rgb * dye;
	ROUGHNESS = 1.0;
}
