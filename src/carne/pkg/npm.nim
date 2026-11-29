# Carne npm registry support: `carne pkg install <spec> --npm`.
#
# Resolves against https://registry.npmjs.org instead of the carne
# packages registry. Packuments (the per-package metadata documents) are
# fetched as plain JSON over curl and walked with openparser/json; each
# resolved version installs from its `dist.tarball` archive, verified
# against `dist.integrity` (or the legacy `dist.shasum`).
#
# Version specs mirror npm: exact versions (`react@18.3.1`), dist-tags
# (`react@beta`, default `latest`), semver ranges (`^18`, `~18.2`,
# `>=18 <19`, `18.x`, `1.2.3 - 2.0.0`, `^18 || ^19`). Prereleases only
# match ranges when the range itself names one (npm behavior, approximated:
# any `-` in the range text opts prereleases in); exact versions and tags
# always resolve, including prereleases.
#
# Records land in the same `installed` table and `packages/<name>/<ver>`
# layout as registry installs (scoped names nest: `packages/@scope/name`),
# so `pkg list`, `pkg remove`, `pkg prune` and `require("pkg/<name>")`
# keep working, and `pkg/<name>` resolves to the newest installed version.
# Two deliberate v1 limits: parallel installed versions are kept side by
# side with newest-wins resolution (no nested `node_modules`), and npm
# lifecycle scripts never execute.
#
# Dependency closure: `dependencies` install recursively,
# `optionalDependencies` install best-effort (a failure warns and the
# install continues), `peerDependencies` are reported, never installed
# (npm semantics), `devDependencies` are skipped. `npm:alias@range` deps
# install under the alias key. Tarball-URL deps (`https://.../x.tgz`)
# download directly; git/`file:`/workspace specs fail with a clear error.

import std/[base64, options, os, osproc, sequtils, sets, strutils, tables]
import pkg/openparser/json
import pkg/semver
import pkg/datpkgr/[config, install, operations, store, types]
import pkg/nimcypher/hash

const npmRegistryUrl* = "https://registry.npmjs.org"
  ## npm registry base URL for packument and tarball downloads.

const npmSentinelFile = ".carne-npm"
  ## Marker written into every npm-installed version dir: the original
  ## `name@wanted` spec, so `pkg update --npm` re-resolves the same spec
  ## (ranges move forward, pins stay) and update-all can tell
  ## npm-managed installs apart from registry ones.

type
  NpmSpec* = object
    ## A parsed `--npm` install spec: `name[@wanted]`.
    name*: string
    wanted*: string

  NpmPick* = object
    ## One resolved registry version: where to fetch it and what to check.
    version*: string
    tarball*: string
    integrity*: string
    shasum*: string

  NpmSession* = object
    ## Per top-level command state: memoized packuments, the ancestor
    ## stack for cycle cuts, and what this run installed or reused.
    packuments*: Table[string, JsonNode]
    stack*: seq[string]
    done*: Table[string, seq[string]]
    labels*: seq[string]
    fresh*: int
    multiWarned*: HashSet[string]
    tmpCounter*: int

proc newNpmSession*(): NpmSession =
  NpmSession(packuments: initTable[string, JsonNode](),
    done: initTable[string, seq[string]](),
    multiWarned: initHashSet[string]())

proc splitNpmSpec*(spec: string): NpmSpec =
  ## Split `name[@wanted]` where the name may be scoped (`@scope/name`).
  ## `wanted` defaults to `latest`. `#ref` suffixes are git-flow syntax
  ## and rejected; use `name@version` instead.
  let s = spec.strip()
  if s.len == 0:
    raise newException(ValueError, "npm: empty package spec")
  if '#' in s:
    raise newException(ValueError, "npm: '" & spec &
      "' uses a #ref suffix (git installs); use name@version with --npm")
  var name, wanted: string
  if s.startsWith("@"):
    let slash = s.find('/')
    if slash <= 1 or slash == s.high:
      raise newException(ValueError,
        "npm: bad scoped package spec '" & spec & "'")
    let at = s.find('@', slash + 1)
    if at < 0:
      name = s
      wanted = "latest"
    else:
      name = s[0 ..< at]
      wanted = s[at + 1 .. ^1]
  else:
    let at = s.find('@')
    if at < 0:
      name = s
      wanted = "latest"
    else:
      name = s[0 ..< at]
      wanted = s[at + 1 .. ^1]
  if name.len == 0 or name == "@":
    raise newException(ValueError, "npm: bad package spec '" & spec & "'")
  if wanted.len == 0:
    raise newException(ValueError, "npm: empty version in '" & spec & "'")
  if ' ' in name or '#' in name:
    raise newException(ValueError, "npm: bad package name '" & name & "'")
  NpmSpec(name: name, wanted: wanted)

proc pctEncode(s: string): string =
  ## Percent-encode a registry path segment (unreserved set passes through).
  for c in s:
    if c in {'A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~'}:
      result.add(c)
    else:
      result.add('%' & toHex(c.ord, 2))

