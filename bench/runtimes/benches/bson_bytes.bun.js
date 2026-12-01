// bson_bytes.bun.js — bson serialize/deserialize (native Buffer path).
var b = require("bson");
var obj = JSON.parse(require("../fixtures/json_medium.data.js"));
var ORIGINAL = JSON.stringify(obj);

var back = JSON.stringify(b.deserialize(b.serialize(obj)));
if (back !== ORIGINAL) throw new Error("shape: roundtrip");

var N = 200;
var acc = 0;
for (var i = 0; i < N; i++) {
  var s = b.serialize(obj);
  acc += s.length;
  acc += JSON.stringify(b.deserialize(s)).length;
}
console.log("bson_bytes x" + N + " chk=" + acc);
