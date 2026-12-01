// crypto_bytes.carne.js — sha256 over a Uint8Array from mmap'd file.
// Zero JS-string conversion: readFileBytes mmaps, readBytesParam memcpys.
var os = require("std/os");
var crypto = require("std/crypto");
var EXPECTED = "893314e572e6e019ae7a522507a1203189b313339b49d9370578b2d646159c05";

var u8 = os.readFileBytes("fixtures/crypto_input.bin");
if (u8.length !== 3446) throw new Error("shape: len " + u8.length);
if (crypto.hash.sha256hex(u8) !== EXPECTED) throw new Error("shape: sha256");

var N = 80000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += crypto.hash.sha256hex(u8).length;
}
console.log("crypto_bytes x" + N + " chk=" + acc);
