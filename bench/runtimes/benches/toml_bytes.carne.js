// toml_bytes.carne.js — std/toml over a mmap'd file (no JS string).
var os = require("std/os");
var toml = require("std/toml");
var doc = os.readFileBytes("fixtures/toml_medium.txt");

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
console.log("toml_bytes x" + N + " chk=" + acc);
