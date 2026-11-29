import std/[json, options, os, strutils, tables]
import unittest

import carne
import carne/modules
import carne/pkg/loader
import carne/pkg/pkgman
import carne/pkg/npm

proc freshHome(): string =
  result = getTempDir() / "carne_npm_test"
  if dirExists(result):
    removeDir(result)
  createDir(result)

const fixturePackument = """{
  "name": "leftpad",
  "dist-tags": {"latest": "1.3.0", "beta": "2.0.0-beta.1"},
  "versions": {
    "1.0.0": {"dist": {"tarball": "https://registry.npmjs.org/leftpad/-/leftpad-1.0.0.tgz",
      "integrity": "sha512-AAA=", "shasum": "aaa"}},
    "1.2.0": {"dist": {"tarball": "https://registry.npmjs.org/leftpad/-/leftpad-1.2.0.tgz",
      "integrity": "sha512-BBB=", "shasum": "bbb"}},
    "1.3.0": {"dist": {"tarball": "https://registry.npmjs.org/leftpad/-/leftpad-1.3.0.tgz",
      "integrity": "sha512-CCC=", "shasum": "ccc"}},
    "2.0.0-beta.1": {"dist": {"tarball": "https://registry.npmjs.org/leftpad/-/leftpad-2.0.0-beta.1.tgz",
      "integrity": "sha512-DDD=", "shasum": "ddd"}}
  }
}"""

proc fixturePack(): JsonNode =
  parseJson(fixturePackument)

test "splitNpmSpec parses names and wanteds":
  check splitNpmSpec("react") == NpmSpec(name: "react", wanted: "latest")
  check splitNpmSpec("react@18.3.1") ==
    NpmSpec(name: "react", wanted: "18.3.1")
  check splitNpmSpec("react@^18") == NpmSpec(name: "react", wanted: "^18")
  check splitNpmSpec("@types/node") ==
    NpmSpec(name: "@types/node", wanted: "latest")
  check splitNpmSpec("@types/node@20") ==
    NpmSpec(name: "@types/node", wanted: "20")
  check splitNpmSpec("@scope/pkg@beta") ==
    NpmSpec(name: "@scope/pkg", wanted: "beta")

test "splitNpmSpec rejects git refs and bad shapes":
  expect ValueError:
    discard splitNpmSpec("react#main")
  expect ValueError:
    discard splitNpmSpec("@types/node#v1")
  expect ValueError:
    discard splitNpmSpec("")
  expect ValueError:
    discard splitNpmSpec("react@")
  expect ValueError:
    discard splitNpmSpec("@scope/")
  expect ValueError:
    discard splitNpmSpec("@/name")

test "npmEncodeName escapes scoped slashes":
  check npmEncodeName("react") == "react"
  check npmEncodeName("@types/node") == "@types%2Fnode"
  check npmEncodeName("@scope/some-pkg") == "@scope%2Fsome-pkg"

test "npmRangeSatisfies covers npm forms":
  check npmRangeSatisfies("1.2.3", "^1.0.0")
  check not npmRangeSatisfies("2.0.0", "^1.0.0")
  check npmRangeSatisfies("1.2.3", "~1.2.0")
  check not npmRangeSatisfies("1.3.0", "~1.2.0")
  check npmRangeSatisfies("1.2.5", ">=1.2.0 <1.3.0")
  check not npmRangeSatisfies("1.3.0", ">=1.2.0 <1.3.0")
  check npmRangeSatisfies("1.5.0", "1.x")
  check not npmRangeSatisfies("2.0.0", "1.x")
  check npmRangeSatisfies("2.1.0", ">=1.0")
  check npmRangeSatisfies("1.2.3", "1.2.3 - 1.2.5")
  check not npmRangeSatisfies("1.2.6", "1.2.3 - 1.2.5")
  check npmRangeSatisfies("2.0.0", "^1.0.0 || ^2.0.0")
  check not npmRangeSatisfies("3.0.0", "^1.0.0 || ^2.0.0")
  check npmRangeSatisfies("0.2.5", "^0.2.3")
  check not npmRangeSatisfies("0.3.0", "^0.2.3")
  check npmRangeSatisfies("0.0.3", "^0.0.3")
  check not npmRangeSatisfies("0.0.4", "^0.0.3")
  check npmRangeSatisfies("1.2.3", "v1.2.3")
  check npmRangeSatisfies("1.2.3", "latest")
  check npmRangeSatisfies("1.2.3", "*")

