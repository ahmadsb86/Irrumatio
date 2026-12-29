// What the three teleport shapes share. Drawn flat in XY, then stood up so the face
// looks at -Y. White is dyed in the team's colour by the game (teleport_emblem.gd),
// grey becomes a darker shade of it.
include <clay.scad>
deep = 3.4;     // half the thickness
core = 4.3;     // the glowing core in the middle (CORE in teleport_beam.gd)

module stood_up() { rotate([90, 0, 0]) children(); }

// A plump slab from a flat convex shape: full size in the middle, its edges rolled off.
module plump(half = deep, cut = 1.5) hull() {
	linear_extrude(2 * (half - cut), center = true) children();
	linear_extrude(2 * (half - cut * 0.35), center = true) offset(delta = -cut * 0.35) children();
	linear_extrude(2 * half, center = true) offset(delta = -cut) children();
}

// An arm pointing at `angle`, a little wider at its blunt end, like a rolled lump.
module arm(angle, reach, near, far) rotate(angle)
	polygon([
	[-1, -near], [reach - 1.9, -far], [reach - 0.5, 0.8 - far], [reach, 2.2 - far],
	[reach, far - 2.2], [reach - 0.5, far - 0.8], [reach - 1.9, far], [-1, near]]);

// Four arms and the round seat of the core. `turns` and `reach` are one per arm, so no
// two are quite the same.
module four_arms(turns, reach) stood_up() difference() {
	union() {
		for (i = [0:3]) plump() arm(turns[i], reach[i], 3.5, 4.5);
		rotate(turns[0] + 15) plump(deep + 0.7, 1.2) circle(6.4, $fn = 6);
	}
	for (side = [0, 180]) rotate([side, 0, 0]) translate([0, 0, 1.6])
		rotate(turns[0] + 15) cylinder(h = 4, r1 = core - 0.3, r2 = core + 1.5, $fn = 6);
}

// The darker edge round them.
module arms_edge(turns, reach) stood_up() for (i = [0:3]) linear_extrude(2.6, center = true)
	offset(delta = 0.75) arm(turns[i], reach[i] - 0.1, 3.5, 4.5);
