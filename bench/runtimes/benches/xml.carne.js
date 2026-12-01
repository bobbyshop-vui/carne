// xml.carne.js — std/xml parse + stringify roundtrip (250-item catalog).
// Equivalence: exact roundtrip (stringify(parse(doc)) === doc).
var x = require("std/xml");
var doc = require("../fixtures/xml_medium.data.js");

if (x.stringify(x.parse(doc)) !== doc) throw new Error("shape: roundtrip");

var N = 450;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += x.stringify(x.parse(doc)).length;
}
console.log("xml x" + N + " chk=" + acc);
