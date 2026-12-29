// The smoke grenade: a cream clay pot with a coral band, a cap, a lever and a pin.
// The hand holds it at the origin; the pot's middle is 8 cm up.
// facets: 0.05
include <clay.scad>

part("cream") {
	translate([0, 0, 1.2]) rotate(8) post(4.4, 5.2, 5.9, 8, 0.9);
	translate([0, 0, 8.8]) rotate(8) post(4.6, 5.9, 4.6, 8, 1);
}
part("coral") translate([0, 0, 5.2]) rotate(3) post(4, 6.3, 6.3, 8, 0.6);
part("wood_dark") {
	translate([0, 0, 13]) post(2.8, 3.4, 3, 8, 0.6);
	// The lever: over the cap and down one side.
	translate([0, -1.8, 15.4]) chunk([2.4, 7, 1.3], 0.4);
	translate([0, -5, 16.1]) rotate([-14, 0, 0]) translate([0, 0, -8.6]) chunk([2.4, 1.3, 8.6], 0.4);
}
// The pin's ring, on the other side.
part("amber") translate([0, 5.4, 14.6]) rotate([0, 90, 0]) difference() {
	cylinder(h = 1.2, r = 2.7, center = true, $fn = 8);
	cylinder(h = 3, r = 1.4, center = true, $fn = 8);
}
