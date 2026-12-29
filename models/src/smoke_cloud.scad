// The smoke cloud: clay puffs grown together over a solid block, so nothing shows
// through anywhere. SmokeCloud draws it; its box is 150 cm (SmokeThrow.CLOUD_SIZE)
// and the puffs stay within 86 cm of the middle. Centred on the origin.
// facets: 0.02
// shade: 0.45
// colour: puff #fff1dc
include <clay.scad>
seeds = rands(-1, 1, 400, 11);
function j(i) = seeds[i % 400];

// A puff of radius r that reaches `out` from the middle along every axis in `at` that is 1 or -1.
module puff(at, r, i, out = 85) {
	inside = out - r;
	place = [for (k = [0:2]) abs(at[k]) == 1 ? at[k] * inside : at[k] * 100];
	translate(place) rotate([j(i) * 180, j(i + 7) * 180, 0]) lump(r, i, 46, 0.02);
}

part("puff") union() {
	cube(152, center = true);
	for (x = [-1, 1], y = [-1, 1], z = [-1, 1]) puff([x, y, z], 27, 40 + x + 2 * y + 4 * z, 86);
	for (a = [-1, 1], b = [-1, 1], s = [-1, 1]) {
		n = 60 + a + 2 * b + 4 * s;
		m = 0.24 * s + 0.05 * j(n);
		puff([m, a, b], 31 + 4 * j(n), n);
		puff([a, m, b], 31 + 4 * j(n + 20), n + 20);
		puff([a, b, m], 31 + 4 * j(n + 40), n + 40);
	}
	for (s = [-1, 1], u = [-0.27, 0.27], v = [-0.27, 0.27]) {
		n = 150 + s + floor(u * 10) * 3 + floor(v * 10) * 11;
		p = u + 0.08 * j(n); q = v + 0.08 * j(n + 3);
		puff([s, p, q], 40 + 6 * j(n + 5), n, 84 + j(n + 9));
		puff([p, s, q], 40 + 6 * j(n + 6), n + 50, 84 + j(n + 10));
		puff([p, q, s], 40 + 6 * j(n + 8), n + 100, 84 + j(n + 11));
	}
}
