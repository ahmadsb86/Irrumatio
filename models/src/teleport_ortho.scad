// The + on a teleport piece, round the origin.
// shade: 0.35
// facets: 0.04
// colour: white #ffffff
// colour: grey #b4b4b4
include <_teleport_shape.scad>

turns = [0, 91, 180.5, 269.5];
reach = [13.8, 13.7, 13.9, 13.7];
part("white") four_arms(turns, reach);
part("grey") arms_edge(turns, reach);
