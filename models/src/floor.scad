// A buildable floor: 1 x 0.1 x 1 m, its top at z = 0. The outside must stay exactly
// this size (it is the collision box); only the edges are cut.
// shade: 0.12
include <clay.scad>

part("build") translate([0, 0, -7]) hull() {
	translate([0, 0, 3]) cube([90, 90, 6.2], center = true);
	translate([0, 0, 1.5]) cube([100, 100, 5], center = true);
}
part("build_edge") difference() {
	translate([0, 0, -3.2]) hull() {
		translate([0, 0, 1.6]) cube([97, 97, 3.2], center = true);
		translate([0, 0, 0.6]) cube([100, 100, 2.6], center = true);
	}
	translate([0, 0, -5]) linear_extrude(9, scale = 1.04) square(84, center = true);
}
part("build_under") translate([0, 0, -10]) hull() {
	translate([-44, -44, 0]) cube([88, 88, 0.01]);
	translate([-49, -49, 2.2]) cube([98, 98, 0.01]);
}
