// ClayBurst's look and flight: every bit works out by itself where it is `age`
// seconds after the burst, so a burst costs the processor one number a frame.
// Bits come and go by growing and shrinking, never by fading: they stay solid clay.
//   INSTANCE_CUSTOM.xyz  its speed as it sets off (m/s)
//   INSTANCE_CUSTOM.w    how long it lives (seconds)
//   COLOR.rgb            its colour (linear light)
//   COLOR.a              `falls`: metres down to the floor under it; else its birth (seconds)
shader_type spatial;
render_mode world_vertex_coords, specular_disabled, diffuse_lambert_wrap, shadows_disabled;

instance uniform float age = 0.0;
// 1: drops, lands and hops once. 0: slows down in the air.
uniform float falls = 1.0;
uniform float gravity = 11.0;
uniform float drag = 0.0;
uniform float spin = 11.0;
// Share of its life it grows for, and the share after which it shrinks.
uniform float grown_by = 0.0;
uniform float shrinks_from = 0.55;
// Its own light, so the side away from the sun keeps its colour.
uniform float glow = 0.3;

const float HOP = 0.32;
const float NO_FLOOR = 20.0;
// A bit lies this far into the air above its floor.
const float REST = 0.015;

mat3 turn(vec3 axis, float angle) {
	float s = sin(angle);
	float c = cos(angle);
	vec3 t = axis * (1.0 - c);
	return mat3(
		vec3(t.x * axis.x + c, t.x * axis.y + s * axis.z, t.x * axis.z - s * axis.y),
		vec3(t.y * axis.x - s * axis.z, t.y * axis.y + c, t.y * axis.z + s * axis.x),
		vec3(t.z * axis.x + s * axis.y, t.z * axis.y - s * axis.x, t.z * axis.z + c));
}

float chance(vec3 from) {
	return fract(sin(dot(from, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	vec3 speed = INSTANCE_CUSTOM.xyz;
	float life = max(INSTANCE_CUSTOM.w, 0.001);
	float t = falls > 0.5 ? age : age - COLOR.a;
	float share = t / life;
	float size = 0.0;
	if (share >= 0.0 && share < 1.0) {
		float coming = grown_by > 0.0 ? clamp(share / grown_by, 0.0, 1.0) : 1.0;
		float going = clamp((share - shrinks_from) / (1.0 - shrinks_from), 0.0, 1.0);
		size = (1.0 - pow(1.0 - coming, 3.0)) * (1.0 - going * going);
	}
	t = clamp(t, 0.0, life);
	float slowed = drag > 0.0 ? (1.0 - exp(-drag * t)) / drag : t;
	vec3 way = vec3(speed.x * slowed, 0.0, speed.z * slowed);
	float turned = slowed;
	if (falls > 0.5) {
		way.y = speed.y * t - 0.5 * gravity * t * t;
		float drop = max(COLOR.a - REST, 0.0);
		if (drop < NO_FLOOR) {
			float down = sqrt(speed.y * speed.y + 2.0 * gravity * drop);
			float lands = (speed.y + down) / gravity;
			if (t > lands) {
				float after = t - lands;
				float hop = 2.0 * HOP * down / gravity;
				float still = min(after, hop);
				float sofar = (drag > 0.0 ? (1.0 - exp(-drag * lands)) / drag : lands) + still * 0.4;
				way = vec3(speed.x * sofar, -drop + max(HOP * down * still - 0.5 * gravity * still * still, 0.0), speed.z * sofar);
				turned = sofar;
			}
		}
	} else {
		way.y = speed.y * slowed - 0.5 * gravity * t * t;
	}
	vec3 middle = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(speed.yzx + vec3(0.31, 0.17, -0.23));
	mat3 rolled = turn(axis, spin * turned * mix(0.6, 1.4, chance(speed)));
	VERTEX = middle + way + rolled * (VERTEX - middle) * size;
	NORMAL = rolled * NORMAL;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	EMISSION = COLOR.rgb * glow;
}
