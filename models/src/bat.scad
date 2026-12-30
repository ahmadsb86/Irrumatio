// The bat, standing on its grip: the hand holds it round z = 0.
// facets: 0.03
include <clay.scad>
module turned(list, n = 12) for (i = [1:len(list) - 1]) translate([0, 0, list[i - 1][0]])
	cylinder(h = list[i][0] - list[i - 1][0], r1 = list[i - 1][1], r2 = list[i][1], $fn = n);

part("wood") turned([[17, 3.6], [30, 4], [46, 6], [58, 7.6], [72, 8], [77, 7.2], [80, 4.6], [81, 2]]);
part("cream") for (i = [0:7]) translate([0, 0, -20 + i * 5.1]) rotate(i * 11) post(5.3, 4.1, 3.9, 12, 0.6);
part("wood_dark") turned([[-23, 4.2], [-22, 5.8], [-19.5, 6], [-17.5, 4]]);
