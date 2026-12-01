// Carne std/url: URL parsing and formatting (pure JS).
//
//   const url = require("std/url");
//   url.parse("https://user:pw@host:8080/p?q=1#frag")
//     -> {scheme, username, password, hostname, port,
//         path, query: [{key, value}], fragment, isAbsolute}
//   url.format(obj) -> string (inverse of parse)
//   url.parseQuery("a=1&b=") -> [{key, value}]
//   url.stringifyQuery([{key: "a", value: "1"}]) -> "a=1"
//   url.encode("a b") -> "a%20b", url.decode("a%20b") -> "a b"
//
// RFC 3986 semantics mirroring Nim's std/uri: no normalization, no
// decoding of path/host, case preserved, port is an int when present.
// Query parsing decodes `+` as space; empty values drop the `=` on output.
// Byte inputs (Uint8Array) are UTF-8-decoded strictly; malformed input
// behaves as empty, like the native side.
"use strict";

/*
 * @typedef {{key: string, value: string}} QueryPair - Decoded query pair.
 */

/*
 * @typedef {object} ParsedUrl - Result of parse().
 * @property {string} scheme - URI scheme, "" when relative.
 * @property {string} [username] - Userinfo user, absent when empty.
 * @property {string} [password] - Userinfo password, absent when empty.
 * @property {string} hostname - Host, "" when absent.
 * @property {number} [port] - Numeric port, absent when absent.
 * @property {string} path - Path, may be "".
 * @property {Array<QueryPair>} query - Decoded query pairs.
 * @property {string} [fragment] - Fragment, absent when empty.
 * @property {boolean} isAbsolute - True for absolute URIs.
 */

// -- guards ------------------------------------------------------------------

/*
 * JS typeof name for type-mismatch errors (null/array distinguished).
 * @param {any} v - Value to classify.
 * @returns {string} The JS type name.
 */
function jsKind(v) {
  if (v === null) return "null";
  if (Array.isArray(v)) return "array";
  return typeof v;
}

/*
 * Requires a string argument.
 * @param {string} fname - Function name for errors.
 * @param {string} pname - Parameter name for errors.
 * @param {any} v - The value to check.
 * @returns {string} The value, narrowed to string.
 */
function reqStr(fname, pname, v) {
  if (typeof v !== "string") {
    throw new Error(fname + ": type mismatch parameter: `" + pname +
      "`. Got `" + jsKind(v) + "`, expected `string`");
  }
  return v;
}

// -- unicode -----------------------------------------------------------------

/*
 * True when s contains a lone surrogate. Conversions of such strings
 * through native code fail wholesale (empty result), so callers treat
 * them as empty up front to match.
 * @param {string} s - String to inspect.
 * @returns {boolean} True on any unpaired surrogate.
 */
function hasLoneSurrogate(s) {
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
 * UTF-8 bytes of a string. Callers guarantee no lone surrogates.
 * @param {string} s - String to encode.
 * @returns {Array<number>} UTF-8 byte values.
 */
function utf8Bytes(s) {
  var out = [];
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
      out.push(cp);
    } else if (cp < 0x800) {
      out.push(0xc0 | (cp >> 6), 0x80 | (cp & 0x3f));
    } else if (cp < 0x10000) {
      out.push(0xe0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3f),
        0x80 | (cp & 0x3f));
    } else {
      out.push(0xf0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3f),
        0x80 | ((cp >> 6) & 0x3f), 0x80 | (cp & 0x3f));
    }
  }
  return out;
}

/*
 * Strict UTF-8 decode: null on any malformed sequence (callers surface
 * that as an empty string, like the native side).
 * @param {Array<number>} bytes - UTF-8 byte values.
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

/*
 * String-or-bytes input as a clean string. Lone-surrogate strings and
 * malformed byte buffers both become "" (native behavior).
 * @param {string} fname - Function name for errors.
 * @param {string} pname - Parameter name for errors.
 * @param {any} v - string, Uint8Array, Uint8ClampedArray or ArrayBuffer.
 * @returns {string} Usable input string.
 */
