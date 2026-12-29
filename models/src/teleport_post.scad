// What a teleport piece stands on: a stone foot and a hand-rolled post up to the glowing
// core, 74 cm above the floor (TIP_HEIGHT in teleport_marker.gd). The shape turns round
// the core, so from 59 cm up there is only a neck, thin enough to hide inside an arm.
// shade: 0.2
// facets: 0.03
// smooth: 50
// weighted: 1
// wear: 0.5
// worn: 1
// colour: cord #a8a0a6
include <clay.scad>
include <_grip.scad>

part("stone") {
	rotate(11) band(3.6, 10.6, 9.7, 7, 1.4, 4, 0.04);
	translate([0.3, -0.2, 3]) rotate(40) band(3.6, 7.3, 5.7, 7, 1.1, 5, 0.04);
}
part("cream") {
	carved([[6, 3.5], [16, 3.1], [27, 2.9], [40, 2.6], [55, 2.3]], 7, 6, 0.045);
	translate([0, 0, 58]) cylinder(h = 13, r1 = 1.9, r2 = 1.6, $fn = 6);
}
part("stone") translate([0, 0, 54]) rotate(5) band(4.6, 3.1, 3.9, 7, 0.9);
// A cord wound round the middle.
part("cord") for (i = [0:2]) translate([0, 0, 28.6 + i * 1.5]) rotate([5, 3 - i * 2, i * 20]) cord(2.85, 0.85, 8, 5);
