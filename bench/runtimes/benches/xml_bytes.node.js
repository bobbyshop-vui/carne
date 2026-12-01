// xml_bytes.node.js — fast-xml-parser roundtrip over a Buffer.
var fs = require("fs");
var fxp = require("fast-xml-parser");
var doc = fs.readFileSync("fixtures/xml_medium.txt");

var parser = new fxp.XMLParser({ignoreAttributes: false, attributeNamePrefix: "@_"});
var builder = new fxp.XMLBuilder({ignoreAttributes: false, attributeNamePrefix: "@_"});
var back = builder.build(parser.parse(doc));
if (back.length !== doc.length) throw new Error("shape: roundtrip len");
if (back.indexOf('<item id="i249"') === -1) throw new Error("shape: spot");

var N = 450;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += builder.build(parser.parse(doc)).length;
}
console.log("xml_bytes x" + N + " chk=" + acc);
