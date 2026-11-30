import std/[os, unittest, strutils]

import squeezy

import carne/gen/bundle

proc freshDir(name: string): string =
  result = getTempDir() / name
  if dirExists(result):
    removeDir(result)
  createDir(result)

test "parseBundleFormat accepts six formats and aliases":
  check parseBundleFormat("") == bfES
  check parseBundleFormat("es") == bfES
  check parseBundleFormat("ES") == bfES
  check parseBundleFormat("cjs") == bfCJS
  check parseBundleFormat("commonjs") == bfCJS
  check parseBundleFormat("iife") == bfIIFE
  check parseBundleFormat("umd") == bfUMD
  check parseBundleFormat("amd") == bfAMD
  check parseBundleFormat("system") == bfSystem
  check parseBundleFormat("systemjs") == bfSystem
  expect BundleError:
    discard parseBundleFormat("html")
  expect BundleError:
    discard parseBundleFormat("all")

test "toSqueezyFormat maps every format":
  check toSqueezyFormat(bfES) == fmtES
  check toSqueezyFormat(bfCJS) == fmtCJS
  check toSqueezyFormat(bfIIFE) == fmtIIFE
  check toSqueezyFormat(bfUMD) == fmtUMD
  check toSqueezyFormat(bfAMD) == fmtAMD
  check toSqueezyFormat(bfSystem) == fmtSystem

test "isJsExt covers script extensions":
  check isJsExt("js")
  check isJsExt("JS")
  check isJsExt("mjs")
  check isJsExt("cjs")
  check isJsExt("jsx")
  check isJsExt("ts")
  check not isJsExt("css")
  check not isJsExt("json")

test "bundleCommand bundles relative imports to a file":
  let dir = freshDir("carne_genbundle_basic")
  defer: removeDir(dir)
  writeFile(dir / "lib.js", "export const answer = 42;\n")
  writeFile(dir / "entry.js",
    "import { answer } from './lib.js';\n" &
    "console.log(answer);\n")
  let output = dir / "bundle.js"
  check bundleCommand(dir / "entry.js", output, minify = false) == 0
  check fileExists(output)
  let code = readFile(output)
  check code.contains("42")
  check code.contains("console.log")

test "bundleCommand minifies by default":
  let dir = freshDir("carne_genbundle_minify")
  defer: removeDir(dir)
  writeFile(dir / "entry.js",
    "function  hello(   name )  {\n" &
    "  return 'hi ' + name;\n" &
    "}\n" &
    "console.log(hello('ada'));\n")
  let raw = dir / "raw.js"
  let min = dir / "min.js"
  check bundleCommand(dir / "entry.js", raw, minify = false) == 0
  check bundleCommand(dir / "entry.js", min) == 0
  check readFile(min).len < readFile(raw).len

test "bundleCommand mangles locals in wrapped formats":
  # es output keeps native import/export bindings, so squeezy only
  # mangles wrapped formats (cjs/iife/umd/amd/system)
  let dir = freshDir("carne_genbundle_mangle")
  defer: removeDir(dir)
  writeFile(dir / "entry.js",
    "function computeTotal(firstNumber, secondNumber) {\n" &
    "  return firstNumber + secondNumber;\n" &
    "}\n" &
    "console.log(computeTotal(19, 23));\n")
  let output = dir / "bundle.js"
  check bundleCommand(dir / "entry.js", output,
    minify = true, mangle = true, format = bfIIFE,
    moduleName = "MyLib") == 0
  let code = readFile(output)
  check not code.contains("firstNumber")
  check not code.contains("secondNumber")
  check code.contains("MyLib")
  check code.contains("console.log")

test "bundleCommand leaves externals untouched":
  let dir = freshDir("carne_genbundle_external")
  defer: removeDir(dir)
  writeFile(dir / "entry.js",
    "import React from 'react';\n" &
    "console.log(React.version);\n")
  let output = dir / "bundle.js"
  check bundleCommand(dir / "entry.js", output, minify = false,
    externals = @["react"]) == 0
  check readFile(output).contains("react")

test "bundleCommand inlines css imports":
  let dir = freshDir("carne_genbundle_css")
  defer: removeDir(dir)
  writeFile(dir / "reset.css", "html { margin: 0; }\n")
  writeFile(dir / "entry.css",
    "@import './reset.css';\n" &
    "body { color: red; }\n")
  let output = dir / "bundle.css"
  check bundleCommand(dir / "entry.css", output) == 0
  let code = readFile(output)
  check code.contains("margin")
  check code.contains("color")

test "bundleCommand emits a source map next to output":
  let dir = freshDir("carne_genbundle_map")
  defer: removeDir(dir)
  writeFile(dir / "lib.js", "export const answer = 42;\n")
  writeFile(dir / "entry.js",
    "import { answer } from './lib.js';\n" &
    "console.log(answer);\n")
  let output = dir / "bundle.js"
  check bundleCommand(dir / "entry.js", output,
    sourceMap = true, format = bfES) == 0
  check fileExists(output)
  check fileExists(output & ".map")
  check getFileSize(output & ".map") > 0

test "bundleCommand reports missing entry without raising":
  let dir = freshDir("carne_genbundle_missing")
  defer: removeDir(dir)
  check bundleCommand(dir / "nope.js", dir / "out.js") == 1
  check not fileExists(dir / "out.js")

test "bundleCommand rejects unsupported extensions":
  let dir = freshDir("carne_genbundle_ext")
  defer: removeDir(dir)
  writeFile(dir / "data.json", "{}\n")
  check bundleCommand(dir / "data.json", dir / "out.js") == 1
  check not fileExists(dir / "out.js")
