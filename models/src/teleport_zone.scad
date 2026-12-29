// The square ring on a teleport piece, round the origin.
// shade: 0.35
// facets: 0.02
// smooth: 50
// weighted: 1
// wear: 0.6
// worn: 1
// colour: white #fafafa
// colour: grey #b4b4b4
include <_teleport_shape.scad>

module block(half, cut = 2.2) polygon([
	[half - cut, -half], [half - cut * 0.3, cut * 0.3 - half], [half, cut - half],
	[half + 0.2, half - cut], [half - cut * 0.3, half - cut * 0.3], [half - cut, half],
	[cut - half, half + 0.2], [cut * 0.3 - half, half - cut * 0.3], [-half, half - cut],
	[-half, cut - half], [cut * 0.3 - half, cut * 0.3 - half], [cut - half, -half - 0.1]]);

stood_up() {
	part("white") difference() {
		plump() block(12.8);
		linear_extrude(20, center = true) square(14, center = true);
		for (side = [0, 180]) rotate([side, 0, 0]) translate([0, 0, deep - 1.5])
			linear_extrude(1.6, scale = 1.24) square(14, center = true);
	}
	part("grey") linear_extrude(2.6, center = true) difference() {
		block(13.55);
		square(12.6, center = true);
	}
}
