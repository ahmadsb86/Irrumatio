// Shared shapes for the clay models. Units are CENTIMETRES, Z is up, and a model
// faces -Y (Godot: 1 unit = 1 m, Y up, facing +Z). models/build.py does the change.
//
// Everything drawn must sit in a part("colour"), a name from models/palette.json.
// build.py renders the file once for each colour, with `only` set to that name.
only = "";

module part(colour) {
	if (only == "" || only == colour) children();
}

// A box standing on z = 0, its edges cut by `c`.
module chunk(size, c = 0.5) {
	x = size[0]; y = size[1]; z = size[2];
	translate([0, 0, z / 2]) hull() {
		cube([x, y - 2 * c, z - 2 * c], center = true);
		cube([x - 2 * c, y, z - 2 * c], center = true);
		cube([x - 2 * c, y - 2 * c, z], center = true);
	}
}

// A post standing on z = 0 with cut edges, `n` sides, thicker or thinner at the top.
module post(h, r1, r2, n = 8, c = 0.3) {
	cylinder(h = c, r1 = r1 - c, r2 = r1, $fn = n);
	translate([0, 0, c]) cylinder(h = h - 2 * c, r1 = r1, r2 = r2, $fn = n);
	translate([0, 0, h - c]) cylinder(h = c, r1 = r2, r2 = r2 - c, $fn = n);
}

// A faceted lump round the origin: points on a ball, each pulled in or out by up to
// `rough` (a share of r). Same seed, same lump. 14 points = a pebble, 40 = a rounder ball.
module lump(r, seed = 1, points = 26, rough = 0.12, squash = [1, 1, 1]) {
	pull = rands(1 - rough, 1 + rough, points, seed);
	hull() polyhedron(
		points = [for (i = [0:points - 1])
			let (z = 1 - 2 * (i + 0.5) / points, a = i * 137.508, s = sqrt(1 - z * z))
			[cos(a) * s * squash[0], sin(a) * s * squash[1], z * squash[2]] * r * pull[i]],
		faces = [for (i = [0:points - 3]) [i, i + 1, i + 2]]);
}
