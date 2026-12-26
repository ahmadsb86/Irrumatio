// Makes engine.js from base.js (an untouched copy of wings) plus plan.js, so the rules cannot drift.
const fs = require('node:fs'), at = f => __dirname + '/' + f;
let e = fs.readFileSync(at('base.js'), 'utf8').replace(/\r\n/g, '\n');
const swap = (a, b) => { if (e.split(a).length !== 2) throw Error('not exactly once: ' + a); e = e.replace(a, () => b); };
swap("  const TUNE = {", "  const TUNE_OLD = {");
swap("  function guess(s) {", "  function guessOld(s) {");
e = e.replace(/TUNE\.(near|tempo|stock|light|lamp|held|race|spread)\b/g, 'TUNE_OLD.$1');
swap("  function legal(s, out) {", "  function legalAll(s, out) {");
swap("  function key(s) {\n", "  function key(s) {\n    if (s.log) thinker = s.turn; // only the real game has a log: whoever thinks now\n");
swap("  // A number that is the same only for the same position", fs.readFileSync(at('plan.js'), 'utf8') + "\n  // A number that is the same only for the same position");
swap("    wipe: true, ", "    brain: [6, 6],           // NOT a rule: which bot brain each side thinks with (0 the old one), for fair tests\n    wipe: true, ");
swap("name: 'Wings'", "name: 'Planner'");
swap("ACTION_NAMES, TUNE,", "ACTION_NAMES, TUNE, features, FEATURES, legalAll, guessOld, reach2,");
fs.writeFileSync(at('engine.js'), e);
