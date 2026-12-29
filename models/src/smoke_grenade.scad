// The smoke grenade: a cream clay pot with a coral band, a cap, a lever and a pin.
// The hand holds it at the origin; the pot's middle is 8 cm up.
// facets: 0.03
// smooth: 50
// weighted: 1
// wear: 0.55
// worn: 0.8
include <clay.scad>
include <_grip.scad>

part("cream") {
	difference() {
		translate([0, 0, 1.2]) rotate(8)
			carved([[0, 4], [0.4, 4.8], [1.2, 5.3], [4.2, 5.75], [8.8, 5.8], [10.2, 5.5], [11.4, 4.7], [12.2, 3.6]], 8, 6, 0.02);
		rotate(-60) translate([7.3, 0, 10.8]) lump(2.2, 5, 16, 0.1);
	}
	translate([0, 0, 7.2]) rotate([1.5, -1.5, 8]) stitches(16, 5.85, 1.9, 20, 0.7);
}
part("coral") translate([0, 0, 5.2]) rotate([1.5, -1.5, 8]) band(4, 6.45, 6.4, 8, 0.45);
part("wood_dark") {
	translate([0, 0, 12.9]) band(2.9, 3.5, 3.1, 8, 0.6);
	// The lever: over the cap and down one side, its end bent out for the thumb.
	translate([0, -1.8, 15.4]) chunk([2.5, 7, 1.3], 0.4);
	translate([0, -5, 16.1]) rotate([-14, 0, 0]) translate([0, 0, -7.2]) chunk([2.5, 1.3, 7.2], 0.4);
	translate([0, -6.75, 9.3]) rotate([-40, 0, 0]) translate([0, 0, -2]) chunk([2.7, 1.2, 2.6], 0.4);
}
// The pin and its ring, on the other side.
part("amber") {
	translate([0, 5.4, 14.6]) rotate([0, 90, 0]) rotate(18) cord(2.05, 0.68, 10, 6);
	translate([0, 2.6, 14.6]) rotate([-90, 0, 0]) cylinder(h = 1.4, r = 0.6, $fn = 6);
}
