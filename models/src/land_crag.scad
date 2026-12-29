// A crag with a lit cave in its front, about 50 m wide and 30 m tall.
// facets: 0.05
// shade: 0.7
// colour: crag #665f70
// colour: crag_dark #4f4c62
// colour: cave_glow #f08038
// colour: core_glow #ffc46a
include <clay.scad>

module mouth(grow = 0) {
	translate([0, 600, 0]) rotate([90, 0, 0]) linear_extrude(3000)
		offset(delta = grow) polygon([[-430, -300], [-520, 250], [-380, 700], [-60, 930], [300, 800], [500, 380], [440, -300]]);
}
module rock() {
	translate([0, 700, 300]) lump(1900, 4, 22, 0.16, [1, 0.9, 0.95]);
	translate([1500, 900, 200]) lump(1400, 9, 18, 0.18, [1, 0.9, 1]);
	translate([-1550, 800, 100]) lump(1300, 6, 18, 0.18, [1, 0.9, 0.9]);
	translate([300, 1300, 1500]) lump(1150, 12, 16, 0.2, [0.9, 0.9, 1.25]);
}
module above() { translate([0, 0, 4700]) cube(10000, center = true); }

part("crag") intersection() {
	difference() { rock(); mouth(); }
	above();
}
part("crag_dark") intersection() {
	union() {
		translate([-900, -900, 0]) lump(420, 3, 12, 0.2);
		translate([880, -950, 0]) lump(330, 7, 12, 0.2);
		translate([2700, -200, 100]) lump(650, 5, 13, 0.2);
	}
	above();
}
part("cave_glow") intersection() {
	difference() { mouth(1); mouth(-25); translate([0, -2150, 0]) cube(3000, center = true); }
	rock();
	above();
}
part("core_glow") intersection() {
	translate([0, 250, 0]) cube([1200, 60, 2200], center = true);
	mouth();
}
