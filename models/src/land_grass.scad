// A tuft of thick grass. Its colour is nearly white: plants.py tints each tuft.
// facets: 0.08
// shade: 0.35
// colour: grass_blade #e8f0e0
include <clay.scad>

// A stiff leaf with three sides, from its foot to its tip.
module blade(turn, out, tip, h, w) {
	rotate(turn) polyhedron(
		points = [[out - w * 0.35, -w, -14], [out - w * 0.35, w, -14], [out + w * 0.6, 0, -14], [out + tip, 0, h]],
		faces = [[0, 1, 2], [0, 3, 1], [1, 3, 2], [2, 3, 0]]);
}

part("grass_blade") {
	blade(10, 2, 8, 100, 16);
	blade(50, 34, 20, 66, 17);
	blade(122, 33, 26, 84, 17);
	blade(194, 34, 18, 58, 17);
	blade(266, 33, 28, 76, 17);
	blade(338, 34, 22, 62, 17);
}
