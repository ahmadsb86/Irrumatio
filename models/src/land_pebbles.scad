// Loose stones round the boulders and along the river.
// facets: 0.08
// colour: rock #5f7078
include <clay.scad>

part("rock") {
	translate([0, 0, 8]) lump(30, 3, 8, 0.18, [1.1, 0.9, 0.7]);
	translate([48, 22, 4]) lump(20, 5, 7, 0.18, [1, 1, 0.7]);
	translate([-28, 46, 3]) lump(16, 7, 7, 0.18, [1.2, 1, 0.7]);
}
