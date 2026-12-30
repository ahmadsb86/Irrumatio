# Clay models

Low poly, matte, golden hour. Every model is a short OpenSCAD file, so changing one
is a few lines of text.

- `src/NAME.scad` → `python models/build.py NAME` → `NAME.obj` (and `NAME_glow.obj`).
  Shared shapes are in `src/clay.scad`, colours in `palette.json`. The options a file
  can set are at the top of `build.py`.
- `sh models/import.sh [NAME...]` builds and lets the engine take the models in.
- `clay_print.tres` is the material of things, `clay_tile.tres` of builds: clay with finger marks
  (`python models/make_print.py`). `clay.tres` is plain, for what bends or flies (the marks
  would swim on it) and for the land. `clay_glow.tres` is for the `_glow` parts.
- `golden_hour.tres` + `golden_sky.gdshader` are the sky, haze and shade; the sun and
  the light on the hand are in `Main.tscn`.
- `sh models/studio/shot.sh MODE key=value...` takes a picture in the game's light
  (modes: `item`, `arena`, `play`, `menu`; see `studio/shot.gd`).

- The player is skinned: `python models/body.py`, from `src/_body.scad`. So is the first-person
  arm: `python models/body.py arm`, from `src/_arm.scad`.
- The land below the arena is baked by `python scenery/make_landscape.py`, its shadows
  too, so run it again if the sun moves.

OpenSCAD: `winget install OpenSCAD.OpenSCAD`.
