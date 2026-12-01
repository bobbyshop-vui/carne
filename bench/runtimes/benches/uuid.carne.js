// uuid.carne.js — std/uuid uuid4 generation.
// Equivalence: v4 format (values are random by definition).
var uuid = require("std/uuid");
var RE = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

if (!RE.test(uuid.uuid4())) throw new Error("shape: uuid4");

var N = 800000;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += uuid.uuid4().length;
}
if (!RE.test(uuid.uuid4())) throw new Error("shape: uuid4 end");
console.log("uuid x" + N + " chk=" + acc);
