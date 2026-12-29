// A crooked tower of layered rock on the horizon, broken at the top, on its own rubble.
// 1 unit = 1 cm, 53 m tall. land_spire and land_crag use the modules below.
// facets: 0.06
// shade: 0.65
// colour: mesa #96606a
// colour: mesa_dark #6b4860
// colour: mesa_pale #b67f76
// colour: scree #855a62
include <clay.scad>

function sum_to(v, i) = i < 0 ? 0 : v[i][0] + sum_to(v, i - 1);
function along(path, z, k) = lookup(z, [for (p = path) [p[0], p[k]]]);

// One bed of rock from z0 to z1: tall flat faces, broken across at a different height at
// each corner, and a worn edge above. `dip` tilts it, metres up for each metre along x.
module bed(z0, z1, at0, at1, r0, r1, walls, seed, dip, loose) {
	n = len(walls);
	own = rands(-1, 1, n, seed);
	luck = rands(0, 1, n, seed + 50);
	h = z1 - z0;
	wear = min(0.3, 45 / h);
	function ring(up, out, i) =
		let (r = (r0 + (r1 - r0) * up) * (walls[i] + own[i] * loose) * out, a = (i + own[i] * 0.16) * 360 / n,
			x = at0[0] + (at1[0] - at0[0]) * up + cos(a) * r)
		[x, at0[1] + (at1[1] - at0[1]) * up + sin(a) * r, z0 + h * up + dip * x];
	points = concat(
		[for (i = [0:n - 1]) ring(0, 0.98, i)],
		[for (i = [0:n - 1]) ring(0.5 + own[i] * 0.22, luck[i] > 0.7 ? 1.06 : 1, i)],
		[for (i = [0:n - 1]) ring(1 - wear * (luck[i] < 0.25 ? 2.2 : 1), luck[i] < 0.25 ? 0.9 : 0.98, i)],
		[for (i = [0:n - 1]) ring(1, luck[i] < 0.25 ? 0.82 : 0.94, i)],
		[[at0[0], at0[1], z0 + dip * at0[0]], [at1[0], at1[1], z1 + dip * at1[0]]]);
	polyhedron(points = points, faces = concat(
		[for (j = [0:2]) for (i = [0:n - 1]) let (a = j * n + i, b = j * n + (i + 1) % n)
			each (i + j + seed) % 2 == 0 ? [[a, a + n, b + n], [a, b + n, b]] : [[a, a + n, b], [b, a + n, b + n]]],
		[for (i = [0:n - 1]) [4 * n, i, (i + 1) % n]],
		[for (i = [0:n - 1]) [4 * n + 1, 3 * n + (i + 1) % n, 3 * n + i]]));
}

// How far a bed's outline strays from the wall below: ledges jut out here and there.
tone_loose = [0.05, 0.04, 0.14];

// Beds piled along `path`, a list of [height, x, y, radius] going up. `beds` lists
// [share of the height, tone, how far it sticks out]. Draws the beds of one `tone`: 0 the
// cliffs, 1 thin dark seams, 2 pale ledges; -1 draws them all.
module tower(path, beds, seed, tone = -1, n = 11, rough = 0.2, dip = 0) {
	walls = rands(1 - rough, 1 + rough, n, seed);
	low = path[0][0];
	total = sum_to(beds, len(beds) - 1);
	size = path[len(path) - 1][0] - low;
	for (i = [0:len(beds) - 1]) if (tone < 0 || tone == beds[i][1]) {
		z0 = low + size * sum_to(beds, i - 1) / total;
		z1 = low + size * sum_to(beds, i) / total;
		bed(z0 - 14, z1 + 14, [along(path, z0, 1), along(path, z0, 2)], [along(path, z1, 1), along(path, z1, 2)],
			along(path, z0, 3) * beds[i][2], along(path, z1, 3) * beds[i][2], walls, seed + i * 7, dip,
			tone_loose[beds[i][1]]);
	}
}

