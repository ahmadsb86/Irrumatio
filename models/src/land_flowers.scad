// A handful of flowers over a few leaves. The heads are nearly white, for the tint.
// facets: 0.05
// shade: 0.3
// colour: petal #fff2dc
// colour: flower_leaf #4d8f70
include <clay.scad>

// A stiff leaf with three sides, from its foot to its tip.
module blade(turn, out, tip, h, w) {
	rotate(turn) polyhedron(
		points = [[out - w * 0.35, -w, -14], [out - w * 0.35, w, -14], [out + w * 0.6, 0, -14], [out + tip, 0, h]],
		faces = [[0, 1, 2], [0, 3, 1], [1, 3, 2], [2, 3, 0]]);
}

part("flower_leaf") {
	blade(20, 14, 26, 46, 11);
	blade(140, 14, 30, 38, 11);
	blade(260, 14, 26, 50, 11);
}
part("petal") {
	translate([32, 12, 62]) lump(17, 1, 6, 0.1, [1, 1, 0.6]);
	translate([-28, 24, 54]) lump(15, 2, 6, 0.1, [1, 1, 0.6]);
	translate([-6, -34, 68]) lump(18, 3, 6, 0.1, [1, 1, 0.6]);
	translate([-46, -22, 46]) lump(12, 4, 6, 0.1, [1, 1, 0.6]);
}
