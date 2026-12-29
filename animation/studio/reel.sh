#!/bin/sh
# Dev only: sh animation/studio/reel.sh NAME VIEW key=value ... (see reel.gd)
# Makes $REELS/NAME.mp4 and NAME.jpg, a sheet of its frames (every=2 of them by default).
E="C:/Users/Ahmad/AppData/Local/Packages/Claude_pzs8sxrjxfjjc/LocalCache/Local/SummerEngine/current/Summer.exe"
REELS=${REELS:-build/reels}
NAME=${1:?name}
shift
every=2; columns=6; width=320; from=0; sheet=36
for a in "$@"; do case $a in every=*|columns=*|width=*|from=*|sheet=*) eval "$a" ;; esac; done
rm -rf "${REELS:?}/${NAME:?}"; mkdir -p "$REELS/$NAME"
timeout 170 "$E" --path . --position 6000,6000 --fixed-fps 60 --script res://animation/studio/reel.gd -- "$@" "out=$REELS/$NAME" 2>&1 |
	grep -E "saved|SCRIPT ERROR|Parse Error|at: .*res:" | grep -v "Unrecognized UID\|tx8mq0l5u6lu" | head -${lines:-14}
ffmpeg -y -loglevel error -framerate 60 -i "$REELS/$NAME/%04d.jpg" -c:v libx264 -crf 17 -pix_fmt yuv420p "$REELS/$NAME.mp4"
ffmpeg -y -loglevel error -framerate 60 -start_number "$from" -i "$REELS/$NAME/%04d.jpg" -vf \
	"drawtext=fontfile=C\\\\:/Windows/Fonts/arial.ttf:text='%{expr_int_format\\:n+$from\\:d\\:3}':fontsize=40:fontcolor=white:box=1:boxcolor=black@0.6:x=6:y=6,select='not(mod(n\\,$every))',scale=$width:-1,tile=${columns}x$((sheet / columns))" \
	-frames:v 1 -fps_mode passthrough "$REELS/$NAME.jpg"