// Rubble fallen from a rock's walls: fans with gullies between, and blocks lying on them.
module rubble(r0, r1, h, seed, blocks = 9, n = 16) {
	k = rands(0.88, 1.1, n, seed);
	foot = [for (i = [0:n - 1]) let (a = i * 360 / n) [cos(a), sin(a)] * r0 * k[i] * (i % 2 == 0 ? 1.06 : 0.9)];
	knee = [for (i = [0:n - 1]) let (a = i * 360 / n) [cos(a), sin(a)] * (r1 + (r0 - r1) * 0.38) * (i % 2 == 0 ? 1.05 : 0.95)];
	polyhedron(
		points = concat(
			[for (p = foot) [p[0], p[1], -300]],
			[for (i = [0:n - 1]) [knee[i][0], knee[i][1], h * 0.42 * k[i]]],
			[for (i = [0:n - 1]) let (a = i * 360 / n) [cos(a) * r1 * 0.8, sin(a) * r1 * 0.8, h * (1.05 + 0.6 * (k[i] - 1))]],
			[[0, 0, -300], [0, 0, h]]),
		faces = concat(
			[for (j = [0, 1]) for (i = [0:n - 1]) let (a = j * n + i, b = j * n + (i + 1) % n) each [[a, a + n, b + n], [a, b + n, b]]],
			[for (i = [0:n - 1]) [3 * n, i, (i + 1) % n]],
			[for (i = [0:n - 1]) [3 * n + 1, 2 * n + (i + 1) % n, 2 * n + i]]));
	where = rands(0, 360, blocks, seed + 2);
	big = rands(0.5, 1.3, blocks, seed + 3);
	if (blocks > 0) for (i = [0:blocks - 1])
		translate([cos(where[i]), sin(where[i]), 0] * (r0 * 0.97 - big[i] * 60) + [0, 0, 20])
			lump(r0 * 0.075 * big[i], seed + 10 + i, 9, 0.2, [1.1, 0.9, 0.9]);
}

module all(tone) {
	tower([[200, -40, 0, 1430], [1700, 0, 0, 1330]], [[11, 0, 1], [1, 1, 0.94], [1.7, 2, 1.0]], 1, tone, 13, 0.24, 0.06);
	tower([[1600, 130, 40, 1080], [3950, 140, 50, 1000]],
		[[10, 0, 0.96], [1.1, 1, 0.88], [2, 2, 1.06], [7.5, 0, 0.98]], 2, tone, 12, 0.24, 0.06);
	tower([[3850, -380, 180, 560], [4850, -480, 200, 380]], [[5, 0, 1], [0.8, 1, 0.9], [3, 0, 0.96]], 5, tone, 8, 0.2, 0.06);
	tower([[3850, 480, -90, 540], [5350, 580, -60, 270]], [[6, 0, 1], [0.7, 1, 0.92], [1, 2, 1.1], [3.5, 0, 0.95]], 6, tone, 8, 0.2, 0.06);
	tower([[3850, 60, 560, 480], [4450, 60, 560, 360]], [[1, 0, 1]], 7, tone, 7);
	// A lower shoulder and a lone pillar, so that no two sides look the same.
	tower([[100, 1250, 560, 860], [2250, 1210, 540, 560]], [[9, 0, 1], [0.9, 1, 0.92], [1.2, 2, 1.06], [4, 0, 0.94]], 9, tone, 10, 0.2, 0.06);
	tower([[100, -1650, -350, 430], [1150, -1610, -340, 260], [1800, -1590, -340, 330]], [[8, 0, 1], [0.8, 1, 0.8], [3, 2, 1.15]], 12, tone, 8, 0.18, 0.1);
}

part("mesa") all(0);
part("mesa_dark") all(1);
part("mesa_pale") all(2);
part("scree") rubble(2450, 1500, 760, 4, 12);