function reqText(fname, pname, v) {
  if (typeof v === "string") {
    return hasLoneSurrogate(v) ? "" : v;
  }
  var bytes = null;
  if (v instanceof Uint8Array || v instanceof Uint8ClampedArray) {
    bytes = [];
    for (var i = 0; i < v.length; i++) bytes.push(v[i] & 0xff);
  } else if (v instanceof ArrayBuffer) {
    var u8 = new Uint8Array(v);
    bytes = [];
    for (var j = 0; j < u8.length; j++) bytes.push(u8[j]);
  } else {
    throw new Error(fname + ": type mismatch parameter: `" + pname +
      "`. Got `" + jsKind(v) + "`, expected `string or Uint8Array`");
  }
  var s = utf8DecodeStrict(bytes);
  return s === null ? "" : s;
}

// -- percent codecs (Nim std/uri rules) --------------------------------------

var HEXDIG = "0123456789ABCDEF";

/*
 * True for [0-9a-fA-F].
 * @param {string} c - Single character.
 * @returns {boolean} Hex digit or not.
 */
function isHexDigit(c) {
  return (c >= "0" && c <= "9") || (c >= "a" && c <= "f") ||
    (c >= "A" && c <= "F");
}

/*
 * Percent-encodes a string. Only RFC 3986 unreserved chars pass
 * through; space becomes `+` with usePlus, `%20` otherwise; everything
 * else is %XX (uppercase) over the UTF-8 bytes.
 * @param {string} s - Lone-surrogate-free string to encode.
 * @param {boolean} usePlus - Encode space as `+`.
 * @returns {string} Encoded string.
 */
function encodeUrl(s, usePlus) {
  var bytes = utf8Bytes(s);
  var out = "";
  for (var i = 0; i < bytes.length; i++) {
    var b = bytes[i];
    if ((b >= 97 && b <= 122) || (b >= 65 && b <= 90) ||
        (b >= 48 && b <= 57) || b === 45 || b === 46 || b === 95 ||
        b === 126) {
      out += String.fromCharCode(b);
    } else if (b === 32) {
      out += usePlus ? "+" : "%20";
    } else {
      out += "%" + HEXDIG[b >> 4] + HEXDIG[b & 15];
    }
  }
  return out;
}

/*
 * Decodes a percent-encoded string. Invalid % sequences stay literal;
 * `+` becomes a space only when decodePlus. Returns null on malformed
 * UTF-8 (callers surface that as an empty string).
 * @param {string} s - String to decode.
 * @param {boolean} decodePlus - Map `+` to space.
 * @returns {string|null} Decoded string, or null when malformed.
 */
function decodeUrl(s, decodePlus) {
  var bytes = [];
  var i = 0;
  while (i < s.length) {
    var c = s.charCodeAt(i);
    if (c === 37 && i + 2 < s.length && isHexDigit(s[i + 1]) &&
        isHexDigit(s[i + 2])) {
      bytes.push(parseInt(s.slice(i + 1, i + 3), 16));
      i += 3;
    } else if (c === 43 && decodePlus) {
      bytes.push(32);
      i++;
    } else if (c < 128) {
      bytes.push(c);
      i++;
    } else {
      var cp = s.charCodeAt(i);
      if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < s.length) {
        var lo = s.charCodeAt(i + 1);
        if (lo >= 0xdc00 && lo <= 0xdfff) {
          cp = 0x10000 + ((cp - 0xd800) << 10) + (lo - 0xdc00);
          var b = utf8Bytes(
            String.fromCharCode(0xd800 + ((cp - 0x10000) >> 10),
              0xdc00 + ((cp - 0x10000) & 0x3ff)));
          for (var k = 0; k < b.length; k++) bytes.push(b[k]);
          i += 2;
          continue;
        }
      }
      return null;
    }
  }
  return utf8DecodeStrict(bytes);
}

// -- query (byte-oriented, like Nim: no validation mid-pipeline) ----------

