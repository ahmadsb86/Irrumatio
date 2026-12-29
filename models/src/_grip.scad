// What the hand tools, the grenades and the poles share: carved sticks with softened
// edges, the tape wound round the grips, stitches and cords.

// A stick carved with `n` flat sides, through `rings` of [height, radius], bottom to top.
// Each edge is cut away by `cut` (a share of the side), each corner up to `rough` (a share
// of the radius) off, as if done by hand.
module carved(rings, n = 8, seed = 1, rough = 0.05, cut = 0.13) {
	count = len(rings);
	m = 2 * n;
	off = rands(1 - rough, 1 + rough, count * n, seed);
	function corner(r, i) = let (a = (i + 0.5) * 360 / n, w = rings[r][1] * off[r * n + i % n]) [cos(a) * w, sin(a) * w];
	polyhedron(
		points = [for (r = [0:count - 1], i = [0:n - 1], side = [-1, 1])
			let (p = corner(r, i) * (1 - cut) + corner(r, (i + side + n) % n) * cut) [p[0], p[1], rings[r][0]]],
		faces = concat(
			[[for (i = [0:m - 1]) i], [for (i = [m - 1:-1:0]) (count - 1) * m + i]],
			[for (r = [0:count - 2], i = [0:m - 1], half = [0, 1])
				let (a = r * m + i, b = r * m + (i + 1) % m)
				half ? [b, a + m, b + m] : [b, a, a + m]]));
}

// A band or cap standing on z = 0, its rims rounded over `c`.
module band(h, r1, r2, n = 8, c = 0.6, seed = 1, rough = 0.015)
	carved([[0, r1 - c], [c * 0.35, r1 - c * 0.3], [c, r1], [h - c, r2], [h - c * 0.35, r2 - c * 0.3], [h, r2 - c]], n, seed, rough);

// Tape wound up a grip from height `from` to `to`: one long strip, each lap lying over the
// top of the last. An open surface, so it must be all its part() holds.
module tape(from, to, turns, r, n = 10) {
	step = (to - from) / (turns + 1);
	off = rands(-0.035, 0.035, n * turns + 1, 5);
	// Height (in laps) and radius across the strip: tucked in, lip, bulge, under the next.
	across = [[0.03, 0.94], [0, 1.07], [0.3, 1.1], [1.05, 0.97]];
	k = len(across);
	polyhedron(
		points = [for (j = [0:n * turns], p = across)
			let (a = j * 360 / n, w = r * (p[1] + off[j]))
			[cos(a) * w, sin(a) * w, from + (j / n + p[0] + off[j] * 2) * step]],
		faces = [for (j = [0:n * turns - 1], s = [0:k - 2], half = [0, 1])
			let (a = j * k + s, b = a + k)
			half ? [b, a + 1, b + 1] : [b, a, a + 1]]);
}

// `count` stitches round a band of `n` sides, `r` from the middle, each `tall` high and leaning.
module stitches(count, r, tall = 1.5, lean = 18, thick = 0.75)
	for (i = [0:count - 1]) rotate((i + 0.5) * 360 / count) translate([r, 0, 0]) rotate([lean, 90, 0])
		rotate(45) scale([1, 1, 0.5]) rotate(-45) scale([tall, thick, 1])
			rotate(45) cylinder(h = 1.1, r1 = 0.75, r2 = 0.45, $fn = 4, center = true);

// A cord lying in a ring round the Z axis.
module cord(r, thick, n = 9, sides = 6) rotate_extrude($fn = n) translate([r, 0]) circle(thick, $fn = sides);
