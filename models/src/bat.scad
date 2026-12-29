// The bat, standing on its grip: the hand holds it round z = 0. It has seen some fights:
// a dent, a stitched band that keeps a crack shut, and a notch for each win.
// facets: 0.03
// smooth: 50
// weighted: 1
// wear: 0.55
// worn: 0.8
// colour: ash #e6b27c
// colour: tape_end #3f4a55
include <clay.scad>
include <_grip.scad>

module on_band() translate([0, 0, 47.4]) rotate([4, 3, 0]) children();

part("ash") difference() {
	carved([[12, 2.8], [24, 3.1], [37, 4.2], [49, 5.9], [58, 7.1], [67, 7.4], [72.4, 6.8], [75.6, 5.3], [77.3, 3.6], [77.8, 2.4]], 8, 4, 0.035);
	// The dent.
	rotate(20) translate([9.6, 0, 65]) lump(4.4, 9, 20, 0.08, [0.8, 1, 1.25]);
	rotate(158) translate([9.2, 0, 60.6]) lump(3, 5, 18, 0.08);
	// The notches, on two sides so one always shows.
	for (side = [92, 272], i = [0:2]) rotate(side) translate([7.2, 0, 61.4 + i * 2.6]) rotate([8 - 6 * i, 0, 0])
		rotate([90, 0, 0]) rotate(45) cube([1.3, 1.3, 4.6 - i * 0.5], center = true);
}
part("wrap") tape(-10.4, 17.6, 6, 3);
part("tape_end") rotate(200) translate([3.1, 0, 14.6]) rotate([24, 6, 0]) translate([0, 0, -1.4]) chunk([1.1, 3.4, 2.8], 0.35);
part("coral") {
	translate([0, 0, 16]) rotate([5, -3, 22.5]) band(3.2, 3.8, 3.8, 8, 0.7);
	on_band() translate([0, 0, 2.6]) band(5.8, 7, 7.7, 8, 0.8, 3);
}
part("cream") on_band() {
	band(3.4, 6.4, 6.9, 8, 0.6, 2);
	translate([0, 0, 5.5]) stitches(16, 7.05, 2.6);
}
part("wood_dark") {
	translate([0, 0, -10]) cylinder(h = 23, r = 2.75, $fn = 8);  // under the tape
	carved([[-14, 2.9], [-13.5, 4], [-12.7, 4.7], [-11.4, 4.7], [-10.4, 4], [-9.6, 3.1]], 8, 2, 0.03);
	translate([0.4, 0.2, 77.2]) carved([[-1, 1.7], [0.4, 1.7], [0.9, 1.1]], 6, 3, 0.05);
}
