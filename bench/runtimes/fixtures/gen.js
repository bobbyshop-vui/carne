// bench/runtimes/fixtures/gen.js — deterministic fixture generator.
// Run: node gen.js (from this dir). Writes *.data.js checked into git so
// carne/node/bun drivers all chew identical bytes. No randomness: every
// value derives from its index, so output is stable across runs/machines.
var fs = require("fs");
var path = require("path");
var DIR = __dirname;

function write(name, value) {
  var src = "module.exports = " + JSON.stringify(value) + ";\n";
  fs.writeFileSync(path.join(DIR, name + ".data.js"), src);
  console.log(name + ".data.js " + src.length + " bytes");
}

// --- json: ~600 mixed-type keys, ~60KB serialized ---
var jsonObj = {};
for (var i = 0; i < 600; i++) {
  jsonObj["key" + i] = {
    id: i,
    name: "service-" + i,
    host: "node" + (i % 25) + ".local",
    port: 8000 + (i % 1000),
    enabled: i % 2 === 0,
    ratio: (i % 100) / 100,
    tags: ["web", "v" + (i % 3), "zone-" + (i % 7)],
    meta: {owner: "team-" + (i % 9), retries: i % 5, note: null}
  };
}
write("json_medium", JSON.stringify(jsonObj));

// --- yaml: 60 services + header scalars ---
var yamlDoc = "name: ada\nn: 3\nflag: true\nratio: 1.5\nnothing: null\n" +
  "tags:\n  - fast\n  - typed\nport: 8080\n";
for (var s = 0; s < 60; s++) {
  yamlDoc += "svc" + s + ":\n";
  yamlDoc += "  host: node" + s + ".local\n";
  yamlDoc += "  port: " + (8000 + s) + "\n";
  yamlDoc += "  enabled: " + (s % 2 === 0 ? "true" : "false") + "\n";
  yamlDoc += "  weight: 0.5\n";
  yamlDoc += "  tags:\n    - web\n    - v" + (s % 3) + "\n";
}
write("yaml_medium", yamlDoc);

// --- toml: packages + servers ---
var tomlDoc = 'title = "benchmark"\ncount = 3\npi = 3.5\nok = true\n' +
  'name = "ada"\nretries = 5\n';
for (var t = 0; t < 60; t++) {
  tomlDoc += "[svc" + t + "]\n";
  tomlDoc += 'host = "node' + t + '.local"\n';
  tomlDoc += "port = " + (8000 + t) + "\n";
  tomlDoc += "enabled = " + (t % 2 === 0 ? "true" : "false") + "\n";
  tomlDoc += "weight = 0.5\n";
  tomlDoc += 'tags = ["web", "v' + (t % 3) + '"]\n';
}
write("toml_medium", tomlDoc);

// --- xml: catalog of 250 items with attrs + nesting ---
var xmlDoc = "<catalog>";
for (var x = 0; x < 250; x++) {
  xmlDoc += '<item id="i' + x + '" stock="' + (x % 100) + '">';
  xmlDoc += "<name>Widget " + x + "</name>";
  xmlDoc += "<price>" + ((x % 500) + 0.99).toFixed(2) + "</price>";
  xmlDoc += "<tags><tag>web</tag><tag>v" + (x % 3) + "</tag></tags>";
  xmlDoc += "</item>";
}
xmlDoc += "</catalog>";
write("xml_medium", xmlDoc);

// --- csv: 2000 rows x 6 cols, every 7th row quoted ---
var csvDoc = "id,name,host,port,enabled,note\n";
for (var c = 0; c < 2000; c++) {
  var nm = c % 7 === 0 ? '"Widget, ' + c + '"' : "widget-" + c;
  csvDoc += c + "," + nm + ",node" + (c % 25) + ".local," +
    (8000 + (c % 1000)) + "," + (c % 2 === 0 ? "true" : "false") +
    ",note " + c + "\n";
}
write("csv_medium", csvDoc);

// --- markdown: headings, lists, code, links, emphasis, table ---
var mdDoc = "# Benchmark Document\n\nIntro paragraph with **bold** and *italic* " +
  "and `code` and a [link](https://example.com/docs).\n\n";
for (var m = 0; m < 25; m++) {
  mdDoc += "## Section " + m + "\n\n";
  mdDoc += "Some text for section " + m + " with **bold " + m + "** and a " +
    "[ref](https://example.com/s" + m + ").\n\n";
  mdDoc += "- item a" + m + "\n- item b" + m + "\n- item c" + m + "\n\n";
  mdDoc += "```js\nvar x" + m + " = " + m + ";\nconsole.log(x" + m + ");\n```\n\n";
}
mdDoc += "## Table\n\n| a | b |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |\n";
write("md_medium", mdDoc);

// --- crypto: 4KB ascii input, hashed repeatedly ---
var cryptoInput = "";
for (var k = 0; k < 64; k++) {
  cryptoInput += "The quick brown fox jumps over the lazy dog. Pack " + k + ".\n";
}
write("crypto_input", cryptoInput);

// --- urls: 60 varied URLs ---
var urls = [];
var schemes = ["https", "https", "http"];
for (var u = 0; u < 60; u++) {
  var port = u % 3 === 0 ? ":" + (8000 + u) : "";
  var q = u % 2 === 0 ? "?q=" + u + "&lang=en" : "";
  var h = u % 4 === 0 ? "#frag" + u : "";
  urls.push(schemes[u % 3] + "://user" + u + ":pw" + u + "@host" + u +
    ".example.com" + port + "/p/" + u + "/x" + q + h);
}
write("urls", urls);

// Raw text twins (for Uint8Array drivers: read straight off disk).
// Keys must match the *.data.js names above.
var raws = {
  "json_medium": JSON.stringify(jsonObj),
  "yaml_medium": yamlDoc,
  "toml_medium": tomlDoc,
  "xml_medium": xmlDoc,
  "csv_medium": csvDoc,
  "md_medium": mdDoc
};
for (var rk in raws) {
  fs.writeFileSync(path.join(DIR, rk + ".txt"), raws[rk]);
  console.log(rk + ".txt " + raws[rk].length + " bytes");
}

// crypto_input.bin: raw bytes twin of crypto_input (for Uint8Array/Buffer
// drivers — read straight off disk, no JS string involved).
fs.writeFileSync(path.join(DIR, "crypto_input.bin"), cryptoInput);
console.log("crypto_input.bin " + cryptoInput.length + " bytes");