test "npmRangeSatisfies gates prereleases on range opt-in":
  check not npmRangeSatisfies("2.0.0-beta.1", "^2.0.0")
  check npmRangeSatisfies("2.0.0-beta.1", "^2.0.0-beta")
  check npmRangeSatisfies("2.0.0-beta.1", ">=2.0.0-beta.1 <2.0.0")

test "npmRangeSatisfies rejects malformed ranges":
  expect ValueError:
    discard npmRangeSatisfies("1.2.3", ">=foo")
  expect ValueError:
    discard npmRangeSatisfies("1.2.3", "^")

test "pickNpmVersion resolves tags exacts and ranges":
  let pack = fixturePack()
  check pickNpmVersion("leftpad", "latest", pack).version == "1.3.0"
  check pickNpmVersion("leftpad", "beta", pack).version == "2.0.0-beta.1"
  check pickNpmVersion("leftpad", "1.2.0", pack).version == "1.2.0"
  check pickNpmVersion("leftpad", "v1.2.0", pack).version == "1.2.0"
  check pickNpmVersion("leftpad", "^1", pack).version == "1.3.0"
  check pickNpmVersion("leftpad", ">=1.2.0 <1.3.0", pack).version == "1.2.0"
  check pickNpmVersion("leftpad", "1.x", pack).version == "1.3.0"
  check pickNpmVersion("leftpad", "^1 || ^2", pack).version == "1.3.0"
  check pickNpmVersion("leftpad", "2.0.0-beta.1", pack).version ==
    "2.0.0-beta.1"
  check pickNpmVersion("leftpad", ">=2.0.0-beta <2.0.0", pack).version ==
    "2.0.0-beta.1"
  let pick = pickNpmVersion("leftpad", "latest", pack)
  check pick.tarball ==
    "https://registry.npmjs.org/leftpad/-/leftpad-1.3.0.tgz"
  check pick.integrity == "sha512-CCC="

test "pickNpmVersion errors on unknown tags and empty matches":
  let pack = fixturePack()
  expect ValueError:
    discard pickNpmVersion("leftpad", "canary", pack)
  expect ValueError:
    discard pickNpmVersion("leftpad", "^2", pack)
  expect ValueError:
    discard pickNpmVersion("leftpad", ">=99", pack)

test "manifest accepts scoped names":
  let m = parsePackageManifest(
    """{"name": "@scope/pkg", "version": "1.0.0"}""", "package.json")
  check m.name == "@scope/pkg"
  expect PackageManifestError:
    discard parsePackageManifest(
      """{"name": "@scope", "version": "1.0.0"}""", "package.json")
  expect PackageManifestError:
    discard parsePackageManifest(
      """{"name": "@scope/a/b", "version": "1.0.0"}""", "package.json")
  expect PackageManifestError:
    discard parsePackageManifest(
      """{"name": "@Scope/pkg", "version": "1.0.0"}""", "package.json")

proc constraintOf(spec: string): string =
  let m = parsePackageManifest("{\"name\": \"a\", \"version\": \"1.0.0\"," &
    " \"dependencies\": {\"d\": \"" & spec & "\"}}", "package.json")
  for dep in m.dependencies:
    if dep.name == "d":
      return $dep.constraint
  raise newException(ValueError, "dep missing")

test "manifest maps npm-only ranges to any":
  check constraintOf(">=1.2.0 <2.0.0") == "*"
  check constraintOf("^1.0.0 || ^2.0.0") == "*"
  check constraintOf("1.2.3 - 2.0.0") == "*"
  check constraintOf("beta") == "*"
  check constraintOf("https://example.com/w-1.0.0.tgz") == "*"
  check constraintOf("1.x") == ">= 1.0.0"
  check constraintOf("^1.0.0") == "^ 1.0.0"

test "manifest still rejects local specs and typos":
  expect PackageManifestError:
    discard constraintOf("file:../x")
  expect PackageManifestError:
    discard constraintOf("foo bar?!")
  expect PackageManifestError:
    discard constraintOf("Beta")

test "--npm rejects --url":
  let home = freshHome()
  defer: removeDir(home)
  let cfg = newCarnePkgConfig(rootPath = home)
  expect ValueError:
    discard cfg.pkgInstall("foo", url = "https://example.com/x.git",
      npm = true)

