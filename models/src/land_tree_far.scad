// The coral tree as seen from far away: a trunk and three lumps.
// facets: 0.07
include <clay.scad>

part("bark") cylinder(h = 260, r1 = 24, r2 = 10, $fn = 4);
part("coral") {
	translate([15, 0, 390]) lump(98, 1, 10, 0.14);
	translate([95, 30, 290]) lump(76, 2, 9, 0.14);
}
part("coral_dark") translate([-90, -20, 300]) lump(84, 3, 9, 0.14);
