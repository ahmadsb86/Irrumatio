// The impulse grenade: a clay ball cracked into plates round a glowing core.
// The hand holds it at the origin; the ball's middle is 8 cm up.
// facets: 0.03
// shade: 0.5
// smooth: 50
// weighted: 1
// wear: 0.6
// worn: 0.5
// colour: shell #3d6fae
// colour: shell_dark #2b4470
include <clay.scad>
include <_grip.scad>
crack = 1.7;

// A ball of 8 sides with a flat belt and flat poles.
module ball(r) rotate(22.5) rotate_extrude($fn = 8)
	polygon([[0, -r], [r * 0.45, -r], [r * 0.85, -r * 0.7], [r * 1.02, -r * 0.25],
		[r * 1.02, r * 0.25], [r * 0.85, r * 0.7], [r * 0.45, r], [0, r]]);

// The eighth of a ball that keeps `gap` from the middle planes.
module eighth(r, gap) intersection() {
	scale([1, 1, 0.92]) ball(r);
	translate([gap, gap, gap]) cube(20);
}

// One plate, its rim falling away into the crack in two soft steps.
module plate() hull() {
	eighth(7, crack / 2 + 0.75);
	eighth(6.8, crack / 2 + 0.22);
	eighth(6.2, crack / 2);
}

module plates(up) for (i = [0:3]) rotate(i * 90) mirror([0, 0, up ? 0 : 1]) mirror([up ? 0 : 1, 0, 0]) children();

part("shell") translate([0, 0, 8]) difference() {
	for (up = [true, false]) plates(up) plate();
	// One plate has a corner knocked off, another a dent.
	translate([7.5, 0.9, 0.9]) lump(1.7, 4, 14, 0.1);
	rotate([0, -35, 215]) translate([8.3, 0, 0]) lump(1.9, 7, 16, 0.08);
}
part("sky_glow") translate([0, 0, 8]) ball(5.9);
part("shell_dark") {
	translate([0, 0, 13.6]) rotate(22.5) band(2.4, 3.4, 2.8, 8, 0.6);
	// A rivet holds each plate.
	for (up = [true, false]) translate([0, 0, 8]) plates(up) rotate([0, -33, 45]) translate([6.2, 0, 0])
		rotate([0, 90, 0]) carved([[-0.6, 1.15], [0.35, 1.1], [0.8, 0.65]], 6, 2, 0.03);
}
part("sky_glow") translate([0, 0, 15.2]) post(1.9, 1.7, 1.3, 6, 0.5);
