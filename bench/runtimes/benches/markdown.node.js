// markdown.node.js — marked parse.
// Equivalence: whitespace-normalized output length matches std/markdown.
var marked = require("marked");
var doc = require("../fixtures/md_medium.data.js");

var html = marked.parse(doc);
if (html.replace(/\s+/g, "").length !== 6303) throw new Error("shape: len");
if (html.indexOf("<h2>Section 24</h2>") === -1) throw new Error("shape: h2");

var N = 3000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += marked.parse(doc).length;
}
console.log("markdown x" + N + " chk=" + acc);
