// toml.node.js — smol-toml parse + stringify (66-key doc).
var toml = require("smol-toml");
var doc = require("../fixtures/toml_medium.data.js");

var o = toml.parse(doc);
if (Object.keys(o).length !== 66) throw new Error("shape: keys");
if (o.svc0.host !== "node0.local" || o.svc0.port !== 8000) throw new Error("shape: svc0");
if (JSON.stringify(toml.parse(toml.stringify(o))) !== JSON.stringify(o)) {
  throw new Error("shape: roundtrip");
}

var N = 4000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += toml.parse(doc).svc7.port;
}
var obj = toml.parse(doc);
for (var j = 0; j < N; j++) {
  acc += toml.stringify(obj).length;
}
console.log("toml x" + N + " chk=" + acc);
