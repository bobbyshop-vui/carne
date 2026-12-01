// xml.node.js — fast-xml-parser parse + build roundtrip (250-item catalog).
var fxp = require("fast-xml-parser");
var doc = require("../fixtures/xml_medium.data.js");

var parser = new fxp.XMLParser({ignoreAttributes: false, attributeNamePrefix: "@_"});
var builder = new fxp.XMLBuilder({ignoreAttributes: false, attributeNamePrefix: "@_"});
if (builder.build(parser.parse(doc)) !== doc) throw new Error("shape: roundtrip");

var N = 450;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += builder.build(parser.parse(doc)).length;
}
console.log("xml x" + N + " chk=" + acc);
