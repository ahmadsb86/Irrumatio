// What a teleport piece stands on: a stone foot and a hand-rolled post up to the glowing
// core, 74 cm above the floor (TIP_HEIGHT in teleport_marker.gd). The shape turns round
// the core, so from 59 cm up there is only a neck, thin enough to hide inside an arm.
// shade: 0.2
// facets: 0.05
include <clay.scad>

part("stone") {
	rotate(11) post(3.6, 10.5, 9.6, 7, 1.2);
	translate([0.3, -0.2, 3]) rotate(40) post(3.6, 7.2, 5.6, 7, 1);
}
part("cream") {
	translate([0, 0, 6]) cylinder(h = 24, r1 = 3.4, r2 = 2.7, $fn = 7);
	translate([0, 0, 30]) rotate(9) cylinder(h = 25, r1 = 2.8, r2 = 2.3, $fn = 7);
	translate([0, 0, 58]) cylinder(h = 13, r1 = 1.9, r2 = 1.6, $fn = 6);
}
part("stone") {
	translate([0, 0, 28.4]) rotate(20) post(3.2, 3.6, 3.5, 7, 0.7);
	translate([0, 0, 54]) rotate(5) post(4.6, 3, 3.9, 7, 0.9);
}
