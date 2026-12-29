// A mint: the floor's shape in amber, a chunky coin with a square middle set in it.
// shade: 0.25
// facets: 0.02
// smooth: 50
// weighted: 1
// wear: 0.4
// worn: 1.6
// colour: mint_side #e08c30
// colour: mint_under #b8672c
// colour: mint_ink #c46a24
// colour: mint_hole #c46a24
// colour: mint_coin #ffc85a
// colour: mint_pad #ffc85a
include <clay.scad>
include <_tile.scad>

part("amber") rings(PANEL, top = true);
part("gold") rings(TOP);
part("mint_side") rings(SIDE);
part("mint_under") rings(UNDER, bottom = true);
part("mint_pad") boss(26, -8.6, -10, 8, 1.4, 22.5);
part("mint_ink") boss(27.5, -0.8, -0.5, 10, 0.5);
part("mint_coin") boss(24.5, -0.5, 0.2, 10, 2, soft = true);
part("mint_hole") boss(9.5, 0.2, 0.3, 4, 0.3, 45);
