// A tree of the land below: a crooked trunk with lumps of coral leaves.
// facets: 0.08
include <clay.scad>

module limb(a, b, r1, r2) {
	hull() { translate(a) sphere(r1, $fn = 6); translate(b) sphere(r2, $fn = 6); }
}

part("bark") {
	limb([0, 0, 0], [15, 5, 130], 24, 16);
	limb([15, 5, 130], [-10, 0, 260], 16, 11);
	limb([15, 5, 130], [120, 20, 270], 12, 7);
	limb([0, 0, 200], [-110, -30, 300], 10, 6);
	limb([-10, 0, 260], [20, 10, 370], 11, 6);
}
part("coral") {
	translate([25, 10, 410]) lump(85, 1, 22);
	translate([130, 25, 300]) lump(66, 2, 20);
	translate([-125, -30, 330]) lump(70, 3, 20);
	translate([60, -60, 340]) lump(52, 4, 18);
}
part("coral_dark") {
	translate([-50, 40, 370]) lump(60, 5, 20);
	translate([85, 70, 355]) lump(50, 6, 18);
}
