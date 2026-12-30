// The first-person arm, in the figure's own frame like _body.scad (models/body.py arm):
// the right arm lies along X, its hand (-X) round a handle along Y through GRIP, thumb
// side -Y. Hand and arm are ONE stiff piece on the forearm's bone, on one straight line
// through the grip, so no wrist or elbow can bend. Long enough to leave the view.
// colour: skin #ffd68c
// colour: knit #f2b035
// colour: knit_dark #d0702c
// facets: 0.035
// shade: 0.4
include <clay.scad>
limb = "";
GRIP = [-88.3, 0, 104.9];
// The middle of the hand, a little toward the butt of what it holds.
HAND = GRIP + [0, 6, 0];
WRIST = HAND + [17, 0, 0];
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
	// No fingers and no thumb, only a ball of clay (Haiqa, 2026-12-30).
	part("skin") hull() {
		translate(HAND + [1, 0, 0]) rotate([20, 15, 0]) sphere(14.5, $fn = 10);
		translate(WRIST) rotate([0, 90, 0]) rotate(12) cylinder(h = 4, r = 10, $fn = 9);
	}
}