/*
 * Splits a raw query byte string into byte-level pairs. Strips one
 * leading ? or #, drops empty parts, splits on the first `=`.
 * @param {Array<number>} bytes - UTF-8 bytes of the raw query.
 * @returns {Array<{key: Array<number>, value: Array<number>>}>} Raw pairs.
 */
function splitPairs(bytes) {
  var pairs = [];
  var start = 0;
  if (bytes.length > 0 && (bytes[0] === 63 || bytes[0] === 35)) {
    start = 1;
  }
  var partStart = start;
  function pushPart(end) {
    if (end === partStart) return;
    var eq = -1;
    for (var i = partStart; i < end; i++) {
      if (bytes[i] === 61) {
        eq = i;
        break;
      }
    }
    if (eq === -1) {
      pairs.push({key: bytes.slice(partStart, end), value: []});
    } else {
      pairs.push({key: bytes.slice(partStart, eq),
        value: bytes.slice(eq + 1, end)});
    }
  }
  for (var j = start; j < bytes.length; j++) {
    if (bytes[j] === 38) {
      pushPart(j);
      partStart = j + 1;
    }
  }
  pushPart(bytes.length);
  return pairs;
}

/*
 * Decodes one percent-encoded field (byte level): %XX -> byte,
 * `+` -> space iff decodePlus, other bytes verbatim.
 * @param {Array<number>} bytes - Raw field bytes.
 * @param {boolean} decodePlus - Map `+` to space.
 * @returns {Array<number>} Decoded bytes.
 */
function decodeField(bytes, decodePlus) {
  var out = [];
  var i = 0;
  while (i < bytes.length) {
    var b = bytes[i];
    if (b === 37 && i + 2 < bytes.length && isHexByte(bytes[i + 1]) &&
        isHexByte(bytes[i + 2])) {
      out.push(hexVal(bytes[i + 1]) * 16 + hexVal(bytes[i + 2]));
      i += 3;
    } else if (b === 43 && decodePlus) {
      out.push(32);
      i++;
    } else {
      out.push(b);
      i++;
    }
  }
  return out;
}

/*
 * True for ASCII hex digit byte values.
 * @param {number} b - Byte value.
 * @returns {boolean} Hex digit or not.
 */
function isHexByte(b) {
  return (b >= 48 && b <= 57) || (b >= 97 && b <= 102) ||
    (b >= 65 && b <= 70);
}

/*
 * Numeric value of an ASCII hex digit byte.
 * @param {number} b - Byte value.
 * @returns {number} Nibble value.
 */
function hexVal(b) {
  if (b <= 57) return b - 48;
  if (b <= 70) return b - 55;
  return b - 87;
}

/*
 * Percent-encodes raw bytes (unreserved passthrough, space rule,
 * %XX uppercase). Output is pure ASCII.
 * @param {Array<number>} bytes - Bytes to encode.
 * @param {boolean} usePlus - Encode space as `+`.
 * @returns {string} Encoded string.
 */
function encodeBytes(bytes, usePlus) {
  var out = "";
  for (var i = 0; i < bytes.length; i++) {
    var b = bytes[i];
    if ((b >= 97 && b <= 122) || (b >= 65 && b <= 90) ||
        (b >= 48 && b <= 57) || b === 45 || b === 46 || b === 95 ||
        b === 126) {
      out += String.fromCharCode(b);
    } else if (b === 32) {
      out += usePlus ? "+" : "%20";
    } else {
      out += "%" + HEXDIG[b >> 4] + HEXDIG[b & 15];
    }
  }
  return out;
}

/*
 * [{key, value}] -> query string. Empty values drop the `=` (Nim
 * encodeQuery omitEq default). Keys/values are UTF-8 byte strings.
 * @param {Array<{key: Array<number>, value: Array<number>}>} pairs - Raw pairs.
 * @returns {string} Encoded query string.
 */
function encodeQuery(pairs) {
  var out = "";
  for (var i = 0; i < pairs.length; i++) {
    if (i > 0) out += "&";
    out += encodeBytes(pairs[i].key, true);
    if (pairs[i].value.length > 0) {
      out += "=" + encodeBytes(pairs[i].value, true);
    }
  }
  return out;
}

