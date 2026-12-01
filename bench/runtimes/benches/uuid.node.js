// uuid.node.js — crypto.randomUUID generation.
var c = require("crypto");
var RE = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

if (!RE.test(c.randomUUID())) throw new Error("shape: uuid4");

var N = 800000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += c.randomUUID().length;
}
if (!RE.test(c.randomUUID())) throw new Error("shape: uuid4 end");
console.log("uuid x" + N + " chk=" + acc);
