// The bat, standing on its grip: the hand holds it round z = 0.
// colour: ash #f0cb96
// facets: 0.03
include <clay.scad>
module turned(list, n = 10) for (i = [1:len(list) - 1]) translate([0, 0, list[i - 1][0]])
	cylinder(h = list[i][0] - list[i - 1][0], r1 = list[i - 1][1], r2 = list[i][1], $fn = n);

part("ash") turned([[12, 3.3], [34, 3.7], [50, 5.4]]);
part("coral") turned([[50, 5.8], [62, 7], [74, 7.2], [78, 6.2], [80, 3]]);
part("wrap") turned([[-21, 3.7], [13, 3.7], [14, 3.2]]);
part("coral") turned([[-25, 3.8], [-24, 5.2], [-21.5, 5.2], [-20, 3.6]]);
