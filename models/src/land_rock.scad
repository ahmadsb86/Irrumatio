// A boulder of the land below, half sunk.
// facets: 0.06
// colour: rock #b58578
include <clay.scad>

part("rock") difference() {
	union() {
		translate([0, 0, 40]) lump(105, 8, 13, 0.2, [1.1, 0.85, 0.95]);
		translate([95, 40, 10]) lump(58, 5, 10, 0.2);
	}
	translate([0, 0, -500]) cube(1000, center = true);
}
