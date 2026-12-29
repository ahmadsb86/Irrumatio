// The golden hour sky. Low down it is the orange haze the land fades into; it goes amber
// round the sun and rose to lavender away from it, up to plum overhead, with thin streaks
// of cloud and a few faint stars. Only the sun and the ring right round it go above 1.0,
// which is what the bloom picks up.
//
// No TIME here: it would make the engine redo the sky's light every frame.
shader_type sky;

group_uniforms light_on_things;
uniform vec3 horizon : source_color = vec3(1.0, 0.62, 0.36);
uniform vec3 middle : source_color = vec3(0.93, 0.5, 0.4);
uniform vec3 top : source_color = vec3(0.45, 0.32, 0.45);
uniform vec3 below : source_color = vec3(0.3, 0.33, 0.36);
uniform vec3 sun : source_color = vec3(1.0, 0.86, 0.6);

group_uniforms seen;
uniform vec3 haze : source_color = vec3(1.0, 0.63, 0.42);  // the fog's colour, so the mountains melt into it
uniform vec3 warm_low : source_color = vec3(1.0, 0.68, 0.38);
uniform vec3 warm_mid : source_color = vec3(0.96, 0.55, 0.42);
uniform vec3 cool_low : source_color = vec3(0.93, 0.56, 0.5);
uniform vec3 cool_mid : source_color = vec3(0.75, 0.49, 0.56);
uniform vec3 dusk : source_color = vec3(0.58, 0.39, 0.51);
uniform vec3 zenith : source_color = vec3(0.37, 0.28, 0.43);
uniform vec3 glow : source_color = vec3(1.0, 0.8, 0.6);  // close round the sun
uniform vec3 glow_far : source_color = vec3(1.0, 0.68, 0.48);  // further out
uniform vec3 glow_high : source_color = vec3(1.0, 0.58, 0.56);  // and rosier up high, or it turns the plum grey
uniform vec3 sun_core : source_color = vec3(1.0, 0.87, 0.85);
uniform vec3 sun_limb : source_color = vec3(1.0, 0.92, 0.79);
uniform float sun_radius = 0.074;  // radians
uniform float sun_strength = 1.5;  // brightness of the middle of the disc
uniform vec3 streak : source_color = vec3(0.95, 0.58, 0.62);
uniform float streak_amount = 0.27;
uniform float star_amount = 0.16;