proc npmEncodeName*(name: string): string =
  ## Packument path segment: scoped `@scope/name` becomes
  ## `@scope%2Fname`, like the JS `name.replace("/", "%2F")` idiom.
  if name.startsWith("@"):
    let slash = name.find('/')
    if slash < 0:
      return pctEncode(name)
    return "@" & pctEncode(name[1 ..< slash]) & "%2F" &
      pctEncode(name[slash + 1 .. ^1])
  pctEncode(name)

proc npmPackument*(cfg: DatpkgrConfig, session: var NpmSession,
    name: string): JsonNode =
  ## Fetch (memoized per session) the full packument for `name`.
  ## Raises IOError on network failure, "not found" on registry 404.
  if session.packuments.hasKey(name):
    return session.packuments[name]
  let url = npmRegistryUrl & "/" & npmEncodeName(name)
  let tmp = getTempDir() / ("carne-npm-packument-" &
    $getCurrentProcessId() & ".json")
  let (output, code) = execCmdEx("curl -fsSL --connect-timeout 15 -o " &
    quoteShell(tmp) & " " & quoteShell(url))
  if code != 0:
    try: removeFile(tmp)
    except CatchableError: discard
    if "404" in output:
      raise newException(IOError,
        "npm: package not found in npm registry: '" & name & "'")
    raise newException(IOError,
      "npm: failed to fetch packument for '" & name & "': " &
      output.strip())
  try:
    result = fromJson(readFile(tmp))
  except CatchableError as e:
    raise newException(IOError,
      "npm: invalid packument JSON for '" & name & "': " & e.msg)
  finally:
    try: removeFile(tmp)
    except CatchableError: discard
  session.packuments[name] = result

# ----------------------------------------------------------------------
# npm range matching (own matcher: datpkgr constraints are single-sided)
# ----------------------------------------------------------------------

type NpmBound = tuple[ver: Version, inclusive: bool]

proc parsePartial(core: string): tuple[nums: array[3, int], wild: int,
    pre: string] =
  ## Split `1`, `1.2`, `1.2.3`, `1.x`, `1.2.*` (optional `v` prefix,
  ## optional `-prerelease`) into zeroed numbers plus a trailing wildcard
  ## count (0 = full, 3 = `*`). Raises ValueError on malformed input.
  var c = core.strip()
  if c.startsWith("v") or c.startsWith("V"):
    c = c[1 .. ^1]
  result.pre = ""
  let dash = c.find('-')
  if dash == 0:
    raise newException(ValueError, "bad version '" & core & "'")
  if dash > 0:
    result.pre = c[dash + 1 .. ^1]
    if result.pre.len == 0:
      raise newException(ValueError, "bad version '" & core & "'")
    c = c[0 ..< dash]
  let parts = c.split('.')
  if parts.len == 0 or parts.len > 3:
    raise newException(ValueError, "bad version '" & core & "'")
  var nums = [0, 0, 0]
  var wildStart = 3
  for i in 0 ..< 3:
    if i >= parts.len:
      if wildStart == 3:
        wildStart = i
      continue
    let p = parts[i].strip().toLowerAscii()
    if p in ["x", "*"]:
      if wildStart == 3:
        wildStart = i
      continue
    if wildStart != 3 or p.len == 0:
      raise newException(ValueError, "bad version '" & core & "'")
    for ch in p:
      if ch notin {'0'..'9'}:
        raise newException(ValueError, "bad version '" & core & "'")
    try:
      nums[i] = parseInt(p)
    except ValueError:
      raise newException(ValueError, "bad version '" & core & "'")
  result.nums = nums
  result.wild = 3 - wildStart

proc upperExclusive(nums: array[3, int], wild: int): Version =
  ## Exclusive upper bound for a partial: `1.2` -> `<1.3.0`, `1` -> `<2.0.0`.
  if wild >= 2:
    newVersion(nums[0] + 1, 0, 0)
  else:
    newVersion(nums[0], nums[1] + 1, 0)

proc caretUpper(nums: array[3, int], wild: int): Version =
  ## Exclusive upper bound for `^`: `^1.2.3` -> `<2.0.0`,
  ## `^0.2.3` -> `<0.3.0`, `^0.0.3` -> `<0.0.4`, `^1` -> `<2.0.0`,
  ## `^0.x` -> `<1.0.0`, `^0.0` -> `<0.1.0`.
  if wild == 2:
    if nums[0] > 0:
      return newVersion(nums[0] + 1, 0, 0)
    return newVersion(1, 0, 0)
  if wild == 1:
    if nums[0] > 0:
      return newVersion(nums[0] + 1, 0, 0)
    if nums[1] > 0:
      return newVersion(0, nums[1] + 1, 0)
    return newVersion(0, 1, 0)
  if nums[0] > 0:
    return newVersion(nums[0] + 1, 0, 0)
  if nums[1] > 0:
    return newVersion(0, nums[1] + 1, 0)
  newVersion(0, 0, nums[2] + 1)

