// An old leaning tree of the land below, with a wide flat roof of leaves.
// facets: 0.06
// shade: 0.8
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
	limb([0, 0, 40], [66, -10, -12], 18, 7, 4);
	limb([0, 0, 40], [-50, 46, -12], 18, 7, 4);
	limb([0, 0, 40], [-36, -48, -12], 16, 7, 4);
	limb([0, 0, -12], [-28, 5, 120], 28, 18);
	limb([-28, 5, 112], [60, 0, 330], 15, 7);
	limb([-28, 5, 112], [-130, -20, 270], 13, 5);
	limb([18, 2, 225], [150, 60, 290], 8, 4);
}
part("coral_dark") {
	pad([30, 20, 318], 128, 4, 15, 0.34);
	pad([-150, -26, 266], 82, 5, 12, 0.4);
}
part("coral") {
	pad([168, 62, 318], 84, 2, 13, 0.46);
	pad([-128, -10, 306], 92, 3, 13, 0.44);
	pad([66, -84, 336], 74, 7, 12, 0.46);
}
part("coral_light") pad([42, 14, 376], 118, 1, 16, 0.4);
