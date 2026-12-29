// What the floor, the ramp and the special tiles share: one skin of square rings, from
// the top's middle out over the edge and in again underneath. Open surfaces, not solids:
// a solid for each colour would hide half its triangles inside, and there are 120+ tiles.
// OpenSCAD can't join open surfaces, so every part() holds just one of them (two parts
// that look the same need two colour names).
// The outside is exactly the collision box (1 x 0.1 x 1 m, top at z = 0).

// ring = [half width, z, how far its corners stray (hand-made look)]
TOP_IN = [[39.6, -0.8, 1], [40.4, 0, 1]];
RIM = [[40.4, 0, 1], [46.6, 0, 0], [49.1, -0.9, 0], [50, -2.8, 0], [50, -5, 0]];
SIDE = [[50, -5, 0], [50, -7.2, 0], [48.8, -9.2, 0], [46, -10, 0], [37, -10, 1], [36, -8.6, 1]];
PANEL = [[39.6, -0.8, 1]];
UNDER = [[36, -8.6, 1]];
STRAY = [[-0.6, 0.5], [0.7, 0.6], [-0.5, -0.7], [0.5, -0.5]];
CORNERS = [[-1, -1], [1, -1], [1, 1], [-1, 1]];

module rings(list, top = false, bottom = false) {
	n = len(list);
	polyhedron(
		points = [for (r = list) for (i = [0:3])
			[CORNERS[i][0] * r[0] + STRAY[i][0] * r[2], CORNERS[i][1] * r[0] + STRAY[i][1] * r[2], r[1]]],
		faces = concat(
			top ? [[3, 2, 1, 0]] : [],
			[for (k = [0:1:n - 2]) for (i = [0:3]) let (j = (i + 1) % 4, a = 4 * k, b = a + 4) [a + i, a + j, b + j, b + i]],
			bottom ? [let (a = 4 * (n - 1)) [a, a + 1, a + 2, a + 3]] : []));
}

// Flat bosses without a back, `n` sides, from `low` to `high` (downwards if high < low),
// one at each of `spots`.
module boss(r, low, high, n = 4, cut = 1.2, turn = 0, spots = [[0, 0]]) {
	up = high > low;
	polyhedron(
		points = [for (s = spots) for (ring = [[r, low], [r - cut, high]]) for (i = [0:n - 1])
			let (a = turn + i * 360 / n) [s[0] + cos(a) * ring[0], s[1] + sin(a) * ring[0], ring[1]]],
		faces = [for (k = [0:len(spots) - 1]) let (o = k * 2 * n) each concat(
			[[for (i = [0:n - 1]) o + (up ? 2 * n - 1 - i : n + i)]],
			[for (i = [0:n - 1]) let (j = (i + 1) % n)
				up ? [o + n + i, o + n + j, o + j, o + i] : [o + i, o + j, o + n + j, o + n + i]])]);
}

// Slants a floor into a ramp: from x = -50, z = 0 down to x = +50, z = -100.
module slant() {
	multmatrix([[1, 0, 0, 0], [0, 1, 0, 0], [-1, 0, 1, -50], [0, 0, 0, 1]]) children();
}