proc tildeUpper(nums: array[3, int], wild: int): Version =
  ## Exclusive upper bound for `~`: `~1.2.3`/`~1.2` -> `<1.3.0`,
  ## `~1` -> `<2.0.0`.
  if wild == 2:
    newVersion(nums[0] + 1, 0, 0)
  else:
    newVersion(nums[0], nums[1] + 1, 0)

proc comparatorBounds(op, core: string): tuple[low, high: Option[NpmBound]] =
  ## One comparator (`op` + partial version) as an optional lower and
  ## upper bound. Raises ValueError on malformed versions — including an
  ## operator with nothing after it (`^`, `>=`).
  if core.strip() == "" or core.strip() == "*":
    if op.len > 0:
      raise newException(ValueError, "bad comparator '" & op & core & "'")
    return (none(NpmBound), none(NpmBound))
  let (nums, wild, pre) = parsePartial(core)
  let base = newVersion(nums[0], nums[1], nums[2])
  let exactPre =
    if pre.len > 0: newVersion(nums[0], nums[1], nums[2], pre)
    else: base
  case op
  of "", "=", "==":
    if wild == 0:
      return (some((exactPre, true)), some((exactPre, true)))
    return (some((base, true)), some((upperExclusive(nums, wild), false)))
  of ">=":
    return (some((exactPre, true)), none(NpmBound))
  of ">":
    if wild > 0:
      return (some((upperExclusive(nums, wild), true)), none(NpmBound))
    return (some((exactPre, false)), none(NpmBound))
  of "<=":
    if wild > 0:
      return (none(NpmBound), some((upperExclusive(nums, wild), false)))
    return (none(NpmBound), some((exactPre, true)))
  of "<":
    if wild > 0:
      return (none(NpmBound), some((base, false)))
    return (none(NpmBound), some((exactPre, false)))
  of "^":
    return (some((exactPre, true)), some((caretUpper(nums, wild), false)))
  of "~", "~>":
    return (some((exactPre, true)), some((tildeUpper(nums, wild), false)))
  else:
    raise newException(ValueError, "bad operator '" & op & "'")

proc splitComparator(tok: string): tuple[op, core: string] =
  var t = tok.strip()
  for op in ["<=", ">=", "==", "~>"]:
    if t.startsWith(op):
      return (op, t[op.len .. ^1].strip())
  if t.len > 0 and t[0] in {'<', '>', '=', '~', '^'}:
    return ($t[0], t[1 .. ^1].strip())
  ("", t)

proc maxLower(a, b: Option[NpmBound]): Option[NpmBound] =
  if a.isNone: return b
  if b.isNone: return a
  let c = cmp(a.get().ver, b.get().ver)
  if c > 0: return a
  if c < 0: return b
  if a.get().inclusive and b.get().inclusive: return a
  if not a.get().inclusive: return a
  b

proc minUpper(a, b: Option[NpmBound]): Option[NpmBound] =
  if a.isNone: return b
  if b.isNone: return a
  let c = cmp(a.get().ver, b.get().ver)
  if c < 0: return a
  if c > 0: return b
  if a.get().inclusive and b.get().inclusive: return a
  if not a.get().inclusive: return a
  b

proc branchSatisfies(ver: Version, branch: string): bool =
  ## One `||` branch: comparators split on whitespace (AND), plus the
  ## `A - B` hyphen form.
  let b = branch.strip()
  if b.len == 0 or b == "*" or b.toLowerAscii() == "latest":
    return true
  var low: Option[NpmBound] = none(NpmBound)
  var high: Option[NpmBound] = none(NpmBound)
  if " - " in b:
    let pos = b.find(" - ")
    let (lnums, lwild, lpre) = parsePartial(b[0 ..< pos])
    let (hnums, hwild, hpre) = parsePartial(b[pos + 3 .. ^1])
    let _ = lwild
    low = some((newVersion(lnums[0], lnums[1], lnums[2], lpre), true))
    if hwild > 0:
      high = some((upperExclusive(hnums, hwild), false))
    else:
      let hv = newVersion(hnums[0], hnums[1], hnums[2], hpre)
      high = some((hv, true))
  else:
    for tok in b.splitWhitespace():
      let (op, core) = splitComparator(tok)
      let (l, h) = comparatorBounds(op, core)
      low = maxLower(low, l)
      high = minUpper(high, h)
  if low.isSome:
    let c = cmp(ver, low.get().ver)
    if c < 0 or (c == 0 and not low.get().inclusive):
      return false
  if high.isSome:
    let c = cmp(ver, high.get().ver)
    if c > 0 or (c == 0 and not high.get().inclusive):
      return false
  true

