// yaml_bytes.carne.js — std/yaml over a mmap'd file (no JS string).
var os = require("std/os");
var yaml = require("std/yaml");
var doc = os.readFileBytes("fixtures/yaml_medium.txt");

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
console.log("yaml_bytes x" + N + " chk=" + acc);
