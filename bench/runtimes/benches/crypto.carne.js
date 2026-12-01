// crypto.carne.js — std/crypto sha256 hex over a 3.5KB input.
var crypto = require("std/crypto");
var input = require("../fixtures/crypto_input.data.js");
var EXPECTED = "893314e572e6e019ae7a522507a1203189b313339b49d9370578b2d646159c05";

if (crypto.hash.sha256hex(input) !== EXPECTED) throw new Error("shape: sha256");

var N = 80000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += crypto.hash.sha256hex(input).length;
}
console.log("crypto x" + N + " chk=" + acc);