float hash(vec2 p) {
	vec3 q = fract(p.xyx * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Long soft brush strokes on a flat layer high above, in a few loose groups.
float streaks(vec3 dir) {
	vec2 p = dir.xz / (dir.y + 0.4);
	p = vec2(dot(p, vec2(0.82, 0.57)), dot(p, vec2(-0.57, 0.82)));
	float group = 0.5 + 0.25 * (sin(p.x * 2.3 + 1.4 * sin(p.y * 1.9)) + sin(p.y * 3.7 + p.x * 1.1 + 2.0));
	if (group < 0.4) {
		return 0.0;  // open sky, and cheaper
	}
	p.y += 0.3 * sin(p.x * 1.9 + 0.6) + 0.22 * group;  // bends them
	float body = noise(p * vec2(2.0, 8.0) + 3.0);
	float brush = noise(p * vec2(4.5, 27.0));
	return smoothstep(0.4, 0.95, group) * smoothstep(0.3, 0.95, body * 0.72 + brush * 0.28);
}

float stars(vec3 dir) {
	vec2 p = dir.xz / (1.0 + dir.y) * 34.0;
	vec2 cell = floor(p);
	float pick = hash(cell + 91.0);
	if (pick < 0.8) {
		return 0.0;
	}
	vec2 at = 0.2 + 0.6 * vec2(hash(cell + 17.0), hash(cell + 53.0));
	float size = 0.034 + 0.02 * pick;
	return smoothstep(size, size * 0.3, distance(p - cell, at)) * (pick * 4.0 - 3.0);
}

vec3 light_on_things(vec3 dir, vec3 to_sun, bool has_sun) {
	vec3 c = mix(horizon, middle, smoothstep(0.0, 0.32, dir.y));
	c = mix(c, top, smoothstep(0.2, 0.95, dir.y));
	c = mix(c, below, smoothstep(-0.02, -0.55, dir.y));
	if (has_sun) {
		float near = max(dot(dir, to_sun), 0.0);
		c += sun * (0.2 * pow(near, 5.0) + 0.35 * pow(near, 40.0)) * smoothstep(-0.3, 0.05, dir.y);
	}
	return c;
}

vec3 seen(vec3 dir, vec3 to_sun, bool has_sun, vec2 pixel) {
	float up = dir.y;
	// 1 toward the sun, 0 away from it, and even overhead so there is no seam at the top.
	float side = 0.5;
	float near = 0.0;
	if (has_sun) {
		side = 0.5 + 0.5 * dot(dir.xz, normalize(to_sun.xz));
		near = max(dot(dir, to_sun), 0.0);
	}
	float warm = smoothstep(0.1, 0.95, side);

	vec3 c = mix(haze, mix(cool_low, warm_low, warm), smoothstep(0.02, 0.17, up));
	c = mix(c, mix(cool_mid, warm_mid, warm), smoothstep(0.08, 0.45, up));
	c = mix(c, dusk, smoothstep(0.25, 0.75, up));
	c = mix(c, zenith, smoothstep(0.5, 1.0, up));
	c = mix(c, below, smoothstep(-0.02, -0.55, up));

	if (up > 0.3) {
		float cloud = streaks(dir) * smoothstep(0.3, 0.55, up);
		c = mix(c, streak, cloud * streak_amount * (1.0 - 0.3 * warm));
		if (up > 0.7) {
			c += star_amount * stars(dir) * smoothstep(0.7, 0.92, up) * smoothstep(0.85, 0.5, near) * (1.0 - cloud);
		}
	}

	if (has_sun) {
		float off = max(1.0 - near, 0.0);  // rounding can push it below 0, and its root would be no number
		// Three rings, each the one before to a power, so only one exp is needed.
		float far_ring = exp(-off * 5.0);
		float mid_ring = far_ring * far_ring;
		mid_ring *= mid_ring * far_ring;
		float near_ring = mid_ring * mid_ring * mid_ring;
		near_ring *= near_ring;
		float wide = 0.42 * far_ring;
		// A low belt of light that spreads sideways along the horizon under the sun.
		float belt = max(1.0 - abs(up - 0.1) * 2.2, 0.0);
		wide += 0.2 * smoothstep(0.55, 1.0, side) * belt * belt;
		float close = 0.3 * mid_ring + 0.26 * near_ring;
		vec3 halo = (mix(glow_far, glow_high, smoothstep(0.42, 0.8, up)) * wide + glow * close) * smoothstep(-0.3, 0.05, up);
		c += halo * (1.0 - c * 0.55);
		c = min(c, vec3(1.0));
		float r = sqrt(2.0 * off) / sun_radius;
		if (r < 3.0) {
			vec3 disc = mix(sun_core * sun_strength, sun_limb * 1.08, smoothstep(0.1, 1.0, r));
			c = mix(c, disc, smoothstep(1.08, 0.88, r));
			c += glow * 0.12 * smoothstep(2.2, 0.95, r) * smoothstep(0.8, 1.1, r);
		}
	}

	// Less than one step of an 8 bit screen, which hides the bands.
	float grain = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715)))) - 0.5;
	return c + grain * sqrt(max(c, vec3(0.0))) * (2.0 / 255.0);
}

void sky() {
	if (AT_CUBEMAP_PASS) {
		COLOR = light_on_things(EYEDIR, LIGHT0_DIRECTION, LIGHT0_ENABLED);
	} else {
		COLOR = seen(EYEDIR, LIGHT0_DIRECTION, LIGHT0_ENABLED, FRAGCOORD.xy);
	}
}
