// bson.carne.js — std/bson stringify + parse roundtrip (600-key object).
// Equivalence: deserialized JSON equals the original JSON.
var bson = require("std/bson");
var obj = JSON.parse(require("../fixtures/json_medium.data.js"));
var ORIGINAL = JSON.stringify(obj);

var back = JSON.stringify(bson.parse(bson.stringify(obj)));
if (back !== ORIGINAL) throw new Error("shape: roundtrip");

var N = 200;
var acc = 0;
for (var i = 0; i < N; i++) {
  var s = bson.stringify(obj);
  acc += s.length;
  acc += JSON.stringify(bson.parse(s)).length;
}
console.log("bson x" + N + " chk=" + acc);
