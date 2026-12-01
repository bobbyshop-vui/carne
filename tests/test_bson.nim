import unittest

import carne
import carne/modules
import carne/std/bson

registerStd("std/bson", bson.install)

test "bson stringify/parse roundtrip":
  check runCode(
    "JSON.stringify(require('std/bson').parse(require('std/bson').stringify(" &
    "{hello: 'world', n: 42, t: true, z: null, a: [1, 'x'], o: {k: 'v'}})))") ==
    """{"hello":"world","n":42,"t":true,"z":null,"a":[1,"x"],"o":{"k":"v"}}"""

test "bson roundtrip with floats and unicode":
  check runCode(
    "JSON.stringify(require('std/bson').parse(require('std/bson').stringify(" &
    "{price: 9.99, neg: -0.5, s: 'héllo wörld ✓', big: 123456789})))") ==
    """{"price":9.99,"neg":-0.5,"s":"héllo wörld ✓","big":123456789}"""

test "bson parse rejects text":
  expect CarneError:
    discard runCode("require('std/bson').parse('just text')")

test "bson bytes roundtrip":
  check runCode(
    "JSON.stringify(require('std/bson').parse(" &
    "require('std/bson').stringifyBytes({a: 1, s: 'x'})))") ==
    """{"a":1,"s":"x"}"""
  check runCode(
    "require('std/bson').stringifyBytes({a: 1}) instanceof Uint8Array") ==
    "true"

test "bson parse accepts Uint8Array":
  check runCode(
    "const b = require('std/bson');" &
    "JSON.stringify(b.parse(b.stringifyBytes({n: 7})))") ==
    """{"n":7}"""