// -- authority (Nim parseAuthority state machine) --------------------------

/*
 * Splits userinfo@host:port exactly like Nim's parseAuthority: `@`
 * rotates the pending userinfo, `:` enters port mode (colons are
 * separators, never stored), brackets toggle IPv6 (and are dropped).
 * @param {string} auth - Authority string.
 * @returns {{username: string, password: string, hostname: string,
 *   port: string}} Split parts (port still a string here).
 */
function parseAuthorityInto(st, auth) {
  // Fast path: plain hosts skip the state machine entirely.
  if (auth.indexOf("@") === -1 && auth.indexOf(":") === -1 &&
      auth.indexOf("[") === -1 && auth.indexOf("]") === -1) {
    st.hostname += auth;
    return st;
  }
  // Same state machine as Nim's parseAuthority, accumulating into
  // arrays (per-char string += builds a throwaway rope per char).
  // Locals start from st's values so mailto continuations append
  // exactly like Nim's in-place mutation; `@` overwrites user/pass.
  var username = st.username, password = st.password;
  var host = [st.hostname], port = [st.port];
  var inPort = false, inIPv6 = false;
  for (var i = 0; i < auth.length; i++) {
    var ch = auth[i];
    if (ch === "@") {
      password = port.join("");
      port = [];
      username = host.join("");
      host = [];
      inPort = false;
    } else if (ch === ":") {
      if (inIPv6) {
        host.push(ch);
      } else {
        inPort = true;
      }
    } else if (ch === "[") {
      inIPv6 = true;
    } else if (ch === "]") {
      inIPv6 = false;
    } else if (inPort) {
      port.push(ch);
    } else {
      host.push(ch);
    }
  }
  st.username = username;
  st.password = password;
  st.hostname = host.join("");
  st.port = port.join("");
  return st;
}

/*
 * Splits userinfo@host:port exactly like Nim's parseAuthority: `@`
 * rotates the pending userinfo, `:` enters port mode (colons are
 * separators, never stored), brackets toggle IPv6 (and are dropped).
 * @param {string} auth - Authority string.
 * @returns {{username: string, password: string, hostname: string,
 *   port: string}} Split parts (port still a string here).
 */
function parseAuthority(auth) {
  return parseAuthorityInto({username: "", password: "", hostname: "",
    port: ""}, auth);
}

// -- scheme ----------------------------------------------------------------

var SCHEME_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+-.";

/*
 * Splits `scheme:rest` (Nim parseUri scheme rule: longest
 * [A-Za-z0-9+.-] run followed by `:`; anything else is relative).
 * @param {string} s - String to split.
 * @returns {{scheme: string, rest: string, relative: boolean}} Split parts.
 */
function splitScheme(s) {
  var i = 0;
  while (i < s.length && SCHEME_CHARS.indexOf(s[i]) !== -1) i++;
  if (i > 0 && i < s.length && s[i] === ":") {
    return {scheme: s.slice(0, i), rest: s.slice(i + 1), relative: false};
  }
  if (i === 0 && s.length > 0 && s[0] === ":") {
    return {scheme: "", rest: s.slice(1), relative: false};
  }
  return {scheme: "", rest: s, relative: true};
}

// -- port ------------------------------------------------------------------

/*
 * Nim parseInt semantics for ports: optional sign, underscores ignored,
 * decimal digits, must fit int64. Returns a Number.
 * @param {string} text - Port string.
 * @returns {number} Numeric port.
 */
function parsePort(text) {
  if (!/^[+-]?[\d_]+$/.test(text)) {
    throw new Error("parse: port is not numeric");
  }
  var digits = text.replace(/_/g, "");
  var neg = false;
  if (digits[0] === "+" || digits[0] === "-") {
    neg = digits[0] === "-";
    digits = digits.slice(1);
  }
  digits = digits.replace(/^0+/, "");
  if (digits === "") return 0;
  if (digits.length > 19) throw new Error("parse: port is not numeric");
  var n = Number((neg ? "-" : "") + digits);
  if (!isFinite(n) || Math.abs(n) > 9223372036854775807) {
    throw new Error("parse: port is not numeric");
  }
  return n;
}

