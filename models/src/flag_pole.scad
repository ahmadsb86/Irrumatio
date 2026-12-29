// The flag's pole: a crooked stick with a knob and the two ties that hold the cloth
// (FlagModel makes the cloth, from the pole toward +X, between the ties).
// facets: 0.06
include <clay.scad>

// Bends of the stick: x, y, height, radius. The foot goes a little into the floor.
bends = [[0, 0, -2, 3.3], [0.6, 0.3, 22, 3], [-0.7, -0.4, 46, 2.7], [0.2, 0.2, 70, 2.5], [0, 0, 91, 2.3]];

part("wood") for (i = [0:3]) hull() for (b = [bends[i], bends[i + 1]])
	translate([b[0], b[1], b[2]]) rotate(12) cylinder(h = 0.01, r = b[3], $fn = 7);
part("wood_dark") translate([0, 0, 87.5]) post(3.4, 3.3, 3.6, 7, 0.7);
part("cream") {
	translate([0, 0, 94]) lump(5.6, 3, 22, 0.07);
	translate([0, 0, 82.5]) rotate([5, 4, 0]) post(3.4, 3.6, 3.5, 7, 0.8);
	translate([0, 0, 56]) rotate([-5, 6, 20]) post(3.4, 3.8, 3.7, 7, 0.8);
}
