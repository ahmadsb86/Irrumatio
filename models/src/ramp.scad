// A buildable ramp: the floor slanted from x = -50, z = 0 down to x = +50, z = -100,
// so its edges meet a floor's exactly. The rings are in _tile.scad.
// shade: 0.2
// facets: 0.015
// smooth: 50
// weighted: 1
// wear: 0.4
// worn: 1.6
// colour: build_step #9489da
// colour: build_side #8478d2
// colour: build_pad #8478d2
include <clay.scad>
include <_tile.scad>

// Low ridges across the ramp at `spots`: long and gentle downhill, short uphill.
module treads(spots) {
	polyhedron(
		points = [for (x = spots) each [[x - 4, -33, -0.8], [x - 4, 33, -0.8], [x + 4, 33, -0.8], [x + 4, -33, -0.8],
			[x - 2.7, -31.8, -0.1], [x - 2.7, 31.8, -0.1], [x - 1.2, -31.5, 0], [x - 1.2, 31.5, 0]]],
		faces = [for (k = [0:len(spots) - 1]) let (o = 8 * k) each
			[[o + 1, o + 5, o + 4, o], [o + 5, o + 7, o + 6, o + 4], [o + 7, o + 2, o + 3, o + 6],
				[o, o + 4, o + 6, o + 3], [o + 2, o + 7, o + 5, o + 1]]]);
}

part("build") slant() rings(PANEL, top = true);
part("build_edge") slant() rings(TOP);
part("build_side") slant() rings(SIDE);
part("build_under") slant() rings(UNDER, bottom = true);
part("build_pad") slant() boss(15, -8.6, -10, 4, 1.4);
part("build_step") slant() treads([-28.5, -9.5, 9.5, 28.5]);
