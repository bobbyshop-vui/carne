// xml_bytes.carne.js — std/xml roundtrip over a mmap'd file.
var os = require("std/os");
var x = require("std/xml");
var doc = os.readFileBytes("fixtures/xml_medium.txt");

var back = x.stringify(x.parse(doc));
if (back.length !== doc.length) throw new Error("shape: roundtrip len");
if (back.indexOf('<item id="i249"') === -1) throw new Error("shape: spot");

var N = 450;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += x.stringify(x.parse(doc)).length;
}
console.log("xml_bytes x" + N + " chk=" + acc);
