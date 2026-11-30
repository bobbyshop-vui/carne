# Carne `carne gen bundle` — bundle, minify and mangle JS (and CSS).
#
#   carne gen bundle <entry.js|entry.css> [--out:file] [--format:es]
#     [--name:Mod] [--minify:false] [--mangle] [--sourcemap]
#     [--preserve-comments] [--external:a,b] [--node-path:dir]
#
# A thin command over pkg/squeezy: resolves the module graph from the
# entry (relative, absolute and bare `node_modules` specifiers, honoring
# `package.json` exports/main/module), then emits one file, minified by
# default (`--minify:false` opts out; `--mangle` implies minify). CSS
# entries inline `@import` and minify; `--format`/`--sourcemap` only
# apply to JS (warned and ignored otherwise). `--sourcemap` needs `-o`
# and only supports the `es` format: it bundles raw first, then runs one
# minify pass so the map covers the whole bundle instead of fragments.
#
# This module stays threads-free and importable from unit tests.

import std/[os, strutils]

import squeezy

import ../cli

type
  BundleError* = object of CatchableError
    ## A `carne gen bundle` usage or bundling error (message is user-facing).

  BundleFormat* = enum
    ## Output wrapper for `carne gen bundle` (squeezy formats).
    bfES
    bfCJS
    bfIIFE
    bfUMD
    bfAMD
    bfSystem

proc parseBundleFormat*(s: string): BundleFormat =
  ## `es` | `cjs` | `iife` | `umd` | `amd` | `system` ("" means es,
  ## `commonjs` and `systemjs` accepted as aliases). Raises BundleError
  ## otherwise.
  case s.strip().toLowerAscii()
  of "", "es":
    bfES
  of "cjs", "commonjs":
    bfCJS
  of "iife":
    bfIIFE
  of "umd":
    bfUMD
  of "amd":
    bfAMD
  of "system", "systemjs":
    bfSystem
  else:
    raise newException(BundleError,
      "unknown format \"" & s.strip() &
      "\" (want es, cjs, iife, umd, amd or system)")

proc toSqueezyFormat*(f: BundleFormat): OutputFormat =
  ## Maps the carne-side format onto squeezy's OutputFormat.
  case f
  of bfES: fmtES
  of bfCJS: fmtCJS
  of bfIIFE: fmtIIFE
  of bfUMD: fmtUMD
  of bfAMD: fmtAMD
  of bfSystem: fmtSystem

proc isJsExt*(ext: string): bool =
  ## True for extensions squeezy bundles as JavaScript.
  ext.toLowerAscii() in ["js", "jsx", "ts", "tsx", "mjs", "cjs"]

proc writeOutputFile(path, content: string) =
  ## Writes `content` to `path`, creating parent dirs. Raises
  ## BundleError on failure (message is user-facing).
  try:
    let dir = path.parentDir()
    if dir.len > 0 and not dirExists(dir):
      createDir(dir)
    writeFile(path, content)
  except IOError as e:
    raise newException(BundleError, e.msg)
  except OSError as e:
    raise newException(BundleError, e.msg)

proc bundleCommand*(entry, output: string; minify = true; mangle = false;
    sourceMap = false; preserveComments = false; format = bfES;
    moduleName = ""; externals: seq[string] = @[];
    nodePaths: seq[string] = @[]): int =
  ## Bundles `entry` (JS or CSS) via squeezy. Writes to `output`
  ## (+ `.map` sidecar with `--sourcemap`) or stdout. Returns 0 on
  ## success, 1 with a `displayError` otherwise.
  if entry.len == 0 or not fileExists(entry):
    displayError("file not found: " & entry)
    return 1
  let ext = entry.splitFile().ext.toLowerAscii().strip(chars = {'.'})
  if ext != "css" and not isJsExt(ext):
    displayError("unsupported file type: " & entry &
      " (expected .js or .css)")
    return 1
  let doMinify = minify or mangle
  var cfg = BundleConfig(minify: doMinify, mangle: mangle,
    sourceMap: sourceMap, format: toSqueezyFormat(format),
    moduleName: moduleName, preserveComments: preserveComments,
    externals: externals, nodePaths: nodePaths)
  if ext == "css" and format != bfES:
    displayWarning("--format ignored for CSS")
  if mangle and format == bfES and isJsExt(ext):
    displayWarning("--mangle only applies to wrapped formats " &
      "(cjs, iife, umd, amd, system); es output keeps native " &
      "import/export bindings")
  var map = ""
  var code = ""
  if sourceMap and isJsExt(ext) and format == bfES:
    # raw bundle first, then a single minify pass so the map covers
    # the whole bundle instead of per-file fragments
    let rawCfg = BundleConfig(minify: false,
      preserveComments: preserveComments, format: fmtES)
    var raw = ""
    try:
      raw = bundle(entry, rawCfg)
    except CatchableError as e:
      displayError(e.msg)
      return 1
    try:
      let res = minifyWithSourceMap(raw, "js", cfg,
        extractFilename(entry))
      code = res.code
      map = res.sourceMapRaw
    except CatchableError as e:
      displayError(e.msg)
      return 1
  else:
    if sourceMap and isJsExt(ext) and format != bfES:
      displayWarning("--sourcemap only supported with es format, ignoring")
      cfg.sourceMap = false
    if sourceMap and ext == "css":
      displayWarning("--sourcemap not supported for CSS, ignoring")
    try:
      code = bundle(entry, cfg)
    except CatchableError as e:
      displayError(e.msg)
      return 1
  var origLen = code.len
  try:
    origLen = readFile(entry).len
  except IOError:
    discard
  if output.len > 0:
    try:
      writeOutputFile(output, code)
    except BundleError as e:
      displayError(e.msg)
      return 1
    displaySuccess("bundle: " & entry & " -> " & output &
      " (" & $code.len & " bytes, was " & $origLen & " bytes)")
    if map.len > 0:
      try:
        writeOutputFile(output & ".map", map)
      except BundleError as e:
        displayError(e.msg)
        return 1
      displaySuccess("sourcemap: " & output & ".map (" &
        $map.len & " bytes)")
  else:
    if map.len > 0:
      displayWarning("--sourcemap needs --out, ignoring")
    echo code
  0
