// A fallen trunk of the land below, with moss and the stump of a branch.
// facets: 0.07
// colour: log #7a5148
// colour: log_end #c08a62
// colour: moss #3f8069
include <clay.scad>

module trunk(from, to, r1, r2) {
	translate([from, 0, 24]) rotate([0, 90, 0]) cylinder(h = to - from, r1 = r1, r2 = r2, $fn = 6);
}

part("log") {
	trunk(-170, 170, 36, 25);
	translate([40, 0, 30]) rotate([-38, 18, 0]) cylinder(h = 85, r1 = 13, r2 = 7, $fn = 4);
}
part("log_end") {
	trunk(-173, -168, 27, 27);
	trunk(168, 173, 18, 18);
}
part("moss") translate([-60, 6, 46]) lump(52, 3, 10, 0.15, [1.4, 0.7, 0.4]);
