// The mound of stones a flag stands in at its home. The pole goes in at the middle.
// facets: 0.04
// smooth: 24
// weighted: 1
// wear: 0.5
// worn: 2.6
include <clay.scad>

// Lumps cut flat where they lie on the floor.
module stones(list) {
	intersection() {
		union() for (s = list)
			rotate(s[0]) translate([s[1], 0, s[2] * 0.42]) rotate(s[3] * 77) lump(s[2], s[3], 24, 0.09, [1.15, 1, 0.85]);
		translate([-50, -50, 0]) cube(100);
	}
}

// angle, how far out, size, seed
part("stone") stones([[10, 9, 7.5, 1], [135, 9.5, 7, 3], [255, 9, 7.6, 5]]);
part("stone_dark") stones([[72, 9.5, 6.4, 2], [196, 10, 6, 4], [318, 10, 5.8, 6], [40, 0, 9.5, 8]]);
part("cream") stones([[103, 14, 3.2, 7], [290, 14.5, 3, 9]]);
// Moss in the gaps.
part("grass") stones([[40, 13.6, 3, 10], [166, 13.4, 3.3, 11], [224, 14, 2.6, 12]]);
