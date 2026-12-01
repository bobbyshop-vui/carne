import std/os
import unittest

import carne
import carne/modules
import carne/pkg/stdsync

let stdHome = getTempDir() / "carne_std_bson"
removeDir(stdHome)
createDir(stdJsStore(stdHome))
copyFile(currentSourcePath.parentDir() / ".." / "src" / "carne" /
  "std" / "js" / "bson.js", stdJsStore(stdHome) / "bson.js")
initStdDispatcher(stdHome)

test "bson stringify/parse roundtrip":
  check runCode(
    "JSON.stringify(require('std/bson').parse(require('std/bson').stringify(" &
    "{hello: 'world', n: 42, t: true, z: null, a: [1, 'x'], o: {k: 'v'}})))") ==
    """{"hello":"world","n":42,"t":true,"z":null,"a":[1,"x"],"o":{"k":"v"}}"""

test "bson roundtrip with floats and unicode":
  check runCode(
    "JSON.stringify(require('std/bson').parse(require('std/bson').stringify(" &
    "{price: 9.99, neg: -0.5, s: 'h\u00e9llo w\u00f6rld \u2713', big: 123456789})))") ==
    "{\"price\":9.99,\"neg\":-0.5,\"s\":\"h\u00e9llo w\u00f6rld \u2713\",\"big\":123456789}"

test "bson parse rejects text":
  expect CarneError:
    discard runCode("require('std/bson').parse('just text')")

test "bson rejects non-object top level":
  for bad in ["5", "'str'", "null", "true", "undefined"]:
    expect CarneError:
      discard runCode("require('std/bson').stringify(" & bad & ")")

test "bson golden bytes":
  # Hand-verified against the BSON spec (int32 LE length, type tag,
  # cstring key, LE payload, trailing NUL).
  check runCode(
    "var u = require('std/bson').stringifyBytes({});" &
    "u.length") == "5"
  check runCode(
    "var u = require('std/bson').stringifyBytes({a: 1});" &
    "var h = '';" &
    "for (var i = 0; i < u.length; i++) {" &
    "  h += ('0' + u[i].toString(16)).slice(-2);" &
    "}" &
    "h") == "0c0000001061000100000000"

test "bson bytes roundtrip":
  check runCode(
    "var b = require('std/bson');" &
    "JSON.stringify(b.parse(b.stringifyBytes({n: 7})))") ==
    """{"n":7}"""
  check runCode(
    "require('std/bson').stringifyBytes({a: 1}) instanceof Uint8Array") ==
    "true"

test "bson extended types roundtrip":
  check runCode(
    "var b = require('std/bson');" &
    "JSON.stringify(b.parse(b.stringify({" &
    "$oid: '507f1f77bcf86cd799439011'," &
    "$date: 1234567890000," &
    "$binary: {base64: 'aGVsbG8=', subType: '00'}," &
    "$regularExpression: {pattern: '^a.*', options: 'i'}," &
    "$timestamp: {t: 123, i: 1}," &
    "$minKey: 1, $maxKey: 1})))") ==
    """{"$oid":"507f1f77bcf86cd799439011",""" &
    """"$date":1234567890000,""" &
    """"$binary":{"base64":"aGVsbG8=","subType":"00"},""" &
    """"$regularExpression":{"pattern":"^a.*","options":"i"},""" &
    """"$timestamp":{"t":123,"i":1},"$minKey":1,"$maxKey":1}"""

test "bson malformed input throws":
  for bad in ["'\\x05\\x00\\x00\\x00\\x00\\x00'",
      "'\\xff\\xff\\xff\\xff\\x00'"]:
    expect CarneError:
      discard runCode("require('std/bson').parse(" & bad & ")")

test "bson randomized roundtrips":
  check runCode("""
    var b = require('std/bson');
    var seed = 424242;
    function rnd(n) { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed % n; }
    var strs = ["", "x", "hello", "a b", "uni-\u00e9", "\ud83d\ude00", "a:b", '"q"', "x".repeat(50)];
    function rv(d) {
      if (d > 2) return rnd(1000);
      var r = rnd(10);
      if (r < 2) return null;
      if (r < 3) return rnd(2) === 0;
      if (r < 5) return rnd(2000) - 1000;
      if (r < 6) return rnd(1000) / 3.7;
      if (r === 6) return strs[rnd(strs.length)];
      if (r < 8) { var a = []; for (var i = 0, n = rnd(4); i < n; i++) a.push(rv(d + 1)); return a; }
      var o = {}; for (var j = 0, m = 1 + rnd(4); j < m; j++) o["f" + rnd(20) + "_" + j] = rv(d + 1);
      return o;
    }
    var bad = 0;
    for (var t = 0; t < 120; t++) {
      var v = t % 4 === 0 ? [] : {};
      if (Array.isArray(v)) { for (var k = 0, n = rnd(5); k < n; k++) v.push(rv(1)); }
      else { for (var k2 = 0, m2 = 1 + rnd(5); k2 < m2; k2++) v["g" + rnd(30) + "_" + k2] = rv(1); }
      var norm = JSON.parse(JSON.stringify(v));
      // Empty arrays decode as empty objects (BSON has no empty-array
      // marker; matches the native decoder).
      if (Array.isArray(norm) && norm.length === 0) norm = {};
      var rt = JSON.parse(JSON.stringify(b.parse(b.stringifyBytes(v))));
      if (JSON.stringify(rt) !== JSON.stringify(norm)) bad++;
    }
    bad;
    """) == "0"
