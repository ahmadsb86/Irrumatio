// A piece of a broken floor or ramp, about a quarter by a quarter of it.
// shade: 0.2
// facets: 0.04
// smooth: 50
// weighted: 1
// wear: 0.5
// worn: 1.6
include <clay.scad>

part("build_edge") hull() {
	translate([0, 0, 1]) linear_extrude(2.4) polygon([[-13, -10], [2, -14], [14, -4], [9, 12], [-9, 13]]);
	translate([0, 0, 4.2]) linear_extrude(0.4) polygon([[-10, -8], [2, -11], [11, -3], [7, 9], [-7, 10]]);
}
part("build") hull() {
	translate([0, 0, -2]) linear_extrude(3) polygon([[-13, -10], [2, -14], [14, -4], [9, 12], [-9, 13]]);
	translate([1, 0, -5]) linear_extrude(0.4) polygon([[-8, -7], [3, -9], [9, -2], [4, 8], [-7, 7]]);
}