proc isTagWord(s: string): bool =
  ## Lone dist-tag shape (`beta`, `next`): lowercase word, not a version.
  let t = s.strip()
  if t.len == 0 or t[0] notin {'a'..'z'}:
    return false
  for c in t:
    if c notin {'a'..'z', '0'..'9', '.', '_', '-'}:
      return false
  try:
    discard parseVersion(if t.startsWith("v"): t else: t)
    # Version-parseable words are versions, not tags — except partials
    # like `1.2`, which are ranges, not tags either.
    return false
  except CatchableError:
    discard
  # Rule out range operators: those are ranges (handled by the matcher),
  # not tags.
  for c in ['<', '>', '=', '~', '^', '|', ' ', '*', '/']:
    if c in t:
      return false
  true

proc npmRangeSatisfies*(versionStr, rangeStr: string): bool =
  ## True when `versionStr` satisfies the npm range `rangeStr`.
  ## Prereleases match only when the range text names one (`-` present);
  ## exact versions and lone tags are not ranges (caller resolves those
  ## first) and return false here. Raises ValueError on malformed ranges.
  let r = rangeStr.strip()
  if r.len == 0 or r == "*" or r.toLowerAscii() == "latest":
    return true
  let ver =
    try: parseVersion(versionStr)
    except CatchableError as e:
      raise newException(ValueError,
        "npm: bad version '" & versionStr & "': " & e.msg)
  if ver.build.len > 0 and '-' notin r:
    return false
  if ' ' notin r and "||" notin r and " - " notin r and isTagWord(r):
    return false
  for branch in r.split("||"):
    if branchSatisfies(ver, branch):
      return true
  false

proc pickNpmVersion*(name, wanted: string, pack: JsonNode): NpmPick =
  ## Resolve `wanted` (exact, dist-tag, or range) against a packument.
  ## Returns the winning version plus its `dist` download data.
  if pack.kind != JObject or not pack.hasKey("versions") or
      pack["versions"].kind != JObject:
    raise newException(ValueError,
      "npm: '" & name & "' has no published versions")
  let versions = pack["versions"]
  var tags = initTable[string, string]()
  if pack.hasKey("dist-tags") and pack["dist-tags"].kind == JObject:
    for k, v in pack["dist-tags"].pairs:
      if v.kind == JString:
        tags[k] = v.getStr()
  var verStr = ""
  if tags.hasKey(wanted):
    verStr = tags[wanted]
  elif versions.hasKey(wanted):
    verStr = wanted
  elif wanted.startsWith("v") and versions.hasKey(wanted[1 .. ^1]):
    verStr = wanted[1 .. ^1]
  else:
    if isTagWord(wanted):
      raise newException(ValueError, "npm: '" & name & "' has no dist-tag '" &
        wanted & "' (available: " & toSeq(tags.keys).join(", ") & ")")
    var best: Version
    var haveBest = false
    for v in versions.keys:
      var vv: Version
      try:
        vv = parseVersion(v)
      except CatchableError:
        continue
      let ok =
        try: npmRangeSatisfies(v, wanted)
        except ValueError as e: raise e
        except CatchableError as e:
          raise newException(ValueError, "npm: bad range '" & wanted &
            "' for '" & name & "': " & e.msg)
      if not ok:
        continue
      if not haveBest or cmp(vv, best) > 0:
        best = vv
        haveBest = true
    if not haveBest:
      raise newException(ValueError, "npm: no version of '" & name &
        "' satisfies '" & wanted & "'")
    verStr = $best
  if not versions.hasKey(verStr):
    raise newException(ValueError, "npm: '" & name & "' has no version '" &
      verStr & "'")
  let entry = versions[verStr]
  if entry.kind != JObject or not entry.hasKey("dist") or
      entry["dist"].kind != JObject:
    raise newException(ValueError, "npm: '" & name & "@" & verStr &
      "' has no downloadable dist")
  let dist = entry["dist"]
  if not dist.hasKey("tarball") or dist["tarball"].kind != JString or
      dist["tarball"].getStr().len == 0:
    raise newException(ValueError, "npm: '" & name & "@" & verStr &
      "' has no dist.tarball")
  var integrity, shasum = ""
  if dist.hasKey("integrity") and dist["integrity"].kind == JString:
    integrity = dist["integrity"].getStr()
  if dist.hasKey("shasum") and dist["shasum"].kind == JString:
    shasum = dist["shasum"].getStr()
  NpmPick(version: verStr, tarball: dist["tarball"].getStr(),
    integrity: integrity, shasum: shasum)

# ----------------------------------------------------------------------
# download, verify, install
# ----------------------------------------------------------------------

proc digestRaw(d: openArray[uint8]): string =
  result = newString(d.len)
  for i, b in d:
    result[i] = chr(b)

