#!/bin/bash
# Rule checks and random play for every variant.
for f in ${@:-mech/*.h}; do n=$(basename $f .h); mkdir -p runs/t/$n; cp $f runs/t/$n/mech.h; g++ -O2 -std=c++17 -Iruns/t/$n -Icore tools/test_rules.cpp -o runs/t/$n/t.exe || exit 1; printf "%-10s" $n; ./runs/t/$n/t.exe | tail -3; done
