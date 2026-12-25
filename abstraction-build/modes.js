// Every rule set the page can play. Each engine file puts itself in window.BuildGame;
// index.html loads one and then calls addMode() to keep it under its own name.
'use strict';
const MODES = [];
function addMode(id) { MODES.push({ id, G: window.BuildGame, info: window.BuildGame.INFO || { name: id, tagline: '', rules: [] } }); }
