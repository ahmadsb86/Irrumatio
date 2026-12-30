// colour: glove #2f7f78
// colour: glove_dark #1f5558
// colour: trim #f5a83e
// colour: sleeve #8a4a40
// facets: 0.04
include <_arm_shapes.scad>

at_limb("lowerarm.r") {
	part("sleeve") tube([[24, 14, 14], [60, 15, 15], [FAR, 16.5, 16.5]]);
	part("glove") tube([[0, 10, 10.5], [8, 11.5, 12], [28, 18, 18.5]]);
	part("trim") tube([[26, 17, 17.5], [27.5, 20, 20.5], [33, 20.6, 21], [34.5, 17.5, 18]]);
}
at_limb("hand.r") {
	part("glove") { palm(1.6); fingers(1); thumb(1.2); }
	part("glove_dark") {
		hull() for (y = [-1.5, 13.5]) { knob([-86, y, 116.6], 3.4); knob([-75, y * 0.7 + 1.5, 118.2], 3); }
		for (i = [0:3]) translate([-97, FINGERS[i], 113]) rotate([0, -35, 0]) translate([0, 0, 0]) chunk([8, 5.6, 5], 1.4);
	}
}
