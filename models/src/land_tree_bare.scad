// A leafless tree of the land below.
include <clay.scad>

module limb(a, b, r1, r2) {
	hull() {
		translate(a) cylinder(h = 1, r = r1, $fn = 5);
		translate(b) cylinder(h = 1, r = r2, $fn = 3);
	}
}

part("bark") {
	limb([0, 0, 0], [-20, 5, 170], 22, 12);
	limb([-20, 5, 165], [25, 0, 420], 12, 2);
	limb([-20, 5, 165], [-130, 25, 330], 9, 2);
	limb([-3, 3, 260], [120, -30, 370], 8, 2);
	limb([-75, 15, 247], [-80, -40, 350], 5, 2);
}
