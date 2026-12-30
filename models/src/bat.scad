// The bat, standing on its grip: the hand holds it round z = 0.
// colour: dark_oak #7d4a3c
// facets: 0.05
// shade: 0.4
include <clay.scad>
module turned(list, n = 8) for (i = [1:len(list) - 1]) translate([0, 0, list[i - 1][0]])
	cylinder(h = list[i][0] - list[i - 1][0], r1 = list[i - 1][1], r2 = list[i][1], $fn = n);

part("dark_oak") turned([[14, 4], [28, 4.6], [42, 8.4], [66, 10.2], [74, 9.6], [78, 5.5]]);
part("amber") { turned([[41, 8.6], [42, 9.6], [46, 10], [47, 9]]); turned([[65, 10.4], [66, 11.4], [70, 11.4], [71, 10.2]]); }
part("wrap") turned([[-21, 4.2], [14, 4.2], [15, 3.6]]);
part("amber") turned([[-26, 4.6], [-25, 6.4], [-21.5, 6.4], [-20, 4.4]]);
