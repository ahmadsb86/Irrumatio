// The build tool: a builder's mallet with a floor tile set in each cheek. Its working
// face, the purple block, points along +X. The hand holds the grip round z = 0.
// facets: 0.025
// smooth: 50
// weighted: 1
// wear: 0.55
// worn: 0.8
// colour: ash #e6b27c
// colour: tape_end #3f4a55
include <clay.scad>
include <_grip.scad>

// Along X: a block of `size` (length, width, height) from x, centred on the head.
module block(x, size, c) {
	translate([x + size[0] / 2, 0, 30 - size[2] / 2]) chunk(size, c);
}

module cheeks(out, size, c) {
	for (side = [-1, 1]) translate([-0.6, side * out, 30]) rotate([90, 0, 0]) rotate(side * 1.5)
		translate([0, 0, -size[2] / 2]) chunk(size, c);
}

part("gold") difference() {
	block(-11, [21, 11, 11], 1.3);
	// Chips along the edges, where it slipped.
	translate([3.4, 6.2, 36.2]) lump(1.9, 3, 14, 0.1);
	translate([-5.6, -6.3, 36]) lump(1.7, 6, 14, 0.1, [1.5, 1, 1]);
	translate([5.4, -6, 23.8]) lump(1.8, 2, 14, 0.1);
}
part("wood_dark") {
	translate([0, 0, -9]) cylinder(h = 18, r = 2.65, $fn = 8);  // under the tape
	difference() {
		block(-13.6, [4.2, 12.2, 12.2], 1.2);
		translate([-14.4, -5.4, 36]) lump(2.2, 4, 14, 0.1);
	}
	carved([[-12.2, 2.5], [-11.8, 3.4], [-11, 4], [-10, 4], [-9, 3.4], [-8, 2.8]], 8, 2, 0.03);
	// The wedge that keeps the head on.
	translate([-0.4, 0, 35]) rotate(12) chunk([1.2, 5, 2.5], 0.35);
}
part("ash") carved([[8, 2.7], [17, 2.8], [26, 3.5], [35, 3.3], [36.4, 3.2], [36.9, 2.7]], 8, 3, 0.035);
part("wrap") tape(-9.6, 11.6, 5, 2.9);
part("tape_end") rotate(160) translate([3, 0, 9]) rotate([24, 6, 0]) translate([0, 0, -1.3]) chunk([1.1, 3.2, 2.6], 0.35);
part("coral") translate([0, 0, 9.6]) rotate([-5, 4, 0]) band(2.4, 3.4, 3.5, 8, 0.6);
part("build_edge") {
	block(8.4, [3.4, 12.2, 12.2], 1.1);
	cheeks(5.5, [12.4, 7.8, 1.6], 0.55);
}
part("build") {
	block(11, [7, 9.2, 9.2], 1.7);
	cheeks(5.7, [9.6, 5, 1.8], 0.5);
}
