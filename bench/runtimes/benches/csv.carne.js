// csv.carne.js — std/csv parse (headers) + stringify (2000 rows).
var csv = require("std/csv");
var doc = require("../fixtures/csv_medium.data.js");

var rows = csv.parse(doc, {headers: true});
if (rows.length !== 2000) throw new Error("shape: rows");
if (rows[0].name !== "Widget, 0") throw new Error("shape: quoted");
if (rows[7].name !== "Widget, 7") throw new Error("shape: quoted7");
if (JSON.stringify(csv.parse(csv.stringify(rows), {headers: true})) !== JSON.stringify(rows)) {
  throw new Error("shape: roundtrip");
}

var N = 200;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += csv.parse(doc, {headers: true}).length;
}
for (var j = 0; j < N; j++) {
  acc += csv.stringify(rows).length;
}
console.log("csv x" + N + " chk=" + acc);
