// What the hand tools share: carved handles and the tape wound round their grips.

// A carved stick through `rings` of [height, radius], bottom to top. Each corner is
// up to `rough` (a share of the radius) off, as if cut by hand.
module carved(rings, n = 8, seed = 1, rough = 0.05) {
	count = len(rings);
	off = rands(1 - rough, 1 + rough, count * n, seed);
	polyhedron(
		points = [for (r = [0:count - 1], i = [0:n - 1])
			let (a = (i + 0.5) * 360 / n, w = rings[r][1] * off[r * n + i])
			[cos(a) * w, sin(a) * w, rings[r][0]]],
		faces = concat(
			[[for (i = [0:n - 1]) i], [for (i = [n - 1:-1:0]) (count - 1) * n + i]],
			[for (r = [0:count - 2], i = [0:n - 1], half = [0, 1])
				let (a = r * n + i, b = r * n + (i + 1) % n)
				half ? [b, a + n, b + n] : [b, a, a + n]]));
}

// Tape from height `from` to `to`: `turns` leaning rolls, each lapping over the last.
module tape(from, to, turns, r) {
	step = (to - from) / turns;
	for (i = [0:turns - 1]) translate([0, 0, from + (i + 0.5) * step])
		rotate([9, 4, 0]) rotate(i * 23)
			translate([0, 0, -step * 0.56]) post(step * 1.12, r * 1.08, r * 0.94, 7, 0.6);
}
