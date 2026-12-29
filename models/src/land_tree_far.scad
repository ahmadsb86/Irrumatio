// The coral tree as seen from far away: a trunk and three layers of leaves.
// facets: 0.07
// colour: coral_light #f28a62
include <clay.scad>

part("bark") cylinder(h = 300, r1 = 24, r2 = 10, $fn = 4);
part("coral_dark") translate([-95, -20, 325]) lump(88, 3, 9, 0.14, [1, 1, 0.7]);
part("coral") translate([92, 30, 345]) lump(92, 2, 9, 0.14, [1, 1, 0.7]);
part("coral_light") translate([0, 0, 425]) lump(100, 1, 10, 0.14, [1, 1, 0.75]);
