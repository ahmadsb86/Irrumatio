// A tree of the land below: roots, a crooked trunk that forks, and leaves in layers,
// dark ones underneath and light ones on top.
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
	limb([0, 0, 35], [58, 22, -12], 17, 7, 4);
	limb([0, 0, 35], [-48, 36, -12], 17, 7, 4);
	limb([0, 0, 35], [-8, -58, -12], 17, 7, 4);
	limb([0, 0, -12], [20, 5, 150], 25, 15);
	limb([20, 5, 142], [-22, 0, 400], 14, 6);
	limb([20, 5, 142], [120, 25, 330], 11, 5);
	limb([5, 3, 215], [-112, -25, 330], 9, 4);
}
part("coral_dark") {
	pad([70, -78, 318], 66, 4, 12);
	pad([-55, 72, 312], 70, 5, 12);
	pad([165, 60, 312], 52, 9, 11);
}
part("coral") {
	pad([118, 22, 372], 86, 2);
	pad([-122, -28, 368], 90, 3);
	pad([18, 30, 408], 84, 7);
}
part("coral_light") {
	pad([-12, -8, 468], 80, 1, 14, 0.7);
	pad([-150, -52, 418], 46, 6, 10);
}
