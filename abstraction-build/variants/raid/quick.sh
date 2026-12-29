# check, then one watched game: quick.sh SEED [RULES]   boards go to runs/raid-oneSEED.txt
cd "$(dirname "$0")/../.."
node tools/check.js variants/raid/engine.js && node tools/one.js raid ${V:-600} "${2:-{\}}" $1 && ONE=1 node tools/show.js raid 0 1 400 > runs/raid-one$1.txt
grep -h "point\|home\|steal" runs/raid-one$1.txt | sed 's/\(turn [0-9]* [A-Z]*:\).*\(\[steal\|\[home\)/\1 .. \2/' | cut -c1-120
for n in ${BOARDS:-12 20}; do grep -A13 "^turn $n " runs/raid-one$1.txt; done
