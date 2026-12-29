// The player's figure, standing with its arms out: every limb where the rig's bones
// have it (100 units = 1 rig unit; the game shows the figure at 0.3). Made into skinned
// meshes by models/body.py, which asks for one `limb` at a time. Only the right side
// (-X) is modelled, the left is its mirror. Each limb is stiff and turns with its bone,
// so neighbours overlap in balls round the joints.
// colour: skin #f6dcb8
// colour: knit #f2b035
// colour: knit_dark #c97a26
// colour: cloth #6a3b3a
// colour: cloth_dark #46282f
// colour: eye #2b1a24
// colour: blush #ee8a66
// facets: 0.035
include <clay.scad>
limb = "";  // the one to draw, or all of them

// Joints, from the rig: shoulder, elbow, wrist, grip, hip, knee, ankle, ball of the foot.
SHOULDER = [-21.2, 0, 110.7];
ELBOW = [-45.4, 1.4, 110.7];
WRIST = [-71.3, 0, 110.7];
GRIP = [-88.3, 0, 104.9];
HIP = [-17.1, 0, 51.9];
KNEE = [-17.1, -0.8, 29.2];
ANKLE = [-17.1, 1.9, 14.5];
TOE = [-17.1, -9.6, 2.6];

module at_limb(name) { if (limb == "" || limb == name) children(); }

// A lump through rings of [height, half width, half depth, forward shift].
module rings(list, n = 8, turn = 22.5) {
	hull() for (r = list)
		translate([0, -r[3], r[0]]) scale([r[1], r[2], 1]) rotate(turn) cylinder(h = 0.01, r = 1, $fn = n);
}
module knob(at, r) { translate(at) rotate([0, 20, 0]) sphere(r, $fn = 8); }
// A stretch of limb between two joints, round at both.
module limb(a, b, r1, r2) { hull() { knob(a, r1); knob(b, r2); } }

// ---- head
HEAD = [[121, 25, 24, 3], [131, 42, 39, 3], [150, 50, 46, 2], [178, 50, 46, 0], [200, 41, 38, 0], [213, 22, 20, 0]];
module skull(grow = 0) rings([for (r = HEAD) [r[0] + grow * (r[0] - 165) / 48, r[1] + grow, r[2] + grow, r[3]]], 10, 18);
// Above a line that climbs from the nape to the forehead.
module brim(low, high) translate([0, 0, 176]) rotate([-24, 3, 0]) translate([-90, -90, low]) cube([180, 180, high - low]);

at_limb("head") {
	part("skin") {
		skull();
		translate([0, -47, 149]) rotate([10, 0, 0]) scale([6.5, 6, 5]) rotate(30) sphere(1, $fn = 6);
	}
	part("cloth") {
		intersection() { skull(4); brim(4, 90); }
		translate([-3, 4, 221]) rotate([12, 8, 0]) lump(10, 5, 16, 0.08);
	}
	part("cloth_dark") intersection() { skull(7); brim(-5, 8); }
	part("eye") for (s = [-1, 1]) translate([s * 18.5, -43.2, 158])
		rotate([-3, 0, s * 17]) scale([6.3, 4, 10]) rotate([90, 0, 0]) sphere(1, $fn = 8);
	part("blush") for (s = [-1, 1]) translate([s * 31, -37, 143.5])
		rotate([4, 0, s * 34]) scale([7, 3, 4.6]) rotate([90, 0, 0]) sphere(1, $fn = 6);
}

// ---- trunk
at_limb("chest") {
	part("knit") rings([[90, 32, 26, 0], [98, 33, 27, 1], [112, 28, 23, 0], [120, 19, 17, 0]]);
	part("knit_dark") rings([[113, 20, 19, 1], [116, 24, 23, 1], [122, 24, 23, 1], [126, 19, 18, 1]], 8, 10);
}
at_limb("spine") {
	part("knit") rings([[60, 32, 27, 0], [70, 34, 29, 2], [88, 33, 27, 1], [98, 29, 23, 0]]);
	part("knit_dark") rings([[56, 31, 27, 0], [58, 34, 30, 0], [65, 34.5, 30.5, 0], [67, 32, 28, 0]]);
}
at_limb("hips") part("cloth") rings([[38, 17, 15, 0], [45, 28, 23, 0], [62, 31, 26, 0]]);

// ---- right arm
at_limb("upperarm.r") part("knit") {
	limb(SHOULDER, ELBOW, 12.5, 10.6);
}
at_limb("lowerarm.r") {
	part("knit") limb(ELBOW, WRIST + [10, 0, 0], 10.5, 11.8);
	part("knit_dark") translate(WRIST + [7, 0, 0]) rotate([0, -90, 0]) post(9, 13, 13.4, 8, 1.6);
}
// A mitten shut round a handle that lies along Y through GRIP, thumb over the fingers.
at_limb("hand.r") part("skin") {
	knob(WRIST, 9);
	hull() {
		translate(WRIST + [-3, 0, 0]) rotate([0, -90, 0]) cylinder(h = 1, r = 8, $fn = 8);
		translate([-84, 0, 110]) chunk([16, 24, 10], 3.5);
	}
	translate([-88.5, 1, 93]) chunk([21, 24, 25], 5.5);
	hull() {
		translate([-78, -10, 108]) sphere(5.4, $fn = 7);
		translate([-83, -13.5, 101]) sphere(5.2, $fn = 7);
	}
	hull() {
		translate([-83, -13.5, 101]) sphere(5.2, $fn = 7);
		translate([-91, -12, 95.5]) sphere(4.4, $fn = 7);
	}
}

// ---- right leg
at_limb("upperleg.r") part("cloth") {
	limb(HIP, KNEE, 12.5, 10.8);
}
at_limb("lowerleg.r") part("cloth") {
	limb(KNEE, ANKLE + [0, 0, 3], 10.8, 11.5);
}
at_limb("foot.r") part("cloth_dark") {
	translate([-17.1, 0.5, 0]) rings([[0, 11, 12, 0], [3, 12.5, 14, 0], [13, 12.5, 13.5, 0], [18, 10.5, 11, 0]]);
	hull() for (y = [0, -9.6]) translate([-17.1, y, 0]) rings([[0, 10.5, 9, 0], [3, 12, 10, 0], [9, 10.5, 9, 0]]);
}
at_limb("toes.r") part("cloth_dark")
	translate([-17.1, -11.6, 0]) rings([[0, 10.5, 12, 0], [3, 12.4, 14.4, 0], [9, 11.5, 12.5, -1], [12.5, 7.5, 7, -2]]);
