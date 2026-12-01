// yaml.node.js — js-yaml parse + dump (67-key doc).
var yaml = require("js-yaml");
var doc = require("../fixtures/yaml_medium.data.js");

var o = yaml.load(doc);
if (Object.keys(o).length !== 67) throw new Error("shape: keys");
if (o.svc0.host !== "node0.local" || o.svc0.port !== 8000) throw new Error("shape: svc0");
if (JSON.stringify(yaml.load(yaml.dump(o))) !== JSON.stringify(o)) {
  throw new Error("shape: roundtrip");
}

var N = 2000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += yaml.load(doc).svc7.port;
}
var obj = yaml.load(doc);
for (var j = 0; j < N; j++) {
  acc += yaml.dump(obj).length;
}
console.log("yaml x" + N + " chk=" + acc);
