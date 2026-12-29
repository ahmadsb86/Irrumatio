#!/bin/sh
# Dev only: ./shot.sh MODE key=value ... (see models/studio/shot.gd)
E="C:/Users/Ahmad/AppData/Local/Packages/Claude_pzs8sxrjxfjjc/LocalCache/Local/SummerEngine/current/Summer.exe"
timeout 90 "$E" --path . --position 6000,6000 --script res://models/studio/shot.gd -- "$@" 2>&1 | grep -E "saved|measured|ERROR|WARN|at:" | head -30
