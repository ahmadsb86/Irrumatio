// Three crooked spires of rock, the tallest 50 m.
// facets: 0.05
// shade: 0.6
// colour: mesa #96606a
// colour: mesa_dark #6e4a5e
include <clay.scad>

module ring(c, r, seed, n = 7) {
	k = rands(0.8, 1.2, n, seed);
	translate(c) linear_extrude(20) polygon([for (i = [0:n - 1]) [cos(i * 360 / n), sin(i * 360 / n)] * r * k[i]]);
}
// Rock through a list of [x, y, z, radius].
module horn(at, seed) {
	for (i = [0:len(at) - 2]) hull() {
		ring([at[i][0], at[i][1], at[i][2]], at[i][3], seed);
		ring([at[i + 1][0], at[i + 1][1], at[i + 1][2]], at[i + 1][3], seed);
	}
}

part("mesa") {
	horn([[0, 0, -300, 1500], [150, 0, 1300, 900], [-100, 0, 2700, 700], [250, 0, 4000, 430], [700, 0, 5000, 60]], 1);
	horn([[-1700, 500, -300, 1000], [-1750, 450, 1200, 560], [-1500, 400, 2300, 380], [-1650, 400, 3000, 50]], 2);
}
part("mesa_dark") horn([[1500, 300, -300, 900], [1450, 300, 900, 480], [1650, 300, 1750, 50]], 3);
