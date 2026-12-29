// The river far below the arena: big flat facets that rock gently, foam that laps at
// the shore, and the sky and the low sun in it. It reads neither screen nor depth: all
// it knows about the place is baked by make_landscape.py.
//   UV     metres along the river, metres in from the bank (below 0 = under the land)
//   COLOR  r = warm light from the cave, g = a number per facet, b = in a rock's shadow
shader_type spatial;
render_mode unshaded, shadows_disabled;

uniform vec3 shallow : source_color = vec3(0.32, 0.64, 0.6);
uniform vec3 deep : source_color = vec3(0.06, 0.34, 0.42);
uniform vec3 foam : source_color = vec3(0.93, 0.86, 0.76);
uniform vec3 sky_low : source_color = vec3(1.0, 0.7, 0.48);
uniform vec3 sky_high : source_color = vec3(0.45, 0.56, 0.62);
uniform vec3 sun_colour : source_color = vec3(1.0, 0.84, 0.6);
uniform vec3 cave_colour : source_color = vec3(1.0, 0.6, 0.28);
uniform vec3 to_sun = vec3(0.312, 0.407, -0.858);  // as the Sun node in Main.tscn
uniform float flow = 1.1;  // metres a second
uniform float wave = 0.1;  // metres
uniform float tilt : hint_range(0.0, 1.0) = 0.62;  // how much the facets differ in what they mirror
uniform float mirror : hint_range(0.0, 1.0) = 0.42;
uniform float glint : hint_range(0.0, 2.0) = 0.4;

varying vec3 at;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	float s = UV.x - TIME * flow;
	float rock = sin(s * 0.83 + UV.y * 0.6) + sin(s * 0.47 - UV.y * 0.9 + 1.7) + 0.6 * sin(s * 1.1 + VERTEX.z * 0.8);
	VERTEX.y += rock * wave * smoothstep(-0.5, 3.0, UV.y);
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 eye = normalize(CAMERA_POSITION_WORLD - at);
	vec3 n = normalize(cross(dFdx(at), dFdy(at)));
	n = normalize(mix(vec3(0.0, 1.0, 0.0), n * sign(n.y), tilt));
	float far = length(CAMERA_POSITION_WORLD - at);
	float in_from_bank = UV.y;
	float s = UV.x - TIME * flow;

	vec3 c = mix(shallow, deep, smoothstep(0.0, 6.5, in_from_bank + COLOR.g * 1.6));
	c *= 0.9 + 0.2 * COLOR.g;

	vec3 back = reflect(-eye, n);
	float fresnel = 0.06 + 0.94 * pow(1.0 - max(dot(n, eye), 0.0), 3.0);
	c = mix(c, mix(sky_low, sky_high, smoothstep(0.05, 0.75, back.y)), fresnel * mirror);

	// Long ripples drawn out by the current. Far away they would only flicker.
	float near = smoothstep(170.0, 60.0, far);
	float ripple = noise(vec2(s * 0.28, in_from_bank * 1.5 + noise(vec2(s * 0.12, 3.0)) * 4.0));
	c = mix(c, sky_low, smoothstep(0.78, 0.82, ripple) * 0.13 * near);
	c *= 1.0 - 0.1 * smoothstep(0.3, 0.24, ripple) * near;

	c *= mix(1.0, 0.5, COLOR.b);
	float sun = pow(max(dot(back, to_sun), 0.0), 90.0);
	c += sun_colour * sun * glint * (1.0 - COLOR.b);
	c = mix(c, cave_colour, COLOR.r * (0.45 + 0.4 * smoothstep(0.35, 0.65, ripple)));

	// A line that breathes at the shore and a thinner one that rolls in to it.
	float uneven = noise(vec2(s * 0.55, 7.0));
	float edge = -0.1 + 0.9 * uneven + 0.18 * sin(TIME * 0.8 + UV.x * 0.25);
	float white = smoothstep(edge + 0.12, edge, in_from_bank);
	float roll = fract(TIME * 0.09 + noise(vec2(UV.x * 0.07, 1.0)) * 2.0);
	float line = abs(in_from_bank - 0.8 - 2.6 * (1.0 - roll) - uneven * 0.7);
	white = max(white, smoothstep(0.16, 0.06, line) * smoothstep(0.0, 0.35, roll) * 0.55 * smoothstep(0.3, 0.55, uneven));
	c = mix(c, foam * mix(1.0, 0.55, COLOR.b), white * 0.62);
	ALBEDO = c;
}
