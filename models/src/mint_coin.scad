// The coin a mint pays out: standing on its edge, its middle at the origin.
// shade: 0.3
// colour: mint_ink #c46a24
include <clay.scad>

module disc(r, thick, n = 10) { rotate([90, 0, 0]) translate([0, 0, -thick / 2]) cylinder(h = thick, r = r, $fn = n); }

part("amber") hull() { disc(9.4, 4); disc(11, 2); }
part("gold") disc(7.6, 5);
part("mint_ink") cube([5, 5.8, 5], center = true);
