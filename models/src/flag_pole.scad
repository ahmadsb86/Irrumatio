// The flag's pole: a crooked stick with a knob and the two cords that hold the cloth
// (FlagModel makes the cloth, from the pole toward +X, between the cords).
// facets: 0.03
// smooth: 50
// weighted: 1
// wear: 0.55
// worn: 1
include <clay.scad>
include <_grip.scad>

// Bends of the stick: x, y, height, radius. The foot goes a little into the floor.
bends = [[0, 0, -2, 3.3], [0.6, 0.3, 22, 3], [-0.7, -0.4, 46, 2.7], [0.2, 0.2, 70, 2.5], [0, 0, 91, 2.3]];

// Three turns of cord pulled tight round the stick, and the knot's two loose ends.
module lashing(z, r, turn) translate([0, 0, z]) {
	for (i = [-1:1]) rotate([4 - i * 3, 5 + i * 2, 20 * i]) translate([0, 0, i * 1.5]) cord(r, 0.95, 8, 5);
	rotate(turn) translate([r + 0.7, 0, 0]) {
		lump(1.5, 2, 12, 0.08);
		for (side = [-1, 1]) rotate([side * 24, -10, 0]) translate([0, 0, -5.4]) cylinder(h = 5, r1 = 0.75, r2 = 0.5, $fn = 5);
	}
}

part("wood") for (i = [0:3]) hull() for (b = [bends[i], bends[i + 1]])
	translate([b[0], b[1], b[2]]) rotate(12) cylinder(h = 0.01, r = b[3], $fn = 8);
part("wood_dark") {
	translate([0, 0, 86.8]) rotate(8) band(3, 3.2, 3.9, 8, 0.8);
	// Where a branch was cut off.
	translate([0.2, 0, 35]) rotate([0, 58, 200]) carved([[0, 1.7], [3.6, 1.5], [4.1, 1]], 6, 2, 0.05);
}
part("cream") {
	translate([0, 0, 94]) carved([[-5, 2.8], [-3.6, 4.5], [-1.4, 5.6], [1.2, 5.6], [3.4, 4.4], [5, 2.2], [5.6, 0.8]], 8, 3, 0.03);
	lashing(82.3, 3.1, 215);
	lashing(56, 3.2, 160);
}
