// The short post of the teleport piece in the hand, held round z = 0, up into the shape
// whose middle is 12.5 cm above it (TIP in teleport_model.gd). It ends below the core, so
// the zone's ring stays open.
// shade: 0.2
// facets: 0.03
// smooth: 50
// weighted: 1
// wear: 0.5
// worn: 1
include <clay.scad>
include <_grip.scad>

part("cream") {
	carved([[-5, 1.7], [-1.5, 1.65], [2.4, 1.5]], 7, 3, 0.04);
	translate([0, 0, 2]) cylinder(h = 6.9, r1 = 1.1, r2 = 1, $fn = 6);
}
part("stone") {
	translate([0, 0, -7]) rotate(11) band(2.6, 2.5, 2.2, 7, 0.7);
	translate([0, 0, 1.2]) band(2, 1.7, 2.1, 7, 0.5);
}
part("wrap") for (i = [0:1]) translate([0, 0, 3.9 + i * 0.75]) rotate([6, 0, i * 20]) cord(1.15, 0.42, 7, 5);
