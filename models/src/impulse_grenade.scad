// The impulse grenade: a clay ball cracked into plates round a glowing core.
// The hand holds it at the origin; the ball's middle is 8 cm up.
// facets: 0.06
// shade: 0.5
// colour: shell #3d6fae
// colour: shell_dark #2b4470
include <clay.scad>
crack = 1.7;

// A ball of 8 sides with a flat belt and flat poles.
module ball(r) rotate(22.5) rotate_extrude($fn = 8)
	polygon([[0, -r], [r * 0.45, -r], [r * 0.85, -r * 0.7], [r * 1.02, -r * 0.25],
		[r * 1.02, r * 0.25], [r * 0.85, r * 0.7], [r * 0.45, r], [0, r]]);

part("shell") translate([0, 0, 8]) difference() {
	scale([1, 1, 0.92]) ball(7);
	ball(5);
	cube([20, crack, 20], center = true);
	cube([crack, 20, 20], center = true);
	cube([20, 20, crack], center = true);
}
part("sky_glow") translate([0, 0, 8]) ball(5.9);
part("shell_dark") translate([0, 0, 13.6]) post(2.2, 3.3, 2.7, 8, 0.6);
part("sky_glow") translate([0, 0, 15.2]) post(1.9, 1.7, 1.3, 6, 0.5);
