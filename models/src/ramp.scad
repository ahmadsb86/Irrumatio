// A buildable ramp: the slab from the low end at x = +50, z = -100 up to x = -50, z = 0,
// 10 thick measured straight down. The outline must stay exactly this (collision).
// shade: 0.12
include <clay.scad>

// `cut` in from the sides, `low`..`high` measured down from the walking surface.
module slab(cut, low, high, ends = 0) {
	rotate([90, 0, 0]) translate([0, 0, -50 + cut]) linear_extrude(100 - 2 * cut)
		polygon([[-50 + ends, -high - ends], [50 - ends, -100 - high + ends], [50 - ends, -100 - low + ends], [-50 + ends, -low - ends]]);
}

part("build") hull() { slab(5, 0.9, 7, 0.6); slab(0.05, 2, 6, 0); }
part("build_edge") difference() {
	hull() { slab(1.5, 0, 3, 0.4); slab(0, 1, 3, 0); }
	slab(8, -5, 9, 7);
}
part("build_under") hull() { slab(6, 7, 10, 0.8); slab(1, 6.6, 7, 0); }
// Shallow steps say "up" from any side.
part("build_edge") for (i = [-2:2]) translate([i * 17, 0, -50.9 - i * 17])
	rotate([0, 45, 0]) cube([3.4, 66, 1], center = true);
