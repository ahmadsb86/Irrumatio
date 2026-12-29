// Reeds of the river bank, two of them with a brown head.
// facets: 0.08
// shade: 0.3
// colour: reed #dfe8c8
// colour: reed_head #9a6a4c
include <clay.scad>

// A stiff leaf with three sides, from its foot to its tip.
module blade(turn, out, tip, h, w) {
	rotate(turn) polyhedron(
		points = [[out - w * 0.35, -w, -14], [out - w * 0.35, w, -14], [out + w * 0.6, 0, -14], [out + tip, 0, h]],
		faces = [[0, 1, 2], [0, 3, 1], [1, 3, 2], [2, 3, 0]]);
}

part("reed") {
	blade(0, 1, 8, 150, 9);
	blade(70, 24, 30, 118, 9);
	blade(145, 22, 22, 134, 9);
	blade(215, 24, 42, 100, 9);
	blade(290, 22, 26, 124, 9);
}
part("reed_head") {
	translate([14, 0, 128]) cylinder(h = 36, r1 = 8, r2 = 6, $fn = 4);
	translate([-34, 26, 116]) cylinder(h = 32, r1 = 8, r2 = 6, $fn = 4);
}
