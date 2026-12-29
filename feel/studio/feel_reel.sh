#!/bin/sh
# Dev only: sh feel/studio/feel_reel.sh NAME key=value ... (see feel_reel.gd)
# Makes build/feel/NAME/: frames/, frames.csv, film.mp4, sheet.jpg (a sheet of the frames),
# ticks.csv with ticks=1, and prints feel_numbers.py's summary.
# Sheet: every=2 (one frame in 2) from=0 (first frame) columns=6 sheet=36 (pictures) width=320
cd "$(dirname "$0")/../.." || exit 1
NAME=${1:?name}
case $NAME in *[!A-Za-z0-9_-]*) echo "NAME: letters, digits, - and _ only"; exit 1 ;; esac
shift
fps=60; film=1; every=2; columns=6; width=320; from=0; sheet=36
for a in "$@"; do case $a in fps=*|film=*|every=*|columns=*|width=*|from=*|sheet=*) eval "${a%%=*}='${a#*=}'" ;; esac; done
ENGINE=$(powershell -NoProfile -Command ". tools/find_engine.ps1; Find-Engine" | tr -d '\r')
OUT=build/feel/$NAME
rm -rf "$OUT"; mkdir -p "$OUT"
touch build/feel/.gdignore # or the engine would import every frame
timeout 170 "$ENGINE" --path . --position 6000,6000 --audio-driver Dummy --fixed-fps "$fps" \
	--script res://feel/studio/feel_reel.gd -- "$@" "out=$OUT" > "$OUT/log.txt" 2>&1
grep -E "^[0-9.]+ |saved|unknown word|could not|SCRIPT ERROR|Parse Error|at: .*res:" "$OUT/log.txt" | head -60
[ -s "$OUT/frames.csv" ] || { echo "no frames, see $OUT/log.txt"; exit 1; }
if [ "$film" = 1 ]; then
	ffmpeg -y -loglevel error -framerate "$fps" -i "$OUT/frames/%04d.jpg" -c:v libx264 -crf 17 -pix_fmt yuv420p "$OUT/film.mp4"
	ffmpeg -y -loglevel error -framerate "$fps" -start_number "$from" -i "$OUT/frames/%04d.jpg" -vf \
		"drawtext=fontfile=C\\\\:/Windows/Fonts/arial.ttf:text='%{expr_int_format\\:n+$from\\:d\\:3}':fontsize=40:fontcolor=white:box=1:boxcolor=black@0.6:x=6:y=6,select='not(mod(n\\,$every))',scale=$width:-1,tile=${columns}x$((sheet / columns))" \
		-frames:v 1 -fps_mode passthrough "$OUT/sheet.jpg"
fi
python feel/studio/feel_numbers.py "$OUT"
