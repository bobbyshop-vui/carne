// Carne std/bson: BSON serialization and parsing (pure JS).
//
//   const bson = require("std/bson");
//   bson.stringify({hello: "world"}) -> opaque string (do not read as text)
//   bson.stringifyBytes({hello: "world"}) -> Uint8Array
//   bson.parse(data) -> value (opaque string or Uint8Array)
//
// Implements BSON Specification Version 1.1 with the same Extended JSON
// v2 shapes as the native implementation: $binary/$oid/$date/
// $regularExpression/$timestamp/$code/$minKey/$maxKey/$numberDecimal.
// Only plain objects and arrays are valid top-level values. Numbers
// that are integral and fit int64 encode as int32/int64, the rest as
// doubles. Query the dialect notes below for edge semantics.
"use strict";

/*
 * Native UTF-8 bridge (std/buffer) when hosted by carne. Plain-JS
 * fallbacks below cover node, old binaries, and unit tests that do
 * not register std/buffer. Long or non-ASCII strings take the native
 * path; short ASCII keeps the latin fast paths (call overhead wins).
 */
var NATIVE_UTF8 = null;
try {
  var _nb = require("std/buffer");
  if (_nb && typeof _nb.utf8EncodeInto === "function" &&
      typeof _nb.utf8DecodeStrict === "function") {
    NATIVE_UTF8 = _nb;
  }
} catch (e) {
  NATIVE_UTF8 = null;
}
var NATIVE_MIN = 64;

/*
 * @typedef {{key: string, value: any}} BsonPair - Decoded key/value pair.
 */

// -- helpers ----------------------------------------------------------------

// -- byte buffers ------------------------------------------------------------

/*
 * Growable little-endian byte buffer (the encoder workspace): a
 * Uint8Array cursor. One scratch array is reused across top-level
 * encodes (encodes are synchronous, so sharing is safe); larger
 * documents grow a private buffer. A DataView rides along for
 * single-call number I/O.
 * @returns {{arr: Uint8Array, view: DataView, len: number}} Empty buffer.
 */
var SCRATCH = null;
function newBuf() {
  if (SCRATCH === null) SCRATCH = new Uint8Array(131072);
  return {arr: SCRATCH, view: new DataView(SCRATCH.buffer,
    SCRATCH.byteOffset, SCRATCH.length), len: 0};
}

/*
 * Grows the buffer so n more bytes fit (doubling).
 * @param {{arr: Uint8Array, view: DataView, len: number}} b - Buffer.
 * @param {number} n - Bytes required.
 */
function ensure(b, n) {
  if (b.len + n <= b.arr.length) return;
  var size = b.arr.length * 2;
  while (size < b.len + n) size *= 2;
  var bigger = new Uint8Array(size);
  bigger.set(b.arr.subarray(0, b.len));
  b.arr = bigger;
  b.view = new DataView(bigger.buffer, bigger.byteOffset, size);
}

/*
 * Appends one byte.
 * @param {{arr: Uint8Array, view: DataView, len: number}} b - Buffer.
 * @param {number} v - Byte value.
 */
function putByte(b, v) {
  ensure(b, 1);
  b.arr[b.len++] = v & 0xff;
}

/*
 * Appends a little-endian int32.
 * @param {{arr: Uint8Array, view: DataView, len: number}} b - Buffer.
 * @param {number} v - Value (converted with | 0 semantics).
 */
function putI32(b, v) {
  ensure(b, 4);
  b.view.setInt32(b.len, v | 0, true);
  b.len += 4;
}

/*
 * Appends a little-endian int64 from a safe integer or BigInt.
 * @param {{arr: Uint8Array, view: DataView, len: number}} b - Buffer.
 * @param {number|bigint} v - Value.
 */
function putI64(b, v) {
  var lo, hi;
  if (typeof v === "bigint") {
    var u = v < BigInt(0) ? v + BigInt("18446744073709551616") : v;
    lo = Number(u & BigInt("4294967295"));
    hi = Number((u >> BigInt(32)) & BigInt("4294967295"));
  } else {
    var neg = v < 0;
    var m = neg ? -v : v;
    var loM = m % 4294967296;
    var hiM = Math.floor(m / 4294967296);
    if (!neg) {
      lo = loM;
      hi = hiM;
    } else if (loM === 0) {
      lo = 0;
      hi = (4294967296 - hiM) % 4294967296;
    } else {
      lo = 4294967296 - loM;
      hi = 4294967295 - hiM;
    }
  }
  ensure(b, 8);
  b.view.setUint32(b.len, lo >>> 0, true);
  b.view.setUint32(b.len + 4, hi >>> 0, true);
  b.len += 8;
}

/*
 * Appends a little-endian float64.
 * @param {{bytes: Array<number>}} b - Buffer.
 * @param {number} v - Value.
 */
function putF64(b, v) {
  ensure(b, 8);
  b.view.setFloat64(b.len, v, true);
  b.len += 8;
}

/*
 * Reads an unsigned byte with bounds checking.
 * @param {Uint8Array|Array<number>} data - Input bytes.
 * @param {object} st - Cursor {pos: number}.
 * @param {number} n - Bytes required.
 */
function needBytes(data, st, n) {
  if (st.pos + n > data.length) {
    throw new Error("Invalid BSON: unexpected end of input");
  }
}

