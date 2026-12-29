// The bat, standing on its grip: the hand holds it round z = 0.
// facets: 0.06
// colour: ash #e6b27c
include <clay.scad>
include <_grip.scad>

part("ash") {
	carved([[12, 2.8], [24, 3.1], [37, 4.2], [49, 5.9], [60, 7.2], [69, 7.3], [74.6, 5.9], [77.8, 3.1]], 8, 4, 0.045);
}
part("wrap") tape(-10.5, 16, 6, 3.1);
part("coral") {
	translate([0, 0, 16]) rotate([5, -3, 0]) post(3, 3.7, 3.7, 8, 0.6);
	translate([0, 0, 50]) rotate([4, 3, 22.5]) post(5.4, 6.9, 7.6, 8, 0.7);
}
part("cream") translate([0, 0, 47.4]) rotate([4, 3, 22.5]) post(3.2, 6.3, 6.8, 8, 0.5);
part("wood_dark") carved([[-14, 3.4], [-12.8, 4.7], [-11.2, 4.7], [-9.6, 3.2]], 8, 2, 0.04);