proc verifyDist(data, integrity, shasum, label: string) =
  ## Check tarball bytes against `integrity` (`algo-base64`, npm style),
  ## falling back to the legacy hex `shasum`. Refuses unverified payloads.
  if integrity.len > 0:
    let dash = integrity.find('-')
    if dash <= 0:
      raise newException(IOError,
        "npm: bad integrity data for '" & label & "'")
    let algo = integrity[0 ..< dash].toLowerAscii()
    let wantB64 = integrity[dash + 1 .. ^1].strip()
    var raw = ""
    case algo
    of "sha512": raw = digestRaw(sha512(data))
    of "sha384": raw = digestRaw(sha384(data))
    of "sha256": raw = digestRaw(sha256(data))
    of "sha1": raw = digestRaw(sha1(data))
    else:
      raise newException(IOError, "npm: unsupported integrity algorithm '" &
        algo & "' for '" & label & "'")
    if encode(raw) != wantB64:
      raise newException(IOError,
        "npm: integrity mismatch for '" & label & "' (tarball changed?)")
    return
  if shasum.len > 0:
    if sha1Hex(data).toLowerAscii() != shasum.strip().toLowerAscii():
      raise newException(IOError,
        "npm: shasum mismatch for '" & label & "' (tarball changed?)")
    return
  raise newException(IOError,
    "npm: no integrity data for '" & label & "', refusing unverified download")

proc curlDownload(url, dest: string) =
  let (output, code) = execCmdEx("curl -fsSL --connect-timeout 30 -o " &
    quoteShell(dest) & " " & quoteShell(url))
  if code != 0:
    raise newException(IOError,
      "npm: download failed for '" & url & "': " & output.strip())

proc verDirFor(cfg: DatpkgrConfig, name, version: string): string =
  cfg.pkgsPath() / name / version

proc isInstalledOnDisk(cfg: DatpkgrConfig, name, version: string): bool =
  for rec in cfg.installedRecords(name):
    if rec.version == version and dirExists(verDirFor(cfg, name, version)):
      return true
  false

proc copyTree(srcDir, destDir: string) =
  ## Flat copy of an unpacked package tree (npm tarballs carry exactly
  ## the published files, so no srcDir/installDirs mapping applies).
  createDir(destDir)
  for entry in walkDir(srcDir):
    let target = destDir / entry.path.extractFilename()
    if dirExists(entry.path):
      if dirExists(target):
        removeDir(target)
      copyDir(entry.path, target)
    else:
      copyFile(entry.path, target)

proc installUnpacked(cfg: DatpkgrConfig, session: var NpmSession,
    unpackDir, installAs, realName, wanted, label: string,
    isRoot: bool): string =
  ## Move an unpacked `package/` tree into cache + version dir, validate
  ## the manifest, record the install. Returns the version. Shared by the
  ## registry path (name known up front) and raw tarball deps (version
  ## read from the manifest).
  let pkgDir = unpackDir / "package"
  if not dirExists(pkgDir) or not fileExists(pkgDir / "package.json"):
    raise newException(IOError,
      "npm: '" & label & "' unpacked without a package.json")
  let content = readFile(pkgDir / "package.json")
  let m =
    try: cfg.parseManifest(content, pkgDir / "package.json")
    except CatchableError as e:
      raise newException(IOError, "npm: '" & label &
        "' has an invalid package.json: " & e.msg)
  if m.name != realName:
    raise newException(IOError, "npm: '" & label & "' tarball carries " &
      "package '" & m.name & "', expected '" & realName & "'")
  let version = m.version
  if isInstalledOnDisk(cfg, installAs, version):
    if isRoot:
      cfg.markInstalledRoot(installAs, version)
    if installAs notin session.done:
      session.done[installAs] = @[]
    if version notin session.done[installAs]:
      session.done[installAs].add(version)
    session.labels.add(installAs & "@" & version)
    cfg.logInfo("Using cached " & installAs & "@" & version)
    return version
  let cacheDir = cfg.pkgsCachePath() / installAs
  try:
    if dirExists(cacheDir):
      removeDir(cacheDir)
  except CatchableError as e:
    raise newException(IOError,
      "npm: cannot clear cache for '" & installAs & "': " & e.msg)
  try:
    copyTree(pkgDir, cacheDir)
  except CatchableError as e:
    raise newException(IOError,
      "npm: cannot stage '" & installAs & "': " & e.msg)
  let verDir = verDirFor(cfg, installAs, version)
  try:
    if dirExists(verDir):
      removeDir(verDir)
    copyTree(cacheDir, verDir)
  except CatchableError as e:
    raise newException(IOError,
      "npm: cannot install '" & installAs & "@" & version & "': " & e.msg)
  var sentinel = newJObject()
  sentinel["name"] = %installAs
  sentinel["spec"] = %(installAs & "@" & wanted)
  sentinel["version"] = %version
  try:
    writeFile(verDir / npmSentinelFile, $sentinel)
  except CatchableError as e:
    raise newException(IOError,
      "npm: cannot mark '" & installAs & "@" & version & "': " & e.msg)
  session.labels.add(installAs & "@" & version)
  cfg.logInfo("  " & installAs & "@" & version)
  version