/*
 * Reads a little-endian int32.
 * @param {Uint8Array} data - Input bytes.
 * @param {object} st - Cursor {pos: number, view: DataView}.
 * @returns {number} Signed value.
 */
function readI32(data, st) {
  needBytes(data, st, 4);
  var v = st.view.getInt32(st.pos, true);
  st.pos += 4;
  return v;
}

/*
 * Reads a little-endian int64 as a Number (lossy past 2^53, like the
 * native side's double conversion).
 * @param {Uint8Array|Array<number>} data - Input bytes.
 * @param {object} st - Cursor {pos: number}.
 * @returns {number} Value.
 */
function readI64(data, st) {
  needBytes(data, st, 8);
  var p = st.pos;
  st.pos += 8;
  if (typeof BigInt === "function") {
    var loB = BigInt(data[p]) + BigInt(data[p + 1]) * BigInt(256) +
      BigInt(data[p + 2]) * BigInt(65536) +
      BigInt(data[p + 3]) * BigInt(16777216);
    var hiB = BigInt(data[p + 4]) + BigInt(data[p + 5]) * BigInt(256) +
      BigInt(data[p + 6]) * BigInt(65536) +
      BigInt(data[p + 7]) * BigInt(16777216);
    var u = hiB * BigInt(4294967296) + loB;
    if (u >= BigInt("9223372036854775808")) {
      return Number(u - BigInt("18446744073709551616"));
    }
    return Number(u);
  }
  var lo2 = (data[p] + data[p + 1] * 256 + data[p + 2] * 65536 +
    data[p + 3] * 16777216) >>> 0;
  var hi2 = (data[p + 4] + data[p + 5] * 256 + data[p + 6] * 65536 +
    data[p + 7] * 16777216) >>> 0;
  if (hi2 >= 0x80000000) {
    return -((0xffffffff - hi2) * 4294967296 +
      (0xffffffff - lo2 + 1));
  }
  return hi2 * 4294967296 + lo2;
}

/*
 * Reads a little-endian float64.
 * @param {Uint8Array|Array<number>} data - Input bytes.
 * @param {object} st - Cursor {pos: number}.
 * @returns {number} Value.
 */
function readF64(data, st) {
  needBytes(data, st, 8);
  var v = st.view.getFloat64(st.pos, true);
  st.pos += 8;
  return v;
}

// -- UTF-8 -------------------------------------------------------------------

/*
 * True when s contains a lone surrogate.
 * @param {string} s - String to inspect.
 * @returns {boolean} True on any unpaired surrogate.
 */
var HAS_LONE = /[\ud800-\udfff]/;
function hasLoneSurrogate(s) {
  if (!HAS_LONE.test(s)) return false;
  for (var i = 0; i < s.length; i++) {
    var c = s.charCodeAt(i);
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= s.length) return true;
      var lo = s.charCodeAt(i + 1);
      if (lo < 0xdc00 || lo > 0xdfff) return true;
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

/*
 * Latin fast path: copies pure-ASCII strings byte for byte.
 * Returns false (writing nothing) on the first non-ASCII unit.
 * @param {{arr: Uint8Array, view: DataView, len: number}} buf - Buffer.
 * @param {string} s - String to encode.
 * @returns {boolean} True when the whole string was ASCII.
 */
function tryLatin(buf, s) {
  ensure(buf, s.length);
  var a = buf.arr, p = buf.len;
  for (var i = 0; i < s.length; i++) {
    var c = s.charCodeAt(i);
    if (c > 127) return false;
    a[p++] = c;
  }
  buf.len = p;
  return true;
}

/*
 * Full UTF-8 encoder for lone-surrogate-free strings.
 * @param {{arr: Uint8Array, view: DataView, len: number}} buf - Buffer.
 * @param {string} s - String to encode (must be lone-surrogate-free).
 */
function writeUtf8Full(buf, s) {
  ensure(buf, s.length * 3 + 1);
  var a = buf.arr, p = buf.len;
  for (var i = 0; i < s.length; i++) {
    var cp = s.charCodeAt(i);
    if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < s.length) {
      var lo = s.charCodeAt(i + 1);
      if (lo >= 0xdc00 && lo <= 0xdfff) {
        cp = 0x10000 + ((cp - 0xd800) << 10) + (lo - 0xdc00);
        i++;
      }
    }
    if (cp < 0x80) {
      a[p++] = cp;
    } else if (cp < 0x800) {
      a[p++] = 0xc0 | (cp >> 6);
      a[p++] = 0x80 | (cp & 0x3f);
    } else if (cp < 0x10000) {
      a[p++] = 0xe0 | (cp >> 12);
      a[p++] = 0x80 | ((cp >> 6) & 0x3f);
      a[p++] = 0x80 | (cp & 0x3f);
    } else {
      a[p++] = 0xf0 | (cp >> 18);
      a[p++] = 0x80 | ((cp >> 12) & 0x3f);
      a[p++] = 0x80 | ((cp >> 6) & 0x3f);
      a[p++] = 0x80 | (cp & 0x3f);
    }
  }
  buf.len = p;
}

/*
 * Encodes s into buf: short strings try the latin fast path first,
 * the rest (and any lone-surrogate string, which maps to "") go
 * through the full encoder.
 * @param {{arr: Uint8Array, view: DataView, len: number}} buf - Buffer.
 * @param {string} s - String to encode.
 */