// -- parse -----------------------------------------------------------------

/*
 * Parses a URI reference into its parts (no normalization, no decoding
 * of path/host, case preserved; `mailto:` paths hold userinfo@host).
 * @param {string|Uint8Array|Uint8ClampedArray|ArrayBuffer} input - URI.
 * @returns {object} Parsed parts (absent strings/objects omitted, port
 * is an int when present).
 */
function parseUrl(input) {
  var s = reqText("parse", "text", input);
  var doubleSlash = s.length > 1 && s[0] === "/" && s[1] === "/";
  if (doubleSlash) {
    // No scheme; authority directly (Nim parseUri doubleSlash rule).
    var authEnd = s.length;
    for (var i = 2; i < s.length; i++) {
      var c = s[i];
      if (c === "/" || c === "?" || c === "#") {
        authEnd = i;
        break;
      }
    }
    var auth = s.slice(2, authEnd);
    var rest = s.slice(authEnd);
    var username = "", password = "", hostname = "", port = "";
    if (auth.length > 0) {
      var a = parseAuthority(auth);
      username = a.username;
      password = a.password;
      hostname = a.hostname;
      port = a.port;
    }
    return parsePath2("", username, password, hostname, port, rest);
  }
  if (s.length > 0 && s[0] === "/") {
    return parsePath2("", "", "", "", "", s);
  }
  var sp = splitScheme(s);
  if (sp.relative) {
    return parsePath2("", "", "", "", "", s);
  }
  var scheme = sp.scheme;
  rest = sp.rest;
  username = "";
  password = "";
  hostname = "";
  port = "";
  if (rest.length > 1 && rest[0] === "/" && rest[1] === "/") {
    var authEnd = rest.length;
    for (var i = 2; i < rest.length; i++) {
      var c = rest[i];
      if (c === "/" || c === "?" || c === "#") {
        authEnd = i;
        break;
      }
    }
    var auth = rest.slice(2, authEnd);
    rest = rest.slice(authEnd);
    if (auth.length > 0) {
      var a = parseAuthority(auth);
      username = a.username;
      password = a.password;
      hostname = a.hostname;
      port = a.port;
    }
  }
  return parsePath2(scheme, username, password, hostname, port, rest);
}

/*
 * Splits the post-authority remainder into path/query/fragment
 * (first `?` and `#` win), applies the mailto rule, and builds the
 * result object (absent strings omitted, port numeric).
 * @param {string} scheme - URI scheme (may be "").
 * @param {string} username - From authority ("") .
 * @param {string} password - From authority ("").
 * @param {string} hostname - From authority ("").
 * @param {string} port - From authority, still a string ("").
 * @param {string} rest - Post-authority remainder.
 * @returns {object} Parsed parts.
 */
function parsePath2(scheme, username, password, hostname, port, rest) {
  var path = rest, queryStr = "", anchor = "";
  var qi = -1, hi = -1, i;
  for (i = 0; i < rest.length; i++) {
    var c = rest[i];
    if (c === "?" && qi === -1 && hi === -1) qi = i;
    else if (c === "#" && hi === -1) hi = i;
  }
  if (qi !== -1) {
    path = rest.slice(0, qi);
    if (hi !== -1) {
      queryStr = rest.slice(qi + 1, hi);
      anchor = rest.slice(hi + 1);
    } else {
      queryStr = rest.slice(qi + 1);
    }
  } else if (hi !== -1) {
    path = rest.slice(0, hi);
    anchor = rest.slice(hi + 1);
  }
  // mailto: the path actually holds userinfo@host (Nim parsePath rule).
  // It continues the same state machine (appending), so a pre-parsed
  // authority is extended, not replaced. Empty path is a no-op either way.
  if (path !== "" && scheme.toLowerCase() === "mailto") {
    var st = {username: username, password: password, hostname: hostname,
      port: port};
    parseAuthorityInto(st, path);
    username = st.username;
    password = st.password;
    hostname = st.hostname;
    port = st.port;
    path = "";
  }
  var obj = {scheme: scheme};
  if (username !== "") obj.username = username;
  if (password !== "") obj.password = password;
  obj.hostname = hostname;
  if (port !== "") obj.port = parsePort(port);
  obj.path = path;
  obj.query = decodePairs(queryStr);
  if (anchor !== "") obj.fragment = anchor;
  obj.isAbsolute = scheme !== "" && (hostname !== "" || path !== "");
  return obj;
}

