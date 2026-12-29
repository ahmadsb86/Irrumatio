// A buildable floor: 1 x 0.1 x 1 m, its top at z = 0. The rings are in _tile.scad.
// shade: 0.2
// facets: 0.015
// smooth: 50
// weighted: 1
// wear: 0.4
// worn: 1.6
// colour: build_side #8478d2
// colour: build_pad #8478d2
include <clay.scad>
include <_tile.scad>

part("build") rings(PANEL, top = true);
part("build_edge") rings(TOP);
part("build_side") rings(SIDE);
part("build_under") rings(UNDER, bottom = true);
part("build_pad") boss(15, -8.6, -10, 4, 1.4);
