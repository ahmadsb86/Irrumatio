// colour: skin #ffd68c
// colour: knit #f2b035
// colour: knit_dark #d0702c
// facets: 0.035
include <_arm_shapes.scad>

at_limb("lowerarm.r") {
	part("knit") tube([[13, 13.5, 13.5], [22, 14.8, 14.8], [60, 15.4, 15.4], [FAR, 16.5, 16.5]]);
	part("knit_dark") {
		tube([[2, 10.5, 10.5], [3.5, 12.4, 12.4], [8, 12.4, 12.4], [9.5, 11, 11]]);
		tube([[8.5, 11.5, 11.5], [10, 13.6, 13.6], [15, 13.6, 13.6], [16.5, 12, 12]]);
	}
}
at_limb("hand.r") part("skin") { palm(); fingers(); thumb(); }