/*
 * Decodes a raw query string into [{key, value}] (public parse shape).
 * Malformed values become "".
 * @param {string} queryStr - Raw query string.
 * @returns {Array<QueryPair>} Decoded pairs.
 */
function decodePairs(queryStr) {
  var fast = parseQueryFast(queryStr);
  if (fast !== null) return fast;
  var out = [];
  var pairs = splitPairs(utf8Bytes(queryStr));
  for (var i = 0; i < pairs.length; i++) {
    var k = utf8DecodeStrict(decodeField(pairs[i].key, true));
    var v = utf8DecodeStrict(decodeField(pairs[i].value, true));
    out.push({key: k === null ? "" : k, value: v === null ? "" : v});
  }
  return out;
}

// -- format ----------------------------------------------------------------

/*
 * Reads an optional string field (absent/undefined -> "").
 * @param {object} obj - Input object.
 * @param {string} key - Field name.
 * @returns {string} Field value (lone surrogates become "").
 */
function optField(obj, key) {
  if (!Object.prototype.hasOwnProperty.call(obj, key)) return "";
  var v = obj[key];
  if (v === undefined) return "";
  if (typeof v !== "string") {
    throw new Error("format: ." + key + " must be a string, got " +
      jsKind(v));
  }
  return hasLoneSurrogate(v) ? "" : v;
}

/*
 * Raw query string -> decoded byte pairs (hex and + resolved, no
 * validation). Used when the pairs are re-encoded, never shown.
 * @param {string} q - Raw query string.
 * @returns {Array<{key: Array<number>, value: Array<number>>}> Raw pairs.
 */
function parseQueryBytes(q) {
  var raws = splitPairs(utf8Bytes(q));
  var out = [];
  for (var i = 0; i < raws.length; i++) {
    out.push({key: decodeField(raws[i].key, true),
      value: decodeField(raws[i].value, true)});
  }
  return out;
}

/*
 * Reads .query as string | [{key,value}] | [[k,v]] | {k:v}, always as
 * UTF-8 byte pairs (string input is decoded, so `+`/escapes normalize
 * on re-encode, like Nim's parse-then-encode).
 * Absent -> []. Mirrors Nim's readQueryField error shapes.
 * @param {object} obj - Input object.
 * @returns {Array<{key: Array<number>, value: Array<number>>}> Raw pairs.
 */
function readQueryField(obj) {
  if (!Object.prototype.hasOwnProperty.call(obj, "query")) return [];
  var f = obj.query;
  if (f === undefined) return [];
  if (typeof f === "string") {
    var fs = hasLoneSurrogate(f) ? "" : f;
    return parseQueryBytes(fs);
  }
  if (Array.isArray(f)) {
    var pairs = [];
    for (var i = 0; i < f.length; i++) {
      var item = f[i];
      if (Array.isArray(item)) {
        if (item.length !== 2 || typeof item[0] !== "string" ||
            typeof item[1] !== "string") {
          throw new Error("format: .query[" + i +
            "] must be [key, value] strings");
        }
        pairs.push({key: utf8Bytes(cleanField(item[0])),
          value: utf8Bytes(cleanField(item[1]))});
      } else if (item !== null && typeof item === "object") {
        if (typeof item.key !== "string" ||
            typeof item.value !== "string") {
          throw new Error("format: .query[" + i +
            "] needs string key/value");
        }
        pairs.push({key: utf8Bytes(cleanField(item.key)),
          value: utf8Bytes(cleanField(item.value))});
      } else {
        throw new Error("format: .query[" + i +
          "] must be {key, value} or [k, v]");
      }
    }
    return pairs;
  }
  if (f !== null && typeof f === "object") {
    var out = [];
    var keys = Object.keys(f);
    for (var k = 0; k < keys.length; k++) {
      var av = f[keys[k]];
      if (typeof av !== "string") {
        throw new Error("format: .query." + keys[k] +
          " must be a string");
      }
      out.push({key: utf8Bytes(cleanField(keys[k])),
        value: utf8Bytes(cleanField(av))});
    }
    return out;
  }
  throw new Error("format: .query must be an array, object or string");
}

