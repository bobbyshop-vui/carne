// csv.node.js — csv-parse (columns) + csv-stringify (2000 rows).
var p = require("csv-parse/sync");
var s = require("csv-stringify/sync");
var doc = require("../fixtures/csv_medium.data.js");
var COLS = ["id", "name", "host", "port", "enabled", "note"];

var rows = p.parse(doc, {columns: true});
if (rows.length !== 2000) throw new Error("shape: rows");
if (rows[0].name !== "Widget, 0") throw new Error("shape: quoted");
if (rows[7].name !== "Widget, 7") throw new Error("shape: quoted7");
if (JSON.stringify(p.parse(s.stringify(rows, {header: true, columns: COLS}), {columns: true})) !== JSON.stringify(rows)) {
  throw new Error("shape: roundtrip");
}

var N = 200;
var acc = 0;
for (var i = 0; i < N; i++) {
  acc += p.parse(doc, {columns: true}).length;
}
for (var j = 0; j < N; j++) {
  acc += s.stringify(rows, {header: true, columns: COLS}).length;
}
console.log("csv x" + N + " chk=" + acc);