proc rawDeps(pkgJson: JsonNode, field: string): seq[tuple[name, spec: string]] =
  ## Raw `dependencies`-style pairs with original spec strings (tags and
  ## ranges preserved, unlike the solver-oriented Manifest view).
  if pkgJson.kind != JObject or not pkgJson.hasKey(field):
    return @[]
  let group = pkgJson[field]
  if group.kind != JObject:
    raise newException(IOError,
      "npm: package.json \"" & field & "\" must be an object")
  for n, v in group.pairs:
    if v.kind != JString:
      raise newException(IOError,
        "npm: spec for \"" & n & "\" in \"" & field & "\" must be a string")
    result.add((n, v.getStr()))

proc unsupportedDep(dep, spec, why: string): ref IOError =
  newException(IOError, "npm: dependency '" & dep & "' (" & spec &
    ") is not supported with --npm: " & why)

proc installFromTarball(cfg: DatpkgrConfig, session: var NpmSession,
    installAs, url, integrity, shasum, wanted: string,
    isRoot: bool): string

proc installDep(cfg: DatpkgrConfig, session: var NpmSession, parent, dep,
    spec: string, isRoot: bool): string

proc installFromRegistry(cfg: DatpkgrConfig, session: var NpmSession,
    installAs, realName, wanted: string, isRoot: bool): string =
  ## Resolve `wanted` via the packument, install, recurse into deps.
  ## Returns the installed version.
  let pack = cfg.npmPackument(session, realName)
  let pick =
    try: pickNpmVersion(realName, wanted, pack)
    except ValueError as e: raise e
    except CatchableError as e:
      raise newException(IOError,
        "npm: cannot resolve '" & realName & "@" & wanted & "': " & e.msg)
  if session.done.hasKey(installAs) and pick.version in session.done[installAs]:
    return pick.version
  if session.done.hasKey(installAs) and session.done[installAs].len > 0 and
      session.done[installAs][^1] != pick.version and
      installAs notin session.multiWarned:
    session.multiWarned.incl(installAs)
    cfg.logWarn("multiple versions of '" & installAs & "' installed (" &
      session.done.getOrDefault(installAs).join(", ") & ", " &
      pick.version & "): `pkg/" & installAs & "` resolves to the newest")
  if isInstalledOnDisk(cfg, installAs, pick.version):
    if isRoot:
      cfg.markInstalledRoot(installAs, pick.version)
    if installAs notin session.done:
      session.done[installAs] = @[]
    if pick.version notin session.done[installAs]:
      session.done[installAs].add(pick.version)
    session.labels.add(installAs & "@" & pick.version)
    cfg.logInfo("Using cached " & installAs & "@" & pick.version)
    return pick.version
  if realName in session.stack:
    cfg.logWarn("circular npm dependency on '" & realName & "', skipping")
    return pick.version
  session.stack.add(realName)
  try:
    inc session.tmpCounter
    let tmpBase = getTempDir() / ("carne-npm-" & $getCurrentProcessId() &
      "-" & $session.tmpCounter)
    let tgz = tmpBase / "pkg.tgz"
    let unpack = tmpBase / "unpack"
    try:
      createDir(unpack)
      curlDownload(pick.tarball, tgz)
      verifyDist(readFile(tgz), pick.integrity, pick.shasum,
        realName & "@" & pick.version)
      let (_, code) = execCmdEx("tar xzf " & quoteShell(tgz) &
        " -C " & quoteShell(unpack))
      if code != 0:
        raise newException(IOError, "npm: cannot unpack '" & realName &
          "@" & pick.version & "'")
      let version = cfg.installUnpacked(session, unpack, installAs, realName, wanted,
        realName & "@" & pick.version, isRoot)
      if installAs notin session.done:
        session.done[installAs] = @[]
      if version notin session.done[installAs]:
        session.done[installAs].add(version)
      inc session.fresh
      # Recurse with the raw manifest: original spec strings (tags,
      # ranges, aliases) survive here, unlike the solver-oriented view.
      let pkgJson = fromJson(readFile(
        cfg.pkgsCachePath() / installAs / "package.json"))
      var recorded: seq[DepEntry] = @[]
      for (dep, spec) in rawDeps(pkgJson, "dependencies"):
        recorded.add((dep, cfg.installDep(session, installAs, dep,
          spec.strip(), false)))
      for (dep, spec) in rawDeps(pkgJson, "optionalDependencies"):
        try:
          let v = cfg.installDep(session, installAs, dep, spec.strip(),
            false)
          if v.len > 0:
            recorded.add((dep, v))
        except CatchableError as e:
          cfg.logWarn("optional dependency '" & dep & "' of '" & installAs &
            "' failed: " & e.msg & " (continuing)")
      if pkgJson.kind == JObject and pkgJson.hasKey("peerDependencies") and
          pkgJson["peerDependencies"].kind == JObject and
          pkgJson["peerDependencies"].len > 0:
        var peers: seq[string] = @[]
        for n, _ in pkgJson["peerDependencies"].pairs:
          peers.add(n)
        if peers.len > 0:
          cfg.logInfo("skipping peer dependencies of '" & installAs &
            "' (not auto-installed): " & peers.join(", "))
      cfg.recordInstall(installAs, version, recorded, root = isRoot,
        installPath = verDirFor(cfg, installAs, version))
      return version
    finally:
      try: removeDir(tmpBase)
      except CatchableError: discard
  finally:
    discard session.stack.pop()

