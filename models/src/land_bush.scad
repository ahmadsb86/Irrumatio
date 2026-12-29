// A bush of the land below: a mound of small lumps, light ones on top.
// facets: 0.08
// shade: 0.85
// colour: bush #2f7560
// colour: bush_light #5c9c62
include <clay.scad>

part("bush") {
	translate([0, 0, 26]) lump(58, 3, 10, 0.14, [1, 1, 0.8]);
	translate([-60, -22, 16]) lump(38, 8, 8, 0.15, [1, 1, 0.9]);
	translate([18, -58, 14]) lump(36, 9, 8, 0.15, [1, 1, 0.9]);
}
part("bush_light") {
	translate([16, 6, 68]) lump(40, 6, 9, 0.14, [1, 1, 0.85]);
	translate([-34, 20, 54]) lump(34, 7, 8, 0.14, [1, 1, 0.85]);
	translate([62, 14, 30]) lump(38, 5, 8, 0.15, [1, 1, 0.9]);
}
