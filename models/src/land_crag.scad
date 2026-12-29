// A layered crag with a lit cave in its front, about 50 m wide and 30 m tall.
// facets: 0.06
// shade: 0.7
// colour: crag #6a6072
// colour: crag_dark #4c495f
// colour: crag_pale #857180
// colour: scree #5b5566
// colour: cave_glow #f08038
// colour: core_glow #ffc46a
include <clay.scad>
use <land_mesa.scad>

module mouth(grow = 0) {
	translate([0, 600, 0]) rotate([90, 0, 0]) linear_extrude(3000)
		offset(delta = grow) polygon([[-430, -300], [-520, 250], [-380, 700], [-60, 930], [300, 800], [500, 380], [440, -300]]);
}
module rock(tone) {
	tower([[-300, 0, 700, 1950], [1000, 0, 720, 1780], [1950, 100, 900, 1200]], [[13, 0, 1], [1.2, 1, 0.94], [1.8, 2, 1.03], [6, 0, 0.94]], 2, tone, 13, 0.16, 0.12);
	tower([[1700, 260, 1150, 1100], [3000, 420, 1300, 520]], [[7, 0, 1], [0.9, 1, 0.92], [5, 0, 1]], 5, tone, 9, 0.2, 0.12);
	tower([[1500, -700, 1050, 700], [2450, -760, 1080, 380]], [[1, 0, 1]], 6, tone, 8, 0.2, 0.12);
	tower([[-300, 1750, 900, 1350], [1150, 1650, 950, 780]], [[9, 0, 1], [0.9, 1, 0.93], [4, 0, 1]], 4, tone, 10, 0.18, 0.12);
	tower([[-300, -1750, 800, 1280], [1250, -1650, 850, 760]], [[8, 0, 1], [0.9, 1, 0.93], [5, 0, 1]], 7, tone, 10, 0.18, 0.12);
}
module above() { translate([0, 0, 4700]) cube(10000, center = true); }
module open(tone) intersection() {
	difference() { rock(tone); mouth(); }
	above();
}

part("crag") open(0);
part("crag_dark") open(1);
part("crag_pale") open(2);
part("scree") intersection() {
	union() {
		translate([-1000, -1000, 0]) lump(430, 3, 12, 0.2);
		translate([-1500, -900, 0]) lump(260, 13, 10, 0.2);
		translate([950, -1050, 0]) lump(340, 7, 12, 0.2);
		translate([1420, -800, 0]) lump(210, 17, 10, 0.2);
		translate([2900, -200, 60]) lump(600, 5, 13, 0.2);
		translate([2350, -620, 0]) lump(300, 21, 10, 0.2);
		translate([-2850, 100, 0]) lump(520, 9, 12, 0.2);
	}
	above();
}
part("cave_glow") intersection() {
	difference() { mouth(1); mouth(-25); translate([0, -2150, 0]) cube(3000, center = true); }
	rock(-1);
	above();
}
part("core_glow") intersection() {
	translate([0, 250, 0]) cube([1200, 60, 2200], center = true);
	mouth();
}
