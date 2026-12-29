// What the floor, the ramp and the special tiles share: one skin of square rings, from
// the top's middle out over the edge and in again underneath. Open surfaces, not solids:
// a solid for each colour would hide half its triangles inside, and there are 120+ tiles.
// OpenSCAD can't join open surfaces, so every part() holds just one of them (two parts
// that look the same need two colour names).
// The outside is exactly the collision box (1 x 0.1 x 1 m, top at z = 0).

// ring = [half width, z, how far it strays (hand-made look), points: 4, or 8 with one
// in the middle of each side, so the sides can bow a little]
// The cracks of a damaged piece lie at z = -0.4 out to 39, so the panel ends below that.
TOP_IN = [[39.3, -0.8, 1, 8], [40.5, -0.35, 1, 8]];
RIM = [[42, 0, 0.8, 8], [46.6, 0, 0, 4], [49, -0.8, 0, 4], [50, -2.8, 0, 4], [50, -5, 0, 4]];
TOP = concat(TOP_IN, RIM);
SIDE = [[50, -5, 0, 4], [50, -7.2, 0, 4], [48.8, -9.2, 0, 4], [46, -10, 0, 4], [37.4, -10, 1, 4], [36, -8.6, 1, 4]];
PANEL = [TOP_IN[0]];
UNDER = [[36, -8.6, 1, 4]];
CORNERS = [[-1, -1], [1, -1], [1, 1], [-1, 1]];
// Corner, middle of the side after it, next corner...
STRAY = [[-0.7, 0.5], [0, -0.5], [0.8, 0.6], [0.6, 0], [-0.5, -0.8], [0, 0.4], [0.5, -0.6], [-0.7, 0]];

function ring_points(r) = [for (i = [0:8 / r[3]:7])
	let (a = CORNERS[floor(i / 2)], b = CORNERS[ceil(i / 2) % 4])
	[(a[0] + b[0]) / 2 * r[0] + STRAY[i][0] * r[2], (a[1] + b[1]) / 2 * r[0] + STRAY[i][1] * r[2], r[1]]];
function sum_to(list, k) = k <= 0 ? 0 : list[k - 1][3] + sum_to(list, k - 1);
// The faces between a ring of n points from `a` and one of m from `b`.
function strip(a, n, b, m) = n == m
	? [for (i = [0:n - 1]) let (j = (i + 1) % n) [a + i, a + j, b + j, b + i]]
	: [for (i = [0:3]) let (j = (i + 1) % 4) each
		[[a + 2 * i, a + 2 * i + 1, b + i], [a + 2 * i + 1, b + j, b + i], [a + 2 * i + 1, a + 2 * j, b + j]]];

module rings(list, top = false, bottom = false) {
	n = len(list);
	polyhedron(
		points = [for (r = list) each ring_points(r)],
		faces = concat(
			top ? [[for (i = [list[0][3] - 1:-1:0]) i]] : [],
			[for (k = [0:1:n - 2]) each strip(sum_to(list, k), list[k][3], sum_to(list, k + 1), list[k + 1][3])],
			bottom ? [let (a = sum_to(list, n - 1)) [for (i = [0:list[n - 1][3] - 1]) a + i]] : []));
}

// Flat bosses without a back, `n` sides, from `low` to `high` (downwards if high < low),
// one at each of `spots`. A `soft` one has a rounder edge.
module boss(r, low, high, n = 4, cut = 1.2, turn = 0, spots = [[0, 0]], soft = false) {
	up = high > low;
	round = [[r - cut * 0.3, low + (high - low) * 0.7]];
	edge = concat([[r, low]], soft ? round : [], [[r - cut, high]]);
	last = (len(edge) - 1) * n;
	polyhedron(
		points = [for (s = spots) for (ring = edge) for (i = [0:n - 1])
			let (a = turn + i * 360 / n) [s[0] + cos(a) * ring[0], s[1] + sin(a) * ring[0], ring[1]]],
		faces = [for (k = [0:len(spots) - 1]) let (first = k * (last + n)) each concat(
			[[for (i = [0:n - 1]) first + last + (up ? n - 1 - i : i)]],
			[for (o = [first:n:first + last - 1], i = [0:n - 1]) let (j = (i + 1) % n)
				up ? [o + n + i, o + n + j, o + j, o + i] : [o + i, o + j, o + n + j, o + n + i]])]);
}

// Slants a floor into a ramp: from x = -50, z = 0 down to x = +50, z = -100.
module slant() {
	multmatrix([[1, 0, 0, 0], [0, 1, 0, 0], [-1, 0, 1, -50], [0, 0, 0, 1]]) children();
}
