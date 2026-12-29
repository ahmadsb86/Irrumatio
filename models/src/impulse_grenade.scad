// The impulse grenade: a clay ball cracked into plates round a glowing core.
// The hand holds it at the origin; the ball's middle is 8 cm up.
// facets: 0.06
// shade: 0.5
// colour: shell #3d6fae
// colour: shell_dark #2b4470
include <clay.scad>
crack = 1.7;

// A ball of 8 sides, a little flat at the poles.
module ball(r) rotate(22.5) sphere(r, $fn = 8);

part("shell") translate([0, 0, 8]) difference() {
	ball(7.2);
	ball(5.2);
	cube([20, crack, 20], center = true);
	cube([crack, 20, 20], center = true);
	cube([20, 20, crack], center = true);
}
part("sky_glow") translate([0, 0, 8]) ball(6.2);
part("shell_dark") translate([0, 0, 13.6]) post(2.6, 3.3, 2.7, 8, 0.6);
part("sky_glow") translate([0, 0, 15.6]) post(2.2, 1.7, 1.3, 6, 0.5);
