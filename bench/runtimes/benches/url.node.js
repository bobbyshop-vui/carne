// url.node.js — WHATWG URL parse over 60 varied URLs.
var urls = require("../fixtures/urls.data.js");

function canon(u) {
  var port = u.port === "" ? "" : parseInt(u.port, 10);
  var scheme = u.protocol.charAt(u.protocol.length - 1) === ":" ?
    u.protocol.slice(0, -1) : u.protocol;
  var q = u.search.charAt(0) === "?" ? u.search.slice(1) : u.search;
  var f = u.hash.charAt(0) === "#" ? u.hash.slice(1) : u.hash;
  return scheme + "|" + u.hostname + "|" + port + "|" + u.pathname + "|" + q + "|" + f;
}

var c1 = canon(new URL(urls[0]));
if (c1 !== "https|host0.example.com|8000|/p/0/x|q=0&lang=en|frag0") {
  throw new Error("shape: url1 got " + c1);
}

var N = 10000;
var acc = 0;
for (var i = 0; i < N; i++) {
  for (var u = 0; u < urls.length; u++) {
    acc += canon(new URL(urls[u])).length;
  }
}
console.log("url x" + N + " chk=" + acc);
