// The mound of stones a flag stands in at its home. The pole goes in at the middle.
// facets: 0.07
include <clay.scad>

// Lumps cut flat where they lie on the floor.
module stones(list) {
	intersection() {
		union() for (s = list)
			rotate(s[0]) translate([s[1], 0, s[2] * 0.42]) rotate(s[3] * 77) lump(s[2], s[3], 16, 0.12, [1.15, 1, 0.85]);
		translate([-50, -50, 0]) cube(100);
	}
}

// angle, how far out, size, seed
part("stone") stones([[10, 9, 7.5, 1], [135, 9.5, 7, 3], [255, 9, 7.6, 5]]);
part("stone_dark") stones([[72, 9.5, 6.4, 2], [196, 10, 6, 4], [318, 10, 5.8, 6], [40, 0, 9.5, 8]]);
part("cream") stones([[103, 14, 3.2, 7], [290, 14.5, 3, 9]]);
