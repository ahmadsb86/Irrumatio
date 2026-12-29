// The coin a mint pays out: standing on its edge, its middle at the origin.
// shade: 0.3
// smooth: 50
// weighted: 1
// wear: 0.5
// worn: 1.2
// colour: mint_ink #c46a24
include <clay.scad>

// A fat rolled rim round a flat middle.
part("amber") rotate([90, 0, 0]) rotate_extrude($fn = 10)
	polygon([[7.6, -1.8], [8.6, -2.5], [10.4, -2], [11, 0], [10.4, 2], [8.6, 2.5], [7.6, 1.8]]);
part("gold") rotate([90, 0, 0]) cylinder(h = 4, r = 7.8, center = true, $fn = 10);
part("mint_ink") rotate([0, 6, 0]) cube([5, 4.8, 5], center = true);
