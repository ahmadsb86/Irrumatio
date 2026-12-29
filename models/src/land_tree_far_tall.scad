// The slender tree as seen from far away.
// facets: 0.07
// colour: coral_light #f28a62
include <clay.scad>

part("bark") cylinder(h = 230, r1 = 19, r2 = 9, $fn = 4);
part("coral_dark") translate([0, 0, 245]) lump(94, 4, 10, 0.12, [1, 1, 0.7]);
part("coral") translate([8, 4, 345]) lump(86, 2, 9, 0.12, [1, 1, 1.05]);
part("coral_light") translate([0, 0, 440]) lump(60, 8, 8, 0.12, [1, 1, 1.6]);
