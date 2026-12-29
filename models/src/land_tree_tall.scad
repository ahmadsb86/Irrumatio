// A slender tree of the land below, its leaves in a pointed stack.
// facets: 0.06
// shade: 0.75
// colour: coral_light #f28a62
include <clay.scad>

module limb(a, b, r1, r2, n = 5) {
	hull() {
		translate(a) cylinder(h = 1, r = r1, $fn = n);
		translate(b) cylinder(h = 1, r = r2, $fn = 4);
	}
}
// A cushion of leaves, flat like the layers of an old garden tree.
module pad(at, r, seed, points = 14, flat = 0.62) {
	translate(at) lump(r, seed, points, 0.13, [1, 1, flat]);
}

part("bark") {
	limb([0, 0, 25], [40, -14, -12], 13, 6, 4);
	limb([0, 0, 25], [-32, -26, -12], 13, 6, 4);
	limb([0, 0, -12], [10, 4, 260], 19, 9);
	limb([6, 2, 130], [70, 20, 215], 7, 4, 4);
}
part("coral_dark") {
	pad([-6, 0, 225], 98, 4, 15, 0.72);
	pad([88, 24, 236], 48, 6, 11, 0.8);
}
part("coral") {
	pad([16, 8, 312], 90, 2, 15, 0.88);
	pad([-58, -34, 296], 54, 9, 11, 0.85);
	pad([-8, -4, 400], 72, 3, 14, 1.05);
}
part("coral_light") pad([4, 0, 478], 50, 8, 12, 1.6);
