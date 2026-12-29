// ImpulseBlast's look: clay plates that fly out together as a ball and shrink to
// nothing on the way, with a few chips tumbling after them. Each piece knows its
// own middle (CUSTOM0.xyz) and how it flies (CUSTOM0.w: 0 = a plate, above 0 = a chip,
// and how far that chip gets).
shader_type spatial;
render_mode specular_disabled, diffuse_lambert_wrap, shadows_disabled;

// 0 as it goes off, 1 at the end.
uniform float progress = 0.0;
// How far out the plates are now (metres).
uniform float reach = 1.0;
uniform float glow = 0.7;

const float SPIN = 9.0;
const float FALL = 0.35;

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
	COLOR.rgb = pow(COLOR.rgb, vec3(2.2));  // deep, strong colours
	vec3 middle = CUSTOM0.xyz;
	vec3 from_middle = VERTEX - middle;
	if (CUSTOM0.w > 0.0) {
		vec3 axis = normalize(middle.yzx + vec3(0.2, 0.0, 0.1));
		mat3 spin = turn(axis, progress * SPIN);
		float size = 1.0 - progress * progress * progress;
		VERTEX = middle * reach * CUSTOM0.w + spin * from_middle * size;
		VERTEX.y -= FALL * progress * progress;
		NORMAL = spin * NORMAL;
	} else {
		VERTEX = (middle + from_middle * 0.92 * (1.0 - progress)) * reach;
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	EMISSION = COLOR.rgb * glow;
}
