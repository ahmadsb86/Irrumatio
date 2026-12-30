// Shared by the first-person arms (_arm_*.scad). The figure's own frame, like _body.scad:
// the right arm lies along X, the hand (-X) shut round a handle along Y through GRIP,
// thumb side -Y. The arm is one stiff piece on the forearm's bone, long enough to leave
// the view, so nothing in it can bend: there is no upper arm.
include <clay.scad>
limb = "";
WRIST = [-71.3, 0, 110.7];
GRIP = [-88.3, 0, 104.9];
FAR = 190;  // how far back it reaches from the wrist

module at_limb(name) { if (limb == "" || limb == name) children(); }
module knob(at, r) { translate(at) rotate([0, 20, 10]) sphere(r, $fn = 8); }
module chain(at, r) { for (i = [1:len(at) - 1]) hull() { knob(at[i - 1], r[i - 1]); knob(at[i], r[i]); } }
// A stretch of arm through [distance back from the wrist, half height, half width].
module tube(list, n = 9) {
	for (i = [1:len(list) - 1]) hull() for (r = [list[i - 1], list[i]])
		translate(WRIST + [r[0], 0, 0]) rotate([0, 90, 0]) scale([r[1], r[2], 1]) rotate(12) cylinder(h = 0.01, r = 1, $fn = n);
}
FINGERS = [-3.6, 3.2, 9.8, 15.8];  // where along the handle, first finger to little one
THICK = [4.1, 4.2, 4, 3.5];
module fingers(grow = 0, tips = true) for (i = [0:3]) {
	y = FINGERS[i]; r = THICK[i] + grow; out = [0, 1, 0, -1.6][i];
	at = [[-85, y, 113.6], [-96 - out, y, 111.6], [-99 - out, y, 102], [-92, y, 95.5], [-85, y, 96.5]];
	chain([for (k = [0:(tips ? 4 : 1)]) at[k]], [r, r, r * 0.97, r * 0.92, r * 0.85]);
}
module palm(grow = 0) hull() {
	knob(WRIST + [1, 1, 0], 8.6 + grow);
	for (y = [-2.6, 14.6]) { knob([-85, y, 112.6], 4.4 + grow); knob([-80, y, 101], 4.4 + grow); }
}
module thumb(grow = 0) chain([[-73, -4, 106], [-79.5, -9.5, 99], [-87.5, -9, 93.5], [-94, -6.5, 92.5]],
	[6 + grow, 5.2 + grow, 4.7 + grow, 3.9 + grow]);