proc installDep(cfg: DatpkgrConfig, session: var NpmSession, parent, dep,
    spec: string, isRoot: bool): string =
  ## Install one dependency edge; returns the installed version ("" when
  ## a circular edge was skipped). Raises on unsupported or failed specs.
  let s = spec.strip()
  if s.len == 0 or s == "*" or s == "latest":
    return cfg.installFromRegistry(session, dep, dep, "latest", isRoot)
  if s.startsWith("npm:"):
    let inner = s["npm:".len .. ^1]
    let at = inner.rfind('@')
    var realName, range: string
    if at <= 0:
      realName = inner
      range = "latest"
    else:
      realName = inner[0 ..< at]
      range = inner[at + 1 .. ^1].strip()
      if range.len == 0:
        range = "latest"
    if realName.len == 0:
      raise unsupportedDep(dep, spec, "bad npm: alias")
    # Installed under the alias key, so `pkg/<alias>` resolves.
    return cfg.installFromRegistry(session, dep, realName, range, isRoot)
  if s.startsWith("git+") or s.startsWith("git://") or
      s.startsWith("github:") or s.startsWith("gitlab:") or
      s.startsWith("bitbucket:") or s.startsWith("git@") or
      s.endsWith(".git"):
    raise unsupportedDep(dep, spec, "git dependencies need a git checkout")
  if s.startsWith("file:") or s.startsWith("portal:") or
      s.startsWith("workspace:") or s.startsWith("./") or
      s.startsWith("../") or s.startsWith("/") or s in [".", ".."]:
    raise unsupportedDep(dep, spec, "local paths cannot cross the registry")
  if s.startsWith("http://") or s.startsWith("https://"):
    # No lockfile integrity for raw URL deps: install, warn, continue.
    cfg.logWarn("dependency '" & dep & "' of '" & parent &
      "' has no integrity data (raw URL), installing unverified")
    return cfg.installFromTarball(session, dep, s, "", "", s, isRoot)
  cfg.installFromRegistry(session, dep, dep, s, isRoot)

proc installFromTarball(cfg: DatpkgrConfig, session: var NpmSession,
    installAs, url, integrity, shasum, wanted: string,
    isRoot: bool): string =
  ## Install `installAs` straight from a tarball URL (raw URL deps).
  ## The manifest name must equal the dependency key.
  if installAs in session.stack:
    cfg.logWarn("circular npm dependency on '" & installAs & "', skipping")
    return ""
  if session.done.hasKey(installAs) and session.done[installAs].len > 0:
    return session.done[installAs][^1]
  session.stack.add(installAs)
  try:
    inc session.tmpCounter
    let tmpBase = getTempDir() / ("carne-npm-" & $getCurrentProcessId() &
      "-" & $session.tmpCounter)
    let tgz = tmpBase / "pkg.tgz"
    let unpack = tmpBase / "unpack"
    try:
      createDir(unpack)
      curlDownload(url, tgz)
      if integrity.len > 0 or shasum.len > 0:
        verifyDist(readFile(tgz), integrity, shasum, installAs)
      let (_, code) = execCmdEx("tar xzf " & quoteShell(tgz) &
        " -C " & quoteShell(unpack))
      if code != 0:
        raise newException(IOError,
          "npm: cannot unpack '" & installAs & "' (" & url & ")")
      let version = cfg.installUnpacked(session, unpack, installAs, installAs,
        wanted, installAs & " (" & url & ")", isRoot)
      if installAs notin session.done:
        session.done[installAs] = @[]
      if version notin session.done[installAs]:
        session.done[installAs].add(version)
      inc session.fresh
      let pkgJson = fromJson(readFile(
        cfg.pkgsCachePath() / installAs / "package.json"))
      var recorded: seq[DepEntry] = @[]
      for (dep, spec) in rawDeps(pkgJson, "dependencies"):
        recorded.add((dep, cfg.installDep(session, installAs, dep,
          spec.strip(), false)))
      for (dep, spec) in rawDeps(pkgJson, "optionalDependencies"):
        try:
          let v = cfg.installDep(session, installAs, dep, spec.strip(),
            false)
          if v.len > 0:
            recorded.add((dep, v))
        except CatchableError as e:
          cfg.logWarn("optional dependency '" & dep & "' of '" & installAs &
            "' failed: " & e.msg & " (continuing)")
      cfg.recordInstall(installAs, version, recorded, root = isRoot,
        installPath = verDirFor(cfg, installAs, version))
      return version
    finally:
      try: removeDir(tmpBase)
      except CatchableError: discard
  finally:
    discard session.stack.pop()

