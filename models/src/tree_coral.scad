// A tree of the land below: a crooked dark trunk that forks, with lumps of coral leaves.
// facets: 0.07
// shade: 0.85
include <clay.scad>

module limb(a, b, r1, r2) {
	hull() {
		translate(a) cylinder(h = 1, r = r1, $fn = 5);
		translate(b) cylinder(h = 1, r = r2, $fn = 4);
	}
}

part("bark") {
	limb([0, 0, 0], [18, 5, 150], 24, 13);
	limb([18, 5, 145], [-15, 0, 350], 13, 6);
	limb([18, 5, 145], [120, 20, 290], 11, 5);
	limb([4, 3, 220], [-115, -25, 310], 9, 4);
}
part("coral") {
	translate([-5, 0, 430]) lump(82, 1, 14, 0.14, [1, 1, 0.9]);
	translate([135, 25, 325]) lump(68, 2, 14, 0.14, [1, 1, 0.85]);
	translate([-135, -30, 335]) lump(72, 3, 14, 0.14, [1, 1, 0.85]);
}
part("coral_dark") {
	translate([50, -85, 335]) lump(54, 4, 12, 0.14);
	translate([20, 85, 345]) lump(62, 5, 12, 0.14);
}
