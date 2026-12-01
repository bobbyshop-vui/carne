// yaml.carne.js — std/yaml parse + stringify (67-key doc).
// Equivalence: key count, spot field, stringify re-parses identically.
var yaml = require("std/yaml");
var doc = require("../fixtures/yaml_medium.data.js");

var o = yaml.parse(doc);
if (Object.keys(o).length !== 67) throw new Error("shape: keys");
if (o.svc0.host !== "node0.local" || o.svc0.port !== 8000) throw new Error("shape: svc0");
if (JSON.stringify(yaml.parse(yaml.stringify(o))) !== JSON.stringify(o)) {
  throw new Error("shape: roundtrip");
}

var N = 2000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += yaml.parse(doc).svc7.port;
}
var obj = yaml.parse(doc);
for (var j = 0; j < N; j++) {
  acc += yaml.stringify(obj).length;
}
console.log("yaml x" + N + " chk=" + acc);
