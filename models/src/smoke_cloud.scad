// The smoke cloud: clay puffs grown together over a solid block, so nothing shows
// through anywhere. SmokeCloud draws it; its box is 150 cm (SmokeThrow.CLOUD_SIZE)
// and the puffs stay within 90 cm of the middle. Centred on the origin.
// facets: 0.02
// shade: 0.45
// colour: puff #fff1dc
include <clay.scad>
seeds = rands(-1, 1, 400, 11);
function j(i) = seeds[i % 400];

// A puff of radius r that reaches `out` along each axis where `at` is 1 or -1; the
// other axes are where it sits (metres).
module puff(at, r, n, out) {
	place = [for (k = [0:2]) abs(at[k]) == 1 ? at[k] * (out - r) : at[k] * 100];
	translate(place) rotate([j(n) * 180, j(n + 7) * 180, 0]) lump(r, n, 36, 0.01);
}

// Big enough, and close enough together, that hardly any of the block shows.
part("puff") union() {
	cube(150, center = true);
	for (x = [0, 1], y = [0, 1], z = [0, 1])
		puff([2 * x - 1, 2 * y - 1, 2 * z - 1], 34, 40 + x + 2 * y + 4 * z, 89);
	for (a = [0, 1], b = [0, 1], s = [0, 1]) {
		n = 60 + a + 2 * b + 4 * s;
		u = 2 * a - 1; v = 2 * b - 1;
		m = 0.46 * s - 0.23;
		puff([m + 0.05 * j(n), u, v], 41 + 3 * j(n + 1), n, 88 + 2 * j(n + 2));
		puff([u, m + 0.05 * j(n + 30), v], 41 + 3 * j(n + 31), n + 30, 88 + 2 * j(n + 32));
		puff([u, v, m + 0.05 * j(n + 60)], 41 + 3 * j(n + 61), n + 60, 88 + 2 * j(n + 62));
	}
	for (s = [0, 1], a = [0, 1], b = [0, 1]) {
		n = 170 + a + 2 * b + 4 * s;
		w = 2 * s - 1;
		p = 0.48 * a - 0.24 + 0.05 * j(n); q = 0.48 * b - 0.24 + 0.05 * j(n + 3);
		puff([w, p, q], 47 + 3 * j(n + 5), n, 88 + 2 * j(n + 9));
		puff([p, w, q], 47 + 3 * j(n + 25), n + 30, 88 + 2 * j(n + 39));
		puff([p, q, w], 47 + 3 * j(n + 45), n + 60, 88 + 2 * j(n + 69));
	}
}
