#!/bin/sh
# Dev only: rebuilds changed models and lets the engine take them in, then puts back
# the files the engine rewrites for no reason. Run from the project's folder.
E="C:/Users/Ahmad/AppData/Local/Packages/Claude_pzs8sxrjxfjjc/LocalCache/Local/SummerEngine/current/Summer.exe"
python models/build.py "$@" && timeout 200 "$E" --headless --path . --import 2>&1 | grep -E "ERROR|Parse" | grep -v "tx8mq0l5u6lu\|chkblam1vn1i1\|prototypebits_texture"
git checkout -q -- Assets/Animations_Source Assets/Textures Assets/*.import addons fonts icon.svg.import
git ls-files -m -- '*.import' | xargs -r git checkout -q --
true