/*
 * A user string crossing into native-land: lone surrogates fail the
 * conversion wholesale (empty result), mirroring the native side.
 * @param {string} s - String to sanitize.
 * @returns {string} s, or "" when it holds lone surrogates.
 */
function cleanField(s) {
  return hasLoneSurrogate(s) ? "" : s;
}

/*
 * Inverse of parse: assembles scheme://[user[:pass]@]host[:port]path
 * [?query][#fragment]. `host` stands in for a missing `hostname`;
 * `anchor` (minus one leading `#`) for a missing `fragment`; an empty
 * port string is absent; query strings are re-parsed and normalized.
 * @param {object} obj - URL object (must not be an array).
 * @returns {string} Assembled URL.
 */
function formatUrl(obj) {
  if (obj === null || typeof obj !== "object" || Array.isArray(obj)) {
    throw new Error("format: needs a URL object");
  }
  var scheme = optField(obj, "scheme");
  var username = optField(obj, "username");
  var password = optField(obj, "password");
  var hostname = optField(obj, "hostname");
  if (hostname === "") {
    hostname = optField(obj, "host");
  }
  var path = optField(obj, "path");
  var fragment = optField(obj, "fragment");
  if (fragment === "") {
    fragment = optField(obj, "anchor");
    if (fragment !== "" && fragment[0] === "#") {
      fragment = fragment.slice(1);
    }
  }
  var portStr = "";
  if (Object.prototype.hasOwnProperty.call(obj, "port")) {
    var p = obj.port;
    if (p !== undefined) {
      if (typeof p === "number") {
        if (!isFinite(p) || Math.floor(p) !== p || p < 1 || p > 65535) {
          throw new Error("format: .port must be 1..65535");
        }
        portStr = String(p);
      } else if (typeof p === "string") {
        if (hasLoneSurrogate(p)) {
          p = "";
        }
        if (p !== "") {
          var n = parsePort(p);
          if (n < 1 || n > 65535) {
            throw new Error("format: .port must be 1..65535");
          }
          portStr = String(n);
        }
      } else {
        throw new Error("format: .port must be an integer 1..65535");
      }
    }
  }
  var pairs = readQueryField(obj);
  var out = "";
  if (scheme !== "") {
    out += scheme + "://";
  }
  if (username !== "") {
    out += username;
    if (password !== "") {
      out += ":" + password;
    }
    out += "@";
  }
  if (hostname.length > 0 && hostname[hostname.length - 1] === "/") {
    out += hostname.slice(0, -1);
  } else {
    out += hostname;
  }
  if (portStr !== "") {
    out += ":" + portStr;
  }
  if (path !== "") {
    if (hostname !== "" && path[0] !== "/") {
      out += "/";
    }
    out += path;
  }
  if (pairs.length > 0) {
    out += "?" + encodeQuery(pairs);
  }
  if (fragment !== "") {
    out += "#" + fragment;
  }
  return out;
}

/*
 * Fast path: queries without % or + need no decoding or UTF-8 work —
 * split on &/= directly (ASCII delimiters can't hide in multibyte
 * sequences, and the input has no lone surrogates by contract).
 * @param {string} queryStr - Raw query string.
 * @returns {Array<QueryPair>|null} Decoded pairs, or null if %/+ present.
 */
