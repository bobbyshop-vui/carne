// bson_bytes.carne.js — std/bson stringifyBytes + parse(Uint8Array).
// Equivalence: deserialized JSON equals the original JSON.
var bson = require("std/bson");
var obj = JSON.parse(require("../fixtures/json_medium.data.js"));
var ORIGINAL = JSON.stringify(obj);

var back = JSON.stringify(bson.parse(bson.stringifyBytes(obj)));
if (back !== ORIGINAL) throw new Error("shape: roundtrip");

var N = 200;
var acc = 0;
for (var i = 0; i < N; i++) {
  var s = bson.stringifyBytes(obj);
  acc += s.length;
  acc += JSON.stringify(bson.parse(s)).length;
}
console.log("bson_bytes x" + N + " chk=" + acc);
