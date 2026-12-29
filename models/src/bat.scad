// The bat, standing on its grip: the hand holds it round z = 0.
// facets: 0.05
include <clay.scad>

part("wood") {
	translate([0, 0, 18]) cylinder(h = 14, r1 = 2.9, r2 = 3.9, $fn = 9);
	translate([0, 0, 32]) cylinder(h = 30, r1 = 3.9, r2 = 6.6, $fn = 9);
	translate([0, 0, 62]) cylinder(h = 10, r1 = 6.6, r2 = 6.9, $fn = 9);
	translate([0, 0, 72]) cylinder(h = 4, r1 = 6.9, r2 = 5.2, $fn = 9);
	translate([0, 0, 76]) cylinder(h = 1.8, r1 = 5.2, r2 = 2.4, $fn = 9);
}
part("wrap") for (i = [0:5]) translate([0, 0, -10 + i * 4.7]) rotate(i * 17) post(4.8, 3.2, 3, 9, 0.7);
part("coral") translate([0, 0, 52]) post(5, 6.5, 7, 9, 0.5);
part("wood_dark") translate([0, 0, -14]) post(4.4, 4.4, 4, 9, 1);
