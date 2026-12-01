// markdown.carne.js — std/markdown toHtml (anchors off).
// Equivalence: whitespace-normalized output length + spot element.
var m = require("std/markdown");
var doc = require("../fixtures/md_medium.data.js");

var html = m.toHtml(doc, {enableAnchors: false});
if (html.replace(/\s+/g, "").length !== 6303) throw new Error("shape: len");
if (html.indexOf("<h2>Section 24</h2>") === -1) throw new Error("shape: h2");
if (html.indexOf('<pre><code class="language-js">') === -1) throw new Error("shape: code");

var N = 3000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += m.toHtml(doc, {enableAnchors: false}).length;
}
console.log("markdown x" + N + " chk=" + acc);
