# bash variants/towers/try.sh SEED FROM TO EVERY RULES VISITS : one watched game
cd "$(dirname "$0")/../.."
node tools/check.js variants/towers/engine.js "${5:-{\}}" && node tools/one.js towers ${6:-600} "${5:-{\}}" $1 && ONE=1 node variants/towers/see.js 0 $2 $3 $4
