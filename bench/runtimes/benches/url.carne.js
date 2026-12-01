// url.carne.js — std/url parse over 60 varied URLs.
// Equivalence: canonical scheme|hostname|port|path|query|fragment subset.
var url = require("std/url");
var urls = require("../fixtures/urls.data.js");

function canon(o) {
  var q = "";
  if (o.query instanceof Array) {
    var parts = [];
    for (var i = 0; i < o.query.length; i++) parts.push(o.query[i].key + "=" + o.query[i].value);
    q = parts.join("&");
  } else if (typeof o.query === "string") {
    q = o.query;
  }
  return o.scheme + "|" + o.hostname + "|" + (o.port || "") + "|" + o.path + "|" + q + "|" + (o.fragment || "");
}

var c1 = canon(url.parse(urls[0]));
if (c1 !== "https|host0.example.com|8000|/p/0/x|q=0&lang=en|frag0") {
  throw new Error("shape: url1 got " + c1);
}

var N = 10000;
var acc = 0;
for (var i = 0; i < N; i++) {
  for (var u = 0; u < urls.length; u++) {
    acc += canon(url.parse(urls[u])).length;
  }
}
console.log("url x" + N + " chk=" + acc);
