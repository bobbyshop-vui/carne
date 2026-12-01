// json_parse.carne.js — JSON.parse over a 130KB object (600 keys).
// Equivalence: 600 top-level keys, spot-check first/last entries.
var doc = require("../fixtures/json_medium.data.js");

var o = JSON.parse(doc);
if (Object.keys(o).length !== 600) throw new Error("shape: keys");
if (o.key0.id !== 0 || o.key0.port !== 8000) throw new Error("shape: key0");
if (o.key599.id !== 599 || o.key599.port !== 8599) throw new Error("shape: key599");

var N = 2500;
var acc = 0;
for (var i = 0; i < N; i++) {
  var p = JSON.parse(doc);
  acc += p.key7.port + p.key42.port;
}
console.log("json_parse x" + N + " chk=" + acc);
