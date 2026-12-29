// The golden hour sky: orange at the horizon, dusty rose and plum overhead and a big
// soft sun. Below the horizon it is the haze the land fades into.
shader_type sky;

uniform vec3 horizon : source_color = vec3(1.0, 0.62, 0.36);
uniform vec3 middle : source_color = vec3(0.93, 0.5, 0.4);
uniform vec3 top : source_color = vec3(0.45, 0.32, 0.45);
uniform vec3 below : source_color = vec3(0.3, 0.33, 0.36);
uniform vec3 sun : source_color = vec3(1.0, 0.86, 0.6);

void sky() {
	float up = EYEDIR.y;
	vec3 c = mix(horizon, middle, smoothstep(0.0, 0.32, up));
	c = mix(c, top, smoothstep(0.2, 0.95, up));
	c = mix(c, below, smoothstep(-0.02, -0.55, up));
	if (LIGHT0_ENABLED) {
		float near = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		float haze = AT_CUBEMAP_PASS ? 1.0 : 1.7;  // only what is seen, not the light on things
		c += sun * haze * (0.2 * pow(near, 5.0) + 0.35 * pow(near, 40.0)) * smoothstep(-0.3, 0.05, up);
		if (!AT_CUBEMAP_PASS) {
			c = max(c, vec3(1.0, 0.85, 0.58) * smoothstep(0.9975, 0.9982, near));
		}
	}
	COLOR = c;
}
