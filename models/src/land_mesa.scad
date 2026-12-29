// A crooked tower of rock on the horizon, broken at the top. 1 unit = 1 cm, 52 m tall.
// facets: 0.05
// shade: 0.6
// colour: mesa #96606a
// colour: mesa_dark #6e4a5e
include <clay.scad>

// A slab of rock from z0 to z1 with an uneven outline that leans by `lean`.
module slab(z0, z1, r0, r1, seed, n = 9, lean = [0, 0], at = [0, 0]) {
	k = rands(0.8, 1.15, n, seed);
	t = rands(-0.05, 0.05, n, seed + 1);
	hull() polyhedron(
		points = concat(
			[for (i = [0:n - 1]) [at[0] + cos(i * 360 / n) * r0 * k[i], at[1] + sin(i * 360 / n) * r0 * k[i], z0]],
			[for (i = [0:n - 1]) [at[0] + lean[0] + cos(i * 360 / n + 9) * r1 * k[i],
				at[1] + lean[1] + sin(i * 360 / n + 9) * r1 * k[i], z1 + t[i] * (z1 - z0)]]),
		faces = [[for (i = [0:n - 1]) i], [for (i = [0:n - 1]) n + i]]);
}

part("mesa") {
	slab(-300, 900, 1750, 1420, 1);
	slab(1150, 2700, 1180, 1020, 3, 9, [80, 0]);
	slab(2950, 4000, 1080, 1000, 4, 9, [0, 60], [90, 0]);
	slab(3900, 4900, 420, 330, 5, 6, [-60, 0], [-420, 200]);
	slab(3900, 5250, 400, 260, 6, 6, [60, 30], [480, -120]);
	slab(3900, 4500, 380, 300, 7, 6, [0, 0], [60, 480]);
}
part("mesa_dark") {
	slab(800, 1250, 1330, 1290, 2, 9);
	slab(2600, 3050, 960, 1010, 8, 9, [0, 0], [80, 0]);
}
