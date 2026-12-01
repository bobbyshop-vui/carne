// crypto_bytes.node.js — sha256 over a Buffer read off disk.
var fs = require("fs");
var c = require("crypto");
var EXPECTED = "893314e572e6e019ae7a522507a1203189b313339b49d9370578b2d646159c05";

var buf = fs.readFileSync("fixtures/crypto_input.bin");
if (buf.length !== 3446) throw new Error("shape: len " + buf.length);
if (c.createHash("sha256").update(buf).digest("hex") !== EXPECTED) {
  throw new Error("shape: sha256");
}

var N = 80000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += c.createHash("sha256").update(buf).digest("hex").length;
}
console.log("crypto_bytes x" + N + " chk=" + acc);
