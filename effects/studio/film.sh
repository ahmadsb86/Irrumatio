#!/bin/sh
# Dev only: ./film.sh NAME key=value ... (see effects/studio/film.gd). Leaves
# FILM=film_x uses another script of scenes that extends film.gd.
# $OUT/NAME.mp4 (half speed) and $OUT/NAME.png (every EVERY-th frame on one sheet).
E="C:/Users/Ahmad/AppData/Local/Packages/Claude_pzs8sxrjxfjjc/LocalCache/Local/SummerEngine/current/Summer.exe"
OUT="${OUT:-$TEMP/irrumatio-film}"
F="$OUT/$1-frames"
rm -rf "$F"; mkdir -p "$F"
F=$(cygpath -m "$F")
timeout 120 "$E" --path . --position 6000,6000 --fixed-fps 60 --audio-driver Dummy --script "res://effects/studio/${FILM:-film}.gd" -- "$@" "out=$F" 2>&1 | grep -E "filmed|ERROR|WARN|at:" | grep -v "pending spawn" | head -20
ffmpeg -v error -y -framerate 30 -i "$F/%04d.jpg" -pix_fmt yuv420p -crf 18 "$OUT/$1.mp4"
ffmpeg -v error -y -start_number 5 -i "$F/%04d.jpg" -vf "select='not(mod(n,${EVERY:-3}))',scale=${WIDE:-480}:-1,tile=4x${ROWS:-4}" -frames:v 1 -update 1 "$OUT/$1.png"
echo "$OUT/$1.png"
