// A floor of a team's home, never broken: the floor's shape in mint and teal, with
// a pad in each corner. The middle stays free for the flag.
// shade: 0.2
// facets: 0.015
// smooth: 40
// colour: home #56b8a4
// colour: home_pad #8fe3c4
// colour: home_studs #8fe3c4
// colour: home_side #3f988c
include <clay.scad>
include <_tile.scad>

part("home") rings(PANEL, top = true);
part("mint") rings(concat(TOP_IN, [for (i = [1:4]) RIM[i]]));
part("home_side") rings(SIDE);
part("teal") rings(UNDER, bottom = true);
part("home_pad") boss(15, -8.6, -10, 4, 1.4);
part("home_studs") boss(6.5, -0.8, 0, spots = [for (c = CORNERS) c * 30]);
