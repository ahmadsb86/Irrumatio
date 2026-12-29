// A boulder of the land below, half sunk, with moss on its back and a chip beside it.
// facets: 0.07
// shade: 0.85
// colour: rock #5f7078
// colour: moss #3f8069
include <clay.scad>

module above() { translate([0, 0, 485]) cube(1000, center = true); }

part("rock") intersection() {
	union() {
		translate([0, 0, 40]) lump(105, 8, 15, 0.18, [1.1, 0.85, 0.95]);
		translate([95, 40, 10]) lump(62, 5, 11, 0.2);
		translate([-60, -95, 0]) lump(34, 2, 8, 0.2);
	}
	above();
}
part("moss") translate([-14, 8, 112]) lump(58, 4, 11, 0.16, [1.15, 0.9, 0.42]);
