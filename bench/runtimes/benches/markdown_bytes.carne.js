// markdown_bytes.carne.js — std/markdown over a mmap'd file.
var os = require("std/os");
var m = require("std/markdown");
var doc = os.readFileBytes("fixtures/md_medium.txt");

var html = m.toHtml(doc, {enableAnchors: false});
if (html.replace(/\s+/g, "").length !== 6303) throw new Error("shape: len");
if (html.indexOf("<h2>Section 24</h2>") === -1) throw new Error("shape: h2");

var N = 3000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += m.toHtml(doc, {enableAnchors: false}).length;
}
console.log("markdown_bytes x" + N + " chk=" + acc);
