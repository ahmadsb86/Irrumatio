// colour: skin #f2b57c
// colour: tape #f7e8d0
// colour: tape_dark #dcc0a0
// facets: 0.04
include <_arm_shapes.scad>

at_limb("lowerarm.r") {
	part("skin") tube([[0, 8, 9], [16, 9.5, 11], [45, 14.5, 15.5], [75, 15.5, 16.5], [FAR, 16, 17]]);
	part("tape") for (i = [0, 2, 4]) translate([i * 6, 0, 0]) translate(WRIST) rotate([0, 2.5, 3]) translate(-WRIST)
		tube([[-1, 9 + i * 0.35, 10 + i * 0.4], [0.5, 10.4 + i * 0.35, 11.4 + i * 0.4], [6, 10.8 + i * 0.35, 11.8 + i * 0.4], [7.5, 9.4 + i * 0.35, 10.4 + i * 0.4]]);
	part("tape_dark") for (i = [1, 3]) translate([i * 6, 0, 0]) translate(WRIST) rotate([0, -2, -2.5]) translate(-WRIST)
		tube([[-1, 9 + i * 0.35, 10 + i * 0.4], [0.5, 10.1 + i * 0.35, 11.1 + i * 0.4], [6, 10.5 + i * 0.35, 11.5 + i * 0.4], [7.5, 9.4 + i * 0.35, 10.4 + i * 0.4]]);
}
at_limb("hand.r") {
	part("skin") { fingers(); thumb(); }
	part("tape") { palm(1); fingers(0.9, false); }
}
