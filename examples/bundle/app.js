// carne gen bundle example: a two-module app bundled for the browser.
//
//   carne gen bundle examples/bundle/app.js --out:dist/app.js
//   carne gen bundle examples/bundle/app.js --out:dist/app.js --mangle --format:iife --name:App
//   carne gen bundle examples/bundle/app.js --out:dist/app.js --sourcemap
import { greet, total } from "./lib.js";

console.log(greet("browser"));
console.log("total: " + total([1, 2, 3]));
