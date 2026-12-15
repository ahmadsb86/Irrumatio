// SmokeCloud's look: a lumpy, opaque white block (SmokeCloud sets its size).
// The box mesh (subdivided) is pulled onto a box with slightly rounded corners,
// so its sides stay flat and parallel to the cell walls, then pushed
// in and out by slowly drifting noise. The surface is cartoon-shaded: big,
// smooth-edged blobs in a few flat steps of grey on white, not soft patches. Drawn from both sides
// so a camera inside sees only white.
shader_type spatial;
render_mode cull_disabled, specular_disabled, diffuse_lambert_wrap;

// Half the puff's size (mesh space), how round its corners are, and how far
// the lumps rise and sink (metres).
uniform float half_size = 0.8;
uniform float corner_radius = 0.12;
uniform float lump_depth = 0.03;
uniform float drift_speed = 0.15;

varying vec3 noise_pos;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float value_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

float fbm(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 4.1);
		amp *= 0.5;
	}
	return sum;
}

void vertex() {
	// Each cloud gets its own lumps: offset the noise by where it stands.
	vec3 seed = MODEL_MATRIX[3].xyz * 1.37;
	vec3 inner = clamp(VERTEX, vec3(-(half_size - corner_radius)), vec3(half_size - corner_radius));
	vec3 out_dir = normalize(VERTEX - inner + vec3(1e-5));
	vec3 rounded = inner + out_dir * corner_radius;
	vec3 drift = vec3(0.0, TIME * drift_speed, TIME * drift_speed * 0.6);
	float lump = fbm(rounded * 4.0 + seed + drift);
	VERTEX = rounded + out_dir * lump_depth * (lump * 2.0 - 1.0);
	NORMAL = out_dir;
	noise_pos = rounded * 3.0 + seed + drift;
}

// Grey steps from lightest (white) to darkest, and where the blobs start.
const float STEP_SHADES[3] = float[](1.0, 0.9, 0.8);
const float STEP_EDGES[2] = float[](0.44, 0.6);

void fragment() {
	// Two smooth octaves only: big round shapes, no fine grain.
	float blob = value_noise(noise_pos) * 0.7 + value_noise(noise_pos * 2.0 + 3.1) * 0.3;
	float soft = fwidth(blob) * 1.5;  // just enough to keep the outlines clean
	float shade = STEP_SHADES[0];
	shade = mix(shade, STEP_SHADES[1], smoothstep(STEP_EDGES[0] - soft, STEP_EDGES[0] + soft, blob));
	shade = mix(shade, STEP_SHADES[2], smoothstep(STEP_EDGES[1] - soft, STEP_EDGES[1] + soft, blob));
	ALBEDO = vec3(shade);
	ROUGHNESS = 1.0;
	// Glow strongly so lighting barely shades it: the flat grey steps carry the look.
	EMISSION = vec3(0.75 * shade);
}
