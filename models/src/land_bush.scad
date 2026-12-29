// Low teal bushes of the land below.
// facets: 0.07
include <clay.scad>

part("teal") {
	translate([0, 0, 30]) lump(60, 3, 10, 0.15, [1, 1, 0.8]);
	translate([70, 25, 18]) lump(42, 5, 9, 0.15, [1, 1, 0.8]);
}
