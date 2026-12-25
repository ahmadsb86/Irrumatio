const { parentPort } = require('node:worker_threads'), Module = require('node:module'), path = require('node:path');
const { playMatch } = require('./match.js');
const engines = new Map();
parentPort.on('message', ({ id, source, file, job }) => {
  try {
    if (source) { // the engine exactly as it was when the request was made
      const m = new Module(file, module);
      m.filename = file; m.paths = Module._nodeModulePaths(path.dirname(file));
      m._compile(source, file);
      if (engines.size > 30) engines.clear();
      engines.set(id, m.exports);
    }
    parentPort.postMessage(playMatch(engines.get(id), job));
  } catch (e) { parentPort.postMessage({ error: e.stack || String(e) }); }
});