test "resolvePkgImport handles scoped names":
  let home = freshHome()
  defer: removeDir(home)
  let cfg = newCarnePkgConfig(rootPath = home)
  let dir = home / "packages" / "@types" / "node" / "20.0.0"
  createDir(dir)
  writeFile(dir / "package.json",
    """{"name": "@types/node", "version": "20.0.0", "main": "index.js"}""")
  writeFile(dir / "index.js", "module.exports = 42;\n")
  createDir(dir / "lib")
  writeFile(dir / "lib" / "x.js", "module.exports = 1;\n")
  cfg.recordInstall("@types/node", "20.0.0", @[], root = true,
    installPath = dir)
  check cfg.resolvePkgImport("pkg/@types/node").get() == dir / "index.js"
  check cfg.resolvePkgImport("pkg/@types/node/lib/x").get() ==
    dir / "lib" / "x.js"
  check cfg.resolvePkgImport("pkg/@types").isNone
  check cfg.resolvePkgImport("pkg/@types/node/../evil").isNone
  check cfg.resolvePkgImport("pkg/@").isNone

test "npm live install with transitive deps (CARNE_NPM_LIVE=1)":
  if getEnv("CARNE_NPM_LIVE") != "1":
    skip()
  let home = freshHome()
  defer: removeDir(home)
  let cfg = newCarnePkgConfig(rootPath = home)
  check cfg.pkgInstall("is-odd@3.0.1", npm = true)
  let resolved = cfg.resolvePkgImport("pkg/is-odd")
  check resolved.isSome
  check fileExists(resolved.get())
  # Transitive dep (is-number) came along.
  check cfg.resolvePkgImport("pkg/is-number").isSome

proc installFixture(cfg: DatpkgrConfig, name, version, main, code: string,
    extra: seq[tuple[path, code: string]] = @[]) =
  ## Direct store fixture (no network): files + installed record.
  let dir = cfg.pkgsPath() / name / version
  createDir(dir)
  writeFile(dir / "package.json",
    "{\"name\": \"" & name & "\", \"version\": \"" & version &
    "\", \"main\": \"" & main & "\"}")
  writeFile(dir / main, code)
  for e in extra:
    createDir((dir / e.path).parentDir())
    writeFile(dir / e.path, e.code)
  cfg.recordInstall(name, version, @[], root = true, installPath = dir)

proc setupCompatFixtures(home: string): DatpkgrConfig =
  result = newCarnePkgConfig(rootPath = home)
  result.installFixture("baredep", "1.0.0", "index.js",
    "module.exports = { tag: () => \"dep-1\" };\n",
    @[(path: "extra.js", code: "module.exports = { tag: () => \"extra\" };\n")])
  result.installFixture("bareapp", "2.0.0", "index.js",
    "const d = require(\"baredep\");\n" &
    "module.exports = { who: () => \"app+\" + d.tag() };\n")
  result.installFixture("@compat/scope", "0.4.0", "index.js",
    "module.exports = { tag: () => \"scoped\" };\n")
  result.installFixture("barever", "1.0.0", "index.js",
    "module.exports = { tag: () => \"v1\" };\n")
  result.installFixture("barever", "2.0.0", "index.js",
    "module.exports = { tag: () => \"v2\" };\n")
  initPkgLoader(result)

test "bare require without compat throws unknown module":
  let home = freshHome()
  defer: removeDir(home)
  discard setupCompatFixtures(home)
  compatNpm = false
  expect CarneError:
    discard runCode("require('baredep')")

test "pkg require handles scoped names":
  let home = freshHome()
  defer: removeDir(home)
  discard setupCompatFixtures(home)
  compatNpm = false
  check runCode("require('pkg/@compat/scope').tag()") == "scoped"

test "compat resolves bare requires like pkg requires":
  let home = freshHome()
  defer: removeDir(home)
  discard setupCompatFixtures(home)
  compatNpm = true
  try:
    check runCode("require('baredep').tag()") == "dep-1"
    check runCode("require('baredep/extra').tag()") == "extra"
    check runCode("require('@compat/scope').tag()") == "scoped"
    check runCode("require('barever@1.0.0').tag()") == "v1"
    check runCode("require('barever').tag()") == "v2"
    # A package's own bare require (the is-odd/is-number shape).
    check runCode("require('pkg/bareapp').who()") == "app+dep-1"
    check runCode("require('bareapp').who()") == "app+dep-1"
    # Both spellings share one instance.
    check runCode("require('baredep') === require('pkg/baredep')") == "true"
  finally:
    compatNpm = false

test "compat still rejects builtins unknown and escapes":
  let home = freshHome()
  defer: removeDir(home)
  discard setupCompatFixtures(home)
  compatNpm = true
  try:
    expect CarneError:
      discard runCode("require('node:fs')")
    expect CarneError:
      discard runCode("require('nope-not-installed')")
    expect CarneError:
      discard runCode("require('https://example.com/x.js')")
    expect CarneError:
      discard runCode("require('baredep/../evil')")
  finally:
    compatNpm = false