function writeUtf8(buf, s) {
  var start = buf.len;
  if (s.length <= 64 && tryLatin(buf, s)) return;
  buf.len = start;
  var safe = loneSafe(s);
  if (NATIVE_UTF8 !== null && safe.length > NATIVE_MIN) {
    ensure(buf, safe.length * 3);
    buf.len += NATIVE_UTF8.utf8EncodeInto(buf.arr, buf.len, safe);
    return;
  }
  writeUtf8Full(buf, safe);
}

/*
 * Lone-surrogate-safe string: "" when s holds an unpaired surrogate
 * (mirrors the native $s failure-to-empty-string rule), else s.
 * @param {string} s - Candidate text.
 * @returns {string} Safe text.
 */
function loneSafe(s) {
  return hasLoneSurrogate(s) ? "" : s;
}

/*
 * Strict UTF-8 decode: null on any malformed sequence.
 * @param {Array<number>|Uint8Array} bytes - UTF-8 bytes.
 * @returns {string|null} Decoded string, or null when malformed.
 */
function utf8DecodeStrict(bytes) {
  var out = "";
  var i = 0;
  while (i < bytes.length) {
    var b0 = bytes[i];
    var cp = -1, need = 0, min = 0;
    if (b0 < 0x80) {
      cp = b0; need = 0;
    } else if (b0 >= 0xc2 && b0 <= 0xdf) {
      cp = b0 & 0x1f; need = 1; min = 0x80;
    } else if (b0 >= 0xe0 && b0 <= 0xef) {
      cp = b0 & 0x0f; need = 2; min = 0x800;
    } else if (b0 >= 0xf0 && b0 <= 0xf4) {
      cp = b0 & 0x07; need = 3; min = 0x10000;
    } else {
      return null;
    }
    if (i + need >= bytes.length) return null;
    for (var k = 1; k <= need; k++) {
      var bx = bytes[i + k];
      if (bx < 0x80 || bx > 0xbf) return null;
      cp = (cp << 6) | (bx & 0x3f);
    }
    if (cp < min || cp > 0x10ffff ||
        (cp >= 0xd800 && cp <= 0xdfff)) return null;
    if (cp < 0x10000) {
      out += String.fromCharCode(cp);
    } else {
      cp -= 0x10000;
      out += String.fromCharCode(0xd800 + (cp >> 10),
        0xdc00 + (cp & 0x3ff));
    }
    i += 1 + need;
  }
  return out;
}

// -- base64 (standard alphabet, padded) --------------------------------------

var B64CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

var B64VAL = {};
for (var _b64i = 0; _b64i < 64; _b64i++) B64VAL[B64CHARS[_b64i]] = _b64i;

/*
 * Standard base64 encoder with padding over bytes[lo, hi).
 * @param {Array<number>|Uint8Array} bytes - Input bytes.
 * @param {number} lo - Start offset (default 0).
 * @param {number} hi - End offset, exclusive (default bytes.length).
 * @returns {string} Base64 text.
 */
function base64Encode(bytes, lo, hi) {
  var start = lo === undefined ? 0 : lo;
  var end = hi === undefined ? bytes.length : hi;
  var parts = [];
  var i;
  for (i = start; i + 2 < end; i += 3) {
    var n = (bytes[i] << 16) | (bytes[i + 1] << 8) | bytes[i + 2];
    parts.push(B64CHARS[(n >> 18) & 63] + B64CHARS[(n >> 12) & 63] +
      B64CHARS[(n >> 6) & 63] + B64CHARS[n & 63]);
  }
  var rem = end - i;
  if (rem === 1) {
    var n1 = bytes[i] << 16;
    parts.push(B64CHARS[(n1 >> 18) & 63] + B64CHARS[(n1 >> 12) & 63] +
      "==");
  } else if (rem === 2) {
    var n2 = (bytes[i] << 16) | (bytes[i + 1] << 8);
    parts.push(B64CHARS[(n2 >> 18) & 63] + B64CHARS[(n2 >> 12) & 63] +
      B64CHARS[(n2 >> 6) & 63] + "=");
  }
  return parts.join("");
}

/*
 * Standard base64 decoder (throws on invalid input).
 * @param {string} s - Base64 text.
 * @returns {Array<number>} Decoded bytes.
 */
