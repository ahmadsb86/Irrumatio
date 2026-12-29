// The X on a teleport piece, round the origin.
// shade: 0.35
// facets: 0.04
// colour: white #ffffff
// colour: grey #b4b4b4
include <_teleport_shape.scad>

turns = [45, 136.5, 224, 315.5];
reach = [15.6, 15.9, 15.7, 15.5];
part("white") four_arms(turns, reach);
part("grey") arms_edge(turns, reach);
