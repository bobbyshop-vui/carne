// json_stringify.carne.js — JSON.stringify of a 600-key object.
// Equivalence: output length equals the canonical fixture length.
var doc = require("../fixtures/json_medium.data.js");
var o = JSON.parse(doc);

var s0 = JSON.stringify(o);
if (s0.length !== doc.length) throw new Error("shape: len " + s0.length);
if (s0.indexOf('"key599"') === -1) throw new Error("shape: key599");

var N = 4000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += JSON.stringify(o).length;
}
console.log("json_stringify x" + N + " chk=" + acc);