function parseQueryFast(queryStr) {
  if (queryStr.indexOf("%") !== -1 || queryStr.indexOf("+") !== -1) {
    return null;
  }
  var s = queryStr;
  if (s.length > 0 && (s[0] === "?" || s[0] === "#")) {
    s = s.slice(1);
  }
  var pairs = [];
  if (s === "") return pairs;
  var start = 0;
  var push = function (end) {
    if (end > start) {
      var eq = s.indexOf("=", start);
      if (eq === -1 || eq >= end) {
        pairs.push({key: s.slice(start, end), value: ""});
      } else {
        pairs.push({key: s.slice(start, eq),
          value: s.slice(eq + 1, end)});
      }
    }
    start = end + 1;
  };
  for (var i = 0; i < s.length; i++) {
    if (s[i] === "&") {
      push(i);
    }
  }
  push(s.length);
  return pairs;
}

// -- module ----------------------------------------------------------------

/*
 * Parses a query string into [{key, value}].
 * @param {string|Uint8Array|Uint8ClampedArray|ArrayBuffer} text - Query.
 * @returns {Array<QueryPair>} Decoded pairs.
 */
function parseQuery(text) {
  return decodePairs(reqText("parseQuery", "text", text));
}

/*
 * Encodes query pairs (or a query string, re-parsed and normalized).
 * @param {Array|object|string} value - Pairs, map, or raw query string.
 * @returns {string} Encoded query string.
 */
function stringifyQuery(value) {
  if (value === null) {
    throw new Error("stringifyQuery: needs query pairs");
  }
  if (value === undefined) {
    return "";
  }
  if (typeof value === "string") {
    var vs = hasLoneSurrogate(value) ? "" : value;
    return encodeQuery(parseQueryBytes(vs));
  }
  var wrap;
  if (Array.isArray(value)) {
    wrap = {query: value};
  } else if (typeof value === "object") {
    wrap = {query: value};
  } else {
    throw new Error("stringifyQuery: needs query pairs");
  }
  return encodeQuery(readQueryField(wrap));
}

/*
 * Percent-encodes a string (%20 for space).
 * @param {string} text - String to encode.
 * @returns {string} Encoded string ("" on lone surrogates).
 */
function encode(text) {
  reqStr("encode", "text", text);
  if (hasLoneSurrogate(text)) return "";
  return encodeUrl(text, false);
}

/*
 * Decodes a percent-encoded string (`+` stays literal).
 * @param {string} text - String to decode.
 * @returns {string} Decoded string ("" on malformed input).
 */
function decode(text) {
  reqStr("decode", "text", text);
  var s = hasLoneSurrogate(text) ? "" : text;
  var r = decodeUrl(s, false);
  return r === null ? "" : r;
}

/*
 * Percent-encodes a string (%20 for space).
 * @param {string} text - String to encode.
 * @returns {string} Encoded string ("" on lone surrogates).
 */
function encodeComponent(text) {
  return encode(text);
}

/*
 * Decodes a percent-encoded string (`+` stays literal).
 * @param {string} text - String to decode.
 * @returns {string} Decoded string ("" on malformed input).
 */
function decodeComponent(text) {
  return decode(text);
}

/*
 * Parses a URI reference into its parts.
 * @param {string|Uint8Array|Uint8ClampedArray|ArrayBuffer} text - URI.
 * @returns {object} Parsed parts (see ParsedUrl).
 */
function parse(text) {
  return parseUrl(text);
}

/*
 * Inverse of parse: assembles a URL string from its parts.
 * @param {object} obj - URL object (must not be an array).
 * @returns {string} Assembled URL.
 */
function format(obj) {
  return formatUrl(obj);
}

module.exports = {
  parse: parse,
  format: format,
  parseQuery: parseQuery,
  stringifyQuery: stringifyQuery,
  encode: encode,
  decode: decode,
  encodeComponent: encodeComponent,
  decodeComponent: decodeComponent
};