function base64Decode(s) {
  var parts = [];
  for (var j = 0; j < s.length; j++) {
    var c = s[j];
    if (c === "=") {
      parts.push(c);
    } else if (B64VAL[c] === undefined) {
      if (c === " " || c === "\t" || c === "\r" || c === "\n") continue;
      throw new Error("Invalid base64 character: " + JSON.stringify(c));
    } else {
      parts.push(c);
    }
  }
  var clean = parts.join("");
  if (clean.length % 4 !== 0) {
    throw new Error("Invalid base64 length");
  }
  var out = [];
  for (var k = 0; k < clean.length; k += 4) {
    var a = clean[k], b = clean[k + 1], c2 = clean[k + 2],
      d = clean[k + 3];
    if (a === "=" || b === "=") throw new Error("Invalid base64 padding");
    var n = (B64VAL[a] << 18) | (B64VAL[b] << 12);
    if (c2 === "=") {
      if (d !== "=") throw new Error("Invalid base64 padding");
      out.push((n >> 16) & 0xff);
    } else if (d === "=") {
      n |= B64VAL[c2] << 6;
      out.push((n >> 16) & 0xff, (n >> 8) & 0xff);
    } else {
      n |= (B64VAL[c2] << 6) | B64VAL[d];
      out.push((n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff);
    }
  }
  return out;
}

// -- hex ---------------------------------------------------------------------

var HEXDIG = "0123456789abcdef";

/*
 * Lowercase hex of one byte.
 * @param {number} b - Byte value.
 * @returns {string} Two hex chars.
 */
function hexByte(b) {
  return HEXDIG[(b >> 4) & 15] + HEXDIG[b & 15];
}

var HEX2 = [];
for (var _hx = 0; _hx < 256; _hx++) HEX2[_hx] = hexByte(_hx);

/*
 * Parses hex digits into a byte (throws on invalid input).
 * @param {string} s - Hex text.
 * @returns {number} Byte value (low 8 bits of the parsed int).
 */
function parseHexByte(s) {
  if (s.length === 0) throw new Error("Invalid hex string");
  var n = 0;
  for (var i = 0; i < s.length; i++) {
    var c = s[i];
    var v;
    if (c >= "0" && c <= "9") v = c.charCodeAt(0) - 48;
    else if (c >= "a" && c <= "f") v = c.charCodeAt(0) - 87;
    else if (c >= "A" && c <= "F") v = c.charCodeAt(0) - 55;
    else throw new Error("Invalid hex string: " + JSON.stringify(s));
    n = n * 16 + v;
  }
  return n & 0xff;
}

// -- encoder -----------------------------------------------------------------

var MAX_DEPTH = 64;

/*
 * Reserves a document length prefix; endDoc patches it. This keeps one
 * flat buffer for the whole document instead of a temp buffer plus a
 * copy per nested value (the old writeDocument cost ~45% of encode).
 * @param {{bytes: Array<number>}} buf - Output buffer.
 * @returns {number} Offset of the length prefix.
 */
function beginDoc(buf) {
  var pos = buf.len;
  ensure(buf, 4);
  buf.len += 4;
  return pos;
}

/*
 * Writes the document terminator and patches the beginDoc length.
 * @param {{bytes: Array<number>}} buf - Output buffer.
 * @param {number} pos - Offset returned by beginDoc.
 */
function endDoc(buf, pos) {
  putByte(buf, 0);
  buf.view.setInt32(pos, buf.len - pos, true);
}

/*
 * Writes a NUL-terminated cstring. Throws on NUL bytes in the key
 * (mirrors the native writeCString check).
 * @param {{bytes: Array<number>}} buf - Output buffer.
 * @param {string} key - Key text.
 */
function writeCString(buf, key) {
  var start = buf.len;
  writeUtf8(buf, key);
  var a = buf.arr;
  for (var i = start; i < buf.len; i++) {
    if (a[i] === 0) {
      throw new Error("Invalid BSON key: NUL byte in cstring");
    }
  }
  putByte(buf, 0);
}

/*
 * Writes a BSON string (int32 length + UTF-8 bytes + NUL). The length
 * is backpatched so the text is encoded straight into the buffer.
 * @param {{bytes: Array<number>}} buf - Output buffer.
 * @param {string} str - String text.
 */
function writeBsonString(buf, str) {
  var pos = buf.len;
  ensure(buf, 4);
  buf.len += 4;
  writeUtf8(buf, str);
  putByte(buf, 0);
  buf.view.setInt32(pos, buf.len - pos - 4, true);
}

/*
 * Tries the Extended JSON single-key forms. Returns true when one
 * matches (and was written straight into buf); false means encode as
 * a plain object. Single-key forms ($oid, $date, ...) win; $binary
 * needs no len==1 check and $numberDecimal is NOT special on encode
 * (mirrors native).
 * @param {{bytes: Array<number>}} buf - Output buffer.
 * @param {string} key - Field name.
 * @param {object} v - Candidate object.
 * @param {Array<string>} keys - Object.keys(v) (computed once).
 * @param {string} fname - Function name for errors.
 * @returns {boolean} True when handled.
 */
function encodeExtJson(buf, key, v, keys, fname) {
  var b = v.$binary;
  if (b !== undefined && b !== null && typeof b === "object") {
    if (typeof b.base64 !== "string" || typeof b.subType !== "string") {
      throw new Error(fname + ": Invalid $binary value");
    }
    var raw = base64Decode(b.base64);
    var sub = parseHexByte(b.subType);
    putByte(buf, 0x05);
    writeCString(buf, key);
    putI32(buf, raw.length);
    putByte(buf, sub);
    ensure(buf, raw.length);
    buf.arr.set(raw, buf.len);
    buf.len += raw.length;
    return true;
  }
  if (keys.length !== 1) return false;
  var only = keys[0];
  if (only === "$oid") {
    var hex = v.$oid;
    if (typeof hex !== "string" || hex.length !== 24 ||
        !/^[0-9a-fA-F]+$/.test(hex)) {
      throw new Error("Invalid ObjectId: expected 24 hex chars");
    }
    putByte(buf, 0x07);
    writeCString(buf, key);
    for (var o = 0; o < 12; o++) {
      putByte(buf, parseInt(hex.slice(o * 2, o * 2 + 2), 16));
    }
    return true;
  }
  if (only === "$date") {
    var dv = v.$date;
    var ms;
    if (typeof dv === "number" && Number.isInteger(dv)) {
      ms = dv;
    } else if (dv !== null && typeof dv === "object" &&
        typeof dv.$numberLong === "string") {
      ms = parseIntDec(dv.$numberLong);
    } else {
      throw new Error("Invalid $date value: expected integer or " +
        "{\"$numberLong\": \"...\"}");
    }
    putByte(buf, 0x09);
    writeCString(buf, key);
    putI64(buf, ms);
    return true;
  }
  if (only === "$regularExpression") {
    var rx = v.$regularExpression;
    if (rx === null || typeof rx !== "object" ||
        typeof rx.pattern !== "string") {
      throw new Error("Invalid $regularExpression: missing \u0027pattern\u0027");
    }
    var opts = rx.options === undefined ? "" : rx.options;
    if (typeof opts !== "string") {
      throw new Error("Invalid $regularExpression: missing \u0027pattern\u0027");
    }
    putByte(buf, 0x0b);
    writeCString(buf, key);
    writeCString(buf, rx.pattern);
    writeCString(buf, opts);
    return true;
  }
  if (only === "$code") {
    if (typeof v.$code !== "string") {
      throw new Error("Invalid $code value");
    }
    putByte(buf, 0x0d);
    writeCString(buf, key);
    writeBsonString(buf, v.$code);
    return true;
  }
  if (only === "$timestamp") {
    var ts = v.$timestamp;
    if (ts === null || typeof ts !== "object" ||
        !Number.isInteger(ts.t) || !Number.isInteger(ts.i)) {
      throw new Error("Invalid $timestamp value");
    }
    putByte(buf, 0x11);
    writeCString(buf, key);
    var combined = (BigInt(ts.t >>> 0) * BigInt(4294967296)) +
      BigInt(ts.i >>> 0);
    putI64(buf, combined);
    return true;
  }
  if (only === "$minKey") {
    putByte(buf, 0xff);
    writeCString(buf, key);
    return true;
  }
  if (only === "$maxKey") {
    putByte(buf, 0x7f);
    writeCString(buf, key);
    return true;
  }
  return false;
}

/*
 * Parses a decimal integer string (optional sign, digits only).
 * @param {string} s - Text to parse.
 * @returns {number|bigint} Value (bigint when beyond 2^53).
 */
function parseIntDec(s) {
  if (!/^[+-]?[0-9]+$/.test(s)) {
    throw new Error("Invalid integer: " + JSON.stringify(s));
  }
  try {
    var n = BigInt(s);
    if (n < BigInt("-9223372036854775808") ||
        n > BigInt("9223372036854775807")) {
      throw new Error("Invalid integer: " + JSON.stringify(s));
    }
    return n;
  } catch (e) {
    throw new Error("Invalid integer: " + JSON.stringify(s));
  }
}

/*
 * Encodes one value (single recursive entry point: depth is checked
 * per value, ancestors are tracked for cycles, Extended JSON leaves
 * never recurse). Writes straight into buf; no temp buffers.
 * @param {{bytes: Array<number>}} buf - Output buffer.
 * @param {string} key - Field name (""-terminated on the wire).
 * @param {any} v - Value to encode.
 * @param {string} fname - Function name for errors.
 * @param {number} depth - Nesting depth of this value (64 max).
 * @param {Array<object>} seen - Ancestor objects (cycle detection).
 */
function encodeValue(buf, key, v, fname, depth, seen) {
  if (depth > MAX_DEPTH) {
    throw new Error(fname + ": value is too deeply nested or circular");
  }
  if (v === null || v === undefined) {
    putByte(buf, 0x0a);
    writeCString(buf, key);
    return;
  }
  var t = typeof v;
  if (t === "boolean") {
    putByte(buf, 0x08);
    writeCString(buf, key);
    putByte(buf, v ? 1 : 0);
    return;
  }
  if (t === "number") {
    if (Number.isInteger(v) && Math.abs(v) < 9223372036854775808) {
      if (v >= -2147483648 && v <= 2147483647) {
        putByte(buf, 0x10);
        writeCString(buf, key);
        putI32(buf, v);
      } else {
        putByte(buf, 0x12);
        writeCString(buf, key);
        putI64(buf, v);
      }
    } else {
      putByte(buf, 0x01);
      writeCString(buf, key);
      putF64(buf, v);
    }
    return;
  }
  if (t === "string") {
    putByte(buf, 0x02);
    writeCString(buf, key);
    writeBsonString(buf, v);
    return;
  }
  if (t === "bigint" || t === "function" || t === "symbol" ||
      t === "undefined") {
    throw new Error(fname + ": value is not JSON-serializable");
  }
  if (Array.isArray(v)) {
    if (seen.indexOf(v) !== -1) {
      throw new Error(fname + ": value is too deeply nested or circular");
    }
    seen.push(v);
    try {
      putByte(buf, 0x04);
      writeCString(buf, key);
      var apos = beginDoc(buf);
      var n = v.length >>> 0;
      for (var i = 0; i < n; i++) {
        var item = v[i];
        if (item === undefined || typeof item === "function" ||
            typeof item === "symbol") {
          item = null;
        }
        encodeValue(buf, String(i), item, fname, depth + 1, seen);
      }
      endDoc(buf, apos);
    } finally {
      seen.pop();
    }
    return;
  }
  if (v !== null && typeof v === "object") {
    if (seen.indexOf(v) !== -1) {
      throw new Error(fname + ": value is too deeply nested or circular");
    }
    var keys = Object.keys(v);
    if (encodeExtJson(buf, key, v, keys, fname)) return;
    seen.push(v);
    try {
      putByte(buf, 0x03);
      writeCString(buf, key);
      var opos = beginDoc(buf);
      for (var k = 0; k < keys.length; k++) {
        var pv = v[keys[k]];
        if (pv === undefined || typeof pv === "function" ||
            typeof pv === "symbol") {
          continue;
        }
        encodeValue(buf, keys[k], pv, fname, depth + 1, seen);
      }
      endDoc(buf, opos);
    } finally {
      seen.pop();
    }
    return;
  }
  throw new Error(fname + ": value is not JSON-serializable");
}

/*
 * Encodes a top-level value (object or array only).
 * @param {any} v - Value to encode.
 * @param {string} fname - Function name for errors.
 * @returns {{arr: Uint8Array, view: DataView, len: number}} BSON document.
 */
function encodeTop(v, fname) {
  var buf = newBuf();
  var seen = [];
  if (Array.isArray(v)) {
    seen.push(v);
    try {
      var apos = beginDoc(buf);
      var n = v.length >>> 0;
      for (var i = 0; i < n; i++) {
        var item = v[i];
        if (item === undefined || typeof item === "function" ||
            typeof item === "symbol") {
          item = null;
        }
        encodeValue(buf, String(i), item, fname, 1, seen);
      }
      endDoc(buf, apos);
    } finally {
      seen.pop();
    }
  } else if (v !== null && typeof v === "object") {
    seen.push(v);
    try {
      var opos = beginDoc(buf);
      var keys = Object.keys(v);
      for (var k = 0; k < keys.length; k++) {
        var pv = v[keys[k]];
        if (pv === undefined || typeof pv === "function" ||
            typeof pv === "symbol") {
          continue;
        }
        encodeValue(buf, keys[k], pv, fname, 1, seen);
      }
      endDoc(buf, opos);
    } finally {
      seen.pop();
    }
  } else {
    throw new Error(fname + ": top-level BSON must be an object or array");
  }
  return buf;
}

// -- decoder -----------------------------------------------------------------

/*
 * Reads a NUL-terminated cstring (raw bytes, no decoding yet).
 * @param {Uint8Array|Array<number>} data - Input bytes.
 * @param {object} st - Cursor {pos: number}.
 * @returns {Array<number>} Key bytes.
 */
function readCStringBytes(data, st) {
  var end = data.indexOf(0, st.pos);
  if (end === -1) {
    throw new Error("Invalid BSON: unexpected end of input");
  }
  var out = data.subarray(st.pos, end);
  st.pos = end + 1;
  return out;
}

/*
 * Reads a BSON string (int32 length, bytes, NUL terminator).
 * @param {Uint8Array|Array<number>} data - Input bytes.
 * @param {object} st - Cursor {pos: number}.
 * @returns {Array<number>} Raw string bytes.
 */
function readBsonBytes(data, st) {
  var n = readI32(data, st);
  if (n < 1) throw new Error("Invalid BSON string length: " + n);
  if (st.pos + n > data.length) {
    throw new Error("Invalid BSON: unexpected end of input");
  }
  if (data[st.pos + n - 1] !== 0) {
    throw new Error("Invalid BSON string: missing null terminator");
  }
  var out = data.subarray(st.pos, st.pos + n - 1);
  st.pos += n;
  return out;
}

/*
 * Fast path for short ASCII byte runs: exact (bytes < 0x80 are always
 * complete characters), null when any byte needs the UTF-8 machine.
 * @param {Uint8Array} bytes - Raw bytes.
 * @returns {string|null} Decoded text, or null when non-ASCII present.
 */
function decodeAscii(bytes) {
  if (bytes.length > 32) return null;
  var s = "";
  for (var i = 0; i < bytes.length; i++) {
    var b = bytes[i];
    if (b > 127) return null;
    s += String.fromCharCode(b);
  }
  return s;
}

/*
 * Strict UTF-8 decode of a byte array, "" on any malformed input.
 * @param {Uint8Array} bytes - UTF-8 bytes.
 * @returns {string} Decoded text ("" when malformed).
 */
function decodeLoose(bytes) {
  var fast = decodeAscii(bytes);
  if (fast !== null) return fast;
  if (NATIVE_UTF8 !== null) {
    try {
      return NATIVE_UTF8.utf8DecodeStrict(bytes, 0, bytes.length);
    } catch (e) {
      return "";
    }
  }
  var s = utf8DecodeStrict(bytes);
  return s === null ? "" : s;
}

/*
 * Parses one value by type byte.
 * @param {number} t - BSON type byte.
 * @param {Uint8Array|Array<number>} data - Input bytes.
 * @param {object} st - Cursor {pos: number}.
 * @param {number} limit - Document end offset.
 * @param {string} fname - Function name for errors.
 * @returns {any} Decoded value.
 */
function parseValue(t, data, st, limit, fname) {
  switch (t) {
    case 0x01: {
      var f = readF64(data, st);
      return f;
    }
    case 0x02: {
      return decodeLoose(readBsonBytes(data, st));
    }
    case 0x03: {
      return parseDocument(data, st, limit, "object", fname);
    }
    case 0x04: {
      return parseDocument(data, st, limit, "array", fname);
    }
    case 0x05: {
      var n = readI32(data, st);
      if (n < 0) throw new Error("Invalid BSON binary length: " + n);
      if (st.pos + 1 + n > data.length) {
        throw new Error("Invalid BSON: unexpected end of input");
      }
      var subType = data[st.pos];
      st.pos += 1;
      var b64 = base64Encode(data, st.pos, st.pos + n);
      st.pos += n;
      return {$binary: {base64: b64, subType: HEX2[subType]}};
    }
    case 0x06:
    case 0x0a: {
      return null;
    }
    case 0x07: {
      if (st.pos + 12 > data.length) {
        throw new Error("Invalid BSON: unexpected end of input");
      }
      var hex = "";
      for (var o = 0; o < 12; o++) hex += HEX2[data[st.pos + o]];
      st.pos += 12;
      return {$oid: hex};
    }
    case 0x08: {
      if (st.pos >= data.length) {
        throw new Error("Invalid BSON: unexpected end of input");
      }
      var b = data[st.pos];
      st.pos += 1;
      if (b !== 0 && b !== 1) {
        throw new Error("Invalid BSON boolean byte: 0x" + hexByte(b));
      }
      return b === 1;
    }
    case 0x09: {
      return {$date: readI64(data, st)};
    }
    case 0x0b: {
      var pattern = decodeLoose(readCStringBytes(data, st));
      var options = decodeLoose(readCStringBytes(data, st));
      return {$regularExpression: {pattern: pattern, options: options}};
    }
    case 0x0c: {
      readBsonBytes(data, st);
      if (st.pos + 12 > data.length) {
        throw new Error("Invalid BSON: unexpected end of input");
      }
      st.pos += 12;
      return null;
    }
    case 0x0d: {
      return {$code: decodeLoose(readBsonBytes(data, st))};
    }
    case 0x0e: {
      return decodeLoose(readBsonBytes(data, st));
    }
    case 0x0f: {
      var startCws = st.pos;
      var totalLen = readI32(data, st);
      if (totalLen < 8) throw new Error("Invalid code_w_s length");
      var endCws = startCws + totalLen;
      var code = decodeLoose(readBsonBytes(data, st));
      parseDocument(data, st, endCws, "object", fname);
      st.pos = endCws;
      return {$code: code};
    }
    case 0x10: {
      return readI32(data, st);
    }
    case 0x11: {
      var u = readU64(data, st);
      return {$timestamp: {t: u.hi, i: u.lo}};
    }
    case 0x12: {
      return readI64(data, st);
    }
    case 0x13: {
      if (st.pos + 16 > data.length) {
        throw new Error("Invalid BSON: unexpected end of input");
      }
      var hx = "";
      for (var d = 0; d < 16; d++) hx += HEX2[data[st.pos + d]];
      st.pos += 16;
      return {$numberDecimal: hx};
    }
    case 0x7f: {
      return {$maxKey: 1};
    }
    case 0xff: {
      return {$minKey: 1};
    }
    default:
      throw new Error("Unsupported BSON type: 0x" + hexByte(t));
  }
}

/*
 * Reads an unsigned 64-bit value as {hi, lo} 32-bit parts.
 * @param {Uint8Array|Array<number>} data - Input bytes.
 * @param {object} st - Cursor {pos: number}.
 * @returns {{hi: number, lo: number}} Unsigned parts.
 */
function readU64(data, st) {
  if (st.pos + 8 > data.length) {
    throw new Error("Invalid BSON: unexpected end of input");
  }
  var lo = st.view.getUint32(st.pos, true);
  var hi = st.view.getUint32(st.pos + 4, true);
  st.pos += 8;
  return {hi: hi, lo: lo};
}

/*
 * Parses one document; arrays require sequential "0".."n-1" keys when
 * the shape demands it (pmArray), objects collect fields. Duplicate
 * keys: last wins (matches the native ordered-table assignment).
 * @param {Uint8Array|Array<number>} data - Input bytes.
 * @param {object} st - Cursor {pos: number}.
 * @param {number} limit - Document end offset.
 * @param {string} mode - "object", "array" or "auto".
 * @param {string} fname - Function name for errors.
 * @returns {object|Array} Decoded document.
 */
/*
 * Decodes a raw cstring byte array with the native rule ("" when the
 * bytes are not strict UTF-8).
 * @param {Array<number>} bytes - Raw key bytes.
 * @returns {string} Decoded key.
 */
function decodeKey(bytes) {
  var fast = decodeAscii(bytes);
  if (fast !== null) return fast;
  if (NATIVE_UTF8 !== null) {
    try {
      return NATIVE_UTF8.utf8DecodeStrict(bytes, 0, bytes.length);
    } catch (e) {
      return "";
    }
  }
  var s = utf8DecodeStrict(bytes);
  return s === null ? "" : s;
}

function parseDocument(data, st, limit, mode, fname) {
  var start = st.pos;
  var totalLen = readI32(data, st);
  if (totalLen < 5) {
    throw new Error("Invalid BSON document length: " + totalLen);
  }
  var docEnd = start + totalLen;
  if (docEnd > limit) {
    throw new Error("Invalid BSON document boundary");
  }
  var result;
  if (mode === "array") {
    var arr = [];
    while (st.pos < docEnd - 1) {
      if (st.pos >= data.length) {
        throw new Error("Invalid BSON: unexpected end of input");
      }
      var t = data[st.pos];
      st.pos += 1;
      readCStringBytes(data, st);
      arr.push(parseValue(t, data, st, docEnd, fname));
    }
    result = arr;
  } else if (mode === "object") {
    var obj = {};
    while (st.pos < docEnd - 1) {
      if (st.pos >= data.length) {
        throw new Error("Invalid BSON: unexpected end of input");
      }
      var t2 = data[st.pos];
      st.pos += 1;
      var key = decodeKey(readCStringBytes(data, st));
      obj[key] = parseValue(t2, data, st, docEnd, fname);
    }
    result = obj;
  } else {
    var seq = [];
    var asObj = null;
    var idx = 0;
    while (st.pos < docEnd - 1) {
      if (st.pos >= data.length) {
        throw new Error("Invalid BSON: unexpected end of input");
      }
      var t3 = data[st.pos];
      st.pos += 1;
      var kb = readCStringBytes(data, st);
      var v = parseValue(t3, data, st, docEnd, fname);
      if (asObj !== null) {
        asObj[decodeKey(kb)] = v;
      } else {
        var sk = utf8DecodeStrict(kb);
        if (sk === String(idx)) {
          seq.push(v);
          idx++;
        } else {
          asObj = {};
          for (var q = 0; q < seq.length; q++) asObj[String(q)] = seq[q];
          asObj[sk === null ? "" : sk] = v;
          seq = null;
        }
      }
    }
    if (asObj !== null) {
      result = asObj;
    } else if (idx === 0) {
      result = {};
    } else {
      result = seq;
    }
  }
  if (st.pos !== docEnd - 1) {
    throw new Error("Invalid BSON document element alignment");
  }
  if (st.pos >= data.length || data[st.pos] !== 0) {
    throw new Error("Invalid BSON document terminator");
  }
  st.pos += 1;
  return result;
}

/*
 * Decodes complete BSON bytes (auto object/array detect, no trailing
 * bytes allowed).
 * @param {Uint8Array|Array<number>} data - Complete document bytes.
 * @returns {object|Array} Decoded document.
 */
function decodeTop(data) {
  var st = {pos: 0,
    view: new DataView(data.buffer, data.byteOffset, data.length)};
  var v = parseDocument(data, st, data.length, "auto", "parse");
  if (st.pos !== data.length) {
    throw new Error("Trailing bytes after BSON document");
  }
  return v;
}

// -- module --------------------------------------------------------------

/*
 * Decodes BSON bytes into a value (top-level object or array shapes
 * are preserved: sequential "0".."n-1" keys decode as arrays).
 * @param {Uint8Array|ArrayBuffer|Array<number>} data - BSON bytes.
 * @returns {object|Array} Decoded value.
 */
function parseBytes(data) {
  var bytes;
  if (data instanceof Uint8Array) {
    bytes = data;
  } else if (data instanceof ArrayBuffer) {
    bytes = new Uint8Array(data);
  } else if (Array.isArray(data)) {
    bytes = new Uint8Array(data);
  } else {
    throw new Error("parse: expected a Uint8Array");
  }
  return decodeTop(bytes);
}

/*
 * Serializes a value to BSON bytes (top-level object or array only).
 * @param {any} v - Value to serialize.
 * @param {string} fname - Function name for errors.
 * @returns {Array<number>} BSON document bytes.
 */
function encodeTopChecked(v, fname) {
  if (Array.isArray(v) || (v !== null && typeof v === "object")) {
    return encodeTop(v, fname);
  }
  throw new Error(fname + ": top-level BSON must be an object or array");
}

/*
 * Parses BSON data (opaque string or Uint8Array) into a value.
 * @param {string|Uint8Array|ArrayBuffer} data - BSON data.
 * @returns {object|Array} Decoded value.
 */
function parse(data) {
  if (typeof data === "string") {
    var bytes = new Uint8Array(data.length);
    for (var i = 0; i < data.length; i++) {
      var c = data.charCodeAt(i);
      if (c < 0x100 || c > 0x1ff) {
        throw new Error("parse: string holds text, not bson-encoded data");
      }
      bytes[i] = c - 0x100;
    }
    return decodeTop(bytes);
  }
  return parseBytes(data);
}

/*
 * Serializes a value to an opaque string (do not read as text).
 * @param {any} v - Value to serialize.
 * @returns {string} Opaque BSON text.
 */
function stringify(value) {
  var buf = encodeTopChecked(value, "stringify");
  var bytes = buf.arr.subarray(0, buf.len);
  var parts = [];
  var CHUNK = 8192;
  for (var i = 0; i < bytes.length; i += CHUNK) {
    var end = i + CHUNK < bytes.length ? i + CHUNK : bytes.length;
    var codes = new Array(end - i);
    for (var j = i, k = 0; j < end; j++, k++) codes[k] = bytes[j] + 0x100;
    parts.push(String.fromCharCode.apply(null, codes));
  }
  return parts.join("");
}

/*
 * Serializes a value to raw BSON bytes.
 * @param {any} v - Value to serialize.
 * @returns {Uint8Array} BSON bytes.
 */
function stringifyBytes(value) {
  var buf = encodeTopChecked(value, "stringifyBytes");
  return buf.arr.slice(0, buf.len);
}

module.exports = {
  parse: parse,
  stringify: stringify,
  stringifyBytes: stringifyBytes
};
