// The short post of the teleport piece in the hand, held round z = 0, up to the core
// 12.5 cm above it (TIP in teleport_model.gd).
// facets: 0.05
include <clay.scad>

part("cream") {
	translate([0, 0, -5]) cylinder(h = 7.4, r1 = 1.7, r2 = 1.5, $fn = 7);
	translate([0, 0, 2]) cylinder(h = 9, r1 = 1.1, r2 = 1, $fn = 6);
}
part("stone") translate([0, 0, -7]) rotate(11) post(2.6, 2.5, 2.2, 7, 0.6);
part("stone_dark") translate([0, 0, 1.2]) post(2, 1.7, 2.1, 7, 0.5);
