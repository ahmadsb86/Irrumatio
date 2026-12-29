// A floor of a team's home, never broken: the floor's shape in mint and teal, with
// a pad in each corner. The middle stays free for the flag.
// shade: 0.2
// facets: 0.015
// smooth: 40
// colour: home #43a692
// colour: home_pad #78dcbb
// colour: home_studs #78dcbb
// colour: home_rim #78dcbb
// colour: home_side #358a7c
include <clay.scad>
include <_tile.scad>

part("home") rings(PANEL, top = true);
part("home_rim") rings(concat(TOP_IN, [for (i = [1:4]) RIM[i]]));
part("home_side") rings(SIDE);
part("teal") rings(UNDER, bottom = true);
part("home_pad") boss(15, -8.6, -10, 4, 1.4);
part("home_studs") boss(6.5, -0.8, 0, spots = [for (c = CORNERS) c * 30]);
