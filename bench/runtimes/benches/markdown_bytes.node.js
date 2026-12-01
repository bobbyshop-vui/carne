// markdown_bytes.node.js — marked over a file (string-converted, as the lib requires).
var fs = require("fs");
var marked = require("marked");
var doc = fs.readFileSync("fixtures/md_medium.txt", "utf8");

var html = marked.parse(doc);
if (html.replace(/\s+/g, "").length !== 6303) throw new Error("shape: len");
if (html.indexOf("<h2>Section 24</h2>") === -1) throw new Error("shape: h2");

var N = 3000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += marked.parse(doc).length;
}
console.log("markdown_bytes x" + N + " chk=" + acc);
