// The first-person arm, in the figure's own frame like _body.scad (models/body.py arm):
// the right arm lies along X, the hand (-X) shut round a handle along Y through GRIP,
// thumb side -Y. The arm is one stiff piece on the forearm's bone, long enough to leave
// the view, so nothing in it can bend: there is no upper arm.
// colour: skin #ffd68c
// colour: knit #f2b035
// colour: knit_dark #d0702c
// facets: 0.035
include <clay.scad>
limb = "";
WRIST = [-71.3, 0, 110.7];
GRIP = [-88.3, 0, 104.9];
FAR = 190;  // how far back it reaches from the wrist

module at_limb(name) { if (limb == "" || limb == name) children(); }
// A stretch of arm through [distance back from the wrist, radius].
module tube(list) for (i = [1:len(list) - 1]) hull() for (r = [list[i - 1], list[i]])
	translate(WRIST + [r[0], 0, 0]) rotate([0, 90, 0]) rotate(12) cylinder(h = 0.01, r = r[1], $fn = 9);

at_limb("lowerarm.r") {
	part("knit") tube([[13, 13.5], [22, 14.8], [60, 15.4], [FAR, 16.5]]);
	part("knit_dark") {
		tube([[2, 10.5], [3.5, 12.4], [8, 12.4], [9.5, 11]]);
		tube([[8.5, 11.5], [10, 13.6], [15, 13.6], [16.5, 12]]);
	}
}
// No fingers and no thumb, only a ball of clay (Haiqa, 2026-12-30).
at_limb("hand.r") part("skin") hull() {
	translate(GRIP + [1, 4, 0]) rotate([20, 15, 0]) scale([14, 15, 14]) sphere(1, $fn = 10);
	translate(WRIST) sphere(8.6, $fn = 8);
}
