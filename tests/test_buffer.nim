import unittest

import carne
import carne/modules
import carne/std/buffer

registerStd("std/buffer", buffer.install)

test "utf8EncodeInto writes ascii and returns count":
  check runCode(
    "var u = new Uint8Array(8);" &
    "var n = require('std/buffer').utf8EncodeInto(u, 0, 'hello');" &
    "n + ':' + u[0] + ',' + u[1] + ',' + u[4]") == "5:104,101,111"

test "utf8EncodeInto respects offset and multibyte":
  check runCode(
    "var u = new Uint8Array(16);" &
    "var n = require('std/buffer').utf8EncodeInto(u, 3, 'h\\u00e9');" &
    "n + ':' + u[3] + ',' + u[4] + ',' + u[5]") == "3:104,195,169"

test "utf8EncodeInto empty string writes nothing":
  check runCode(
    "require('std/buffer').utf8EncodeInto(new Uint8Array(4), 4, '')") ==
    "0"

test "utf8EncodeInto accepts ArrayBuffer and clamped":
  check runCode(
    "var b = require('std/buffer');" &
    "var ab = new ArrayBuffer(4);" &
    "var c = new Uint8ClampedArray(4);" &
    "b.utf8EncodeInto(ab, 1, 'AB') + ',' + " &
    "b.utf8EncodeInto(c, 0, 'CD')") == "2,2"

test "utf8DecodeStrict roundtrips multibyte":
  check runCode(
    "var b = require('std/buffer');" &
    "var u = new Uint8Array(32);" &
    "var n = b.utf8EncodeInto(u, 0, 'h\\u00e9llo \\u2713 \\ud83d\\ude00');" &
    "JSON.stringify(b.utf8DecodeStrict(u, 0, n))") ==
    "\"héllo ✓ 😀\""

test "utf8DecodeStrict empty range is empty":
  check runCode(
    "JSON.stringify(require('std/buffer').utf8DecodeStrict(" &
    "new Uint8Array(4), 2, 2))") == "\"\""

test "utf8EncodeInto throws on lone surrogate":
  expect CarneError:
    discard runCode(
      "require('std/buffer').utf8EncodeInto(new Uint8Array(8), 0, " &
      "'\\ud83d')")

test "utf8DecodeStrict throws on malformed input":
  for (bad, n) in [("[0xC3]", 1), ("[0xC3, 0x28]", 2), ("[0x80]", 1),
      ("[0xED, 0xA0, 0x80]", 3), ("[0xF4, 0x90, 0x80, 0x80]", 4),
      ("[0xE2, 0x82]", 2)]:
    expect CarneError:
      discard runCode(
        "require('std/buffer').utf8DecodeStrict(new Uint8Array(" & bad &
        "), 0, " & $n & ")")

test "bounds errors throw":
  expect CarneError:
    discard runCode(
      "require('std/buffer').utf8EncodeInto(new Uint8Array(2), 0, 'abc')")
  expect CarneError:
    discard runCode(
      "require('std/buffer').utf8EncodeInto(new Uint8Array(4), 5, 'a')")
  expect CarneError:
    discard runCode(
      "require('std/buffer').utf8EncodeInto(new Uint8Array(4), -1, 'a')")
  expect CarneError:
    discard runCode(
      "require('std/buffer').utf8DecodeStrict(new Uint8Array(2), 0, 3)")
  expect CarneError:
    discard runCode(
      "require('std/buffer').utf8DecodeStrict(new Uint8Array(2), 2, 1)")

test "subarray views with nonzero byteOffset decode":
  check runCode(
    "var b = require('std/buffer');" &
    "var u = new Uint8Array([0, 0, 104, 195, 169, 0, 0]);" &
    "var sub = u.subarray(2, 5);" &
    "JSON.stringify(b.utf8DecodeStrict(sub, 0, sub.length))") ==
    "\"hé\""
  check runCode(
    "var b = require('std/buffer');" &
    "var u = new Uint8Array([0, 0, 0, 0, 9, 9, 0, 0, 0, 0, 0]);" &
    "var sub = u.subarray(4, 9);" &
    "var n = b.utf8EncodeInto(sub, 2, '\\u2713');" &
    "n + ':' + JSON.stringify(b.utf8DecodeStrict(sub, 2, 5))") ==
    "3:\"✓\""

test "type mismatches throw":
  expect CarneError:
    discard runCode("require('std/buffer').utf8EncodeInto({}, 0, 'a')")
  expect CarneError:
    discard runCode("require('std/buffer').utf8EncodeInto('str', 0, 'a')")
  expect CarneError:
    discard runCode("require('std/buffer').utf8DecodeStrict('str', 0, 1)")
  expect CarneError:
    discard runCode(
      "require('std/buffer').utf8EncodeInto(new Uint8Array(4), 0, 5)")