proc npmStoredSpec(cfg: DatpkgrConfig, name: string): string =
  ## Original `name@wanted` spec of an npm-managed install ("" when the
  ## package was not installed via --npm). Reads the newest installed
  ## version carrying the `.carne-npm` marker.
  var best = ""
  for rec in cfg.installedRecords(name):
    if rec.version.len == 0:
      continue
    if best.len > 0:
      try:
        if cmp(parseVersion(rec.version), parseVersion(best)) <= 0:
          continue
      except CatchableError:
        continue
    best = rec.version
  if best.len == 0:
    return ""
  let marker = verDirFor(cfg, name, best) / npmSentinelFile
  if not fileExists(marker):
    return ""
  try:
    let j = fromJson(readFile(marker))
    if j.kind == JObject and j.hasKey("spec") and
        j["spec"].kind == JString:
      return j["spec"].getStr()
  except CatchableError:
    discard
  ""

proc pkgInstallNpm*(cfg: DatpkgrConfig, spec: string,
    verbose = true): bool =
  ## Install `name[@wanted]` (default tag `latest`) from the npm
  ## registry, dependencies included. Returns true on success; raises on
  ## resolution, download, verification, or manifest failures.
  let ns = splitNpmSpec(spec)
  let _ = verbose
  cfg.logInfo("Installing packages...")
  var session = newNpmSession()
  discard cfg.installFromRegistry(session, ns.name, ns.name, ns.wanted, true)
  cfg.pruneOrphans(true)
  if session.fresh > 0:
    cfg.logInfo("Resolved packages:")
    var seen = initHashSet[string]()
    for lbl in session.labels:
      if lbl notin seen:
        seen.incl(lbl)
        cfg.logInfo("  " & lbl)
    let n = session.fresh
    cfg.logSuccess("Installed " & $n & " " &
      (if n == 1: "package" else: "packages"))
  else:
    cfg.logInfo("Already up to date")
  true

proc pkgUpdateNpm*(cfg: DatpkgrConfig, spec: string,
    verbose = true): bool =
  ## Re-resolve one npm package. An explicit `name@wanted` wins;
  ## otherwise the originally installed spec re-resolves (ranges move
  ## forward, pins stay); installs with no marker default to `latest`.
  let _ = verbose
  let ns = splitNpmSpec(spec)
  # Explicit `name@wanted` wins; a bare name re-resolves the originally
  # installed spec (ranges move forward, pins stay), defaulting to
  # `latest` for installs with no marker.
  let versionPos =
    if ns.name.startsWith("@"): spec.find('@', ns.name.len)
    else: spec.find('@')
  var wanted = ns.wanted
  if versionPos < 0:
    let stored = cfg.npmStoredSpec(ns.name)
    if stored.len > 0:
      try:
        wanted = splitNpmSpec(stored).wanted
      except CatchableError:
        wanted = "latest"
    else:
      wanted = "latest"
  var installed = ""
  for rec in cfg.installedRecords(ns.name):
    if rec.version.len == 0:
      continue
    if installed.len == 0:
      installed = rec.version
    else:
      try:
        if cmp(parseVersion(rec.version), parseVersion(installed)) > 0:
          installed = rec.version
      except CatchableError:
        discard
  var session = newNpmSession()
  let pack = cfg.npmPackument(session, ns.name)
  let pick = pickNpmVersion(ns.name, wanted, pack)
  if installed.len > 0 and pick.version == installed:
    cfg.logInfo("Already up to date: " & ns.name & "@" & installed)
    return true
  if installed.len > 0:
    cfg.logInfo("Updating " & ns.name & " " & installed & " -> " & pick.version)
  discard cfg.installFromRegistry(session, ns.name, ns.name, wanted, true)
  cfg.pruneOrphans(true)
  true

proc pkgUpdateAllNpm*(cfg: DatpkgrConfig, verbose = true): bool =
  ## Update every npm-managed installed root; registry installs are left
  ## alone. Returns false when any update failed.
  let _ = verbose
  let roots = cfg.installedRoots()
  if roots.len == 0:
    cfg.logInfo("No installed packages to update")
    return true
  var failures: seq[string] = @[]
  var attempted = 0
  for name in roots:
    let stored = cfg.npmStoredSpec(name)
    if stored.len == 0:
      continue
    inc attempted
    try:
      discard cfg.pkgUpdateNpm(stored)
    except CatchableError as e:
      cfg.logError(e.msg)
      failures.add(name)
  if attempted == 0:
    cfg.logInfo("No npm-managed packages to update")
    return true
  if failures.len > 0:
    cfg.logError("Failed to update: " & failures.join(", "))
    return false
  true
