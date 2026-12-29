// ImpulseBlast's look: clay plates that fly out together as a ball, then flip over one
// after the other and shrink to nothing. Each knows its own middle (CUSTOM0.xyz) and a
// number of its own, 0..1 (CUSTOM0.w).
shader_type spatial;
render_mode specular_disabled, diffuse_lambert_wrap, shadows_disabled;

// 0 as it goes off, 1 at the end.
uniform float progress = 0.0;
// How far out the plates are now (metres).
uniform float reach = 1.0;
uniform float glow = 0.5;

const float FLIP = 3.6;
// The first plate starts to go at this share of the time, the last this much later.
const float FIRST = 0.0;
const float SPREAD = 0.35;

mat3 turn(vec3 axis, float angle) {
	float s = sin(angle);
	float c = cos(angle);
	vec3 t = axis * (1.0 - c);
	return mat3(
		vec3(t.x * axis.x + c, t.x * axis.y + s * axis.z, t.x * axis.z - s * axis.y),
		vec3(t.y * axis.x - s * axis.z, t.y * axis.y + c, t.y * axis.z + s * axis.x),
		vec3(t.z * axis.x + s * axis.y, t.z * axis.y - s * axis.x, t.z * axis.z + c));
}

void vertex() {
	COLOR.rgb = pow(COLOR.rgb, vec3(1.7));  // deep, strong colours
	vec3 middle = CUSTOM0.xyz;
	vec3 from_middle = VERTEX - middle;
	float going = clamp((progress - FIRST - SPREAD * CUSTOM0.w) / (1.0 - FIRST - SPREAD), 0.0, 1.0);
	vec3 axis = normalize(cross(middle, vec3(0.31, 0.9, -0.2)));
	mat3 flip = turn(axis, going * going * FLIP);
	VERTEX = (middle + flip * from_middle * mix(0.94, 0.7, progress) * (1.0 - going * going)) * reach;
	NORMAL = flip * NORMAL;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	EMISSION = COLOR.rgb * glow;
}
