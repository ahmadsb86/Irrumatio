// The build tool: a builder's mallet with a floor tile set in each cheek. Its working
// face, the purple block, points along +X. The hand holds the grip round z = 0.
// facets: 0.05
// colour: ash #e6b27c
include <clay.scad>
include <_grip.scad>

// Along X: a block of `size` (length, width, height) from x, centred on the head.
module block(x, size, c) {
	translate([x + size[0] / 2, 0, 30 - size[2] / 2]) chunk(size, c);
}

module cheeks(out, size, c) {
	for (side = [-1, 1]) translate([-0.6, side * out, 30]) rotate([90, 0, 0])
		translate([0, 0, -size[2] / 2]) chunk(size, c);
}

part("gold") {
	block(-11, [21, 11, 11], 1.4);
}
part("wood_dark") {
	block(-13.4, [4, 12, 12], 1.3);
	carved([[-12, 2.9], [-11, 4], [-9.4, 4], [-8, 2.8]], 8, 2, 0.04);
}
part("ash") carved([[8, 2.7], [17, 2.8], [26, 3.5]], 8, 3, 0.04);
part("wrap") tape(-9.4, 10, 5, 3);
part("build_edge") {
	block(8.4, [3.4, 12, 12], 1.2);
	cheeks(5.4, [12.4, 7.6, 1.4], 0.5);
}
part("build") {
	block(11, [7, 9, 9], 1.6);
	cheeks(5.6, [9.6, 4.8, 1.7], 0.4);
}
