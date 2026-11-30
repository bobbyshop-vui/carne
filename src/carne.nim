# Carne - a JavaScript runtime on JavaScriptCore (macOS + Linux).
#
# Library API: runCode / runFile from ./carne/runtime.
# CLI: `carne run <script.js> [args]`, --help, --version.

import ./carne/runtime
export runtime

when isMainModule:
  import std/[algorithm, options, os, parseopt, strutils]

  import ./carne/cli
  import ./carne/modules
  import ./carne/std/all
  import ./carne/pkg/pkgman
  import ./carne/pkg/init
  import ./carne/pkg/publish
  import ./carne/pkg/bump
  import ./carne/pkg/dump
  import ./carne/pkg/upgrade
  import ./carne/pkg/loader
  import ./carne/pkg/stdsync
  import ./carne/pkg/build
  import ./carne/gen/docs as gendocs
  import ./carne/gen/ast as genast
  import ./carne/gen/addon as genaddon
  import ./carne/gen/bundle as genbundle

  proc runScriptFile(filePath: string; extraArgs: seq[string]): int =
    ## Execute JS from a file
    initPkgLoaderLazy()
    initStdDispatcher()
    try:
      let res = runFileEx(filePath, extraArgs)
      return res.code
    except CarneError as e:
      displayError(e.msg)
      return 1
    except IOError as e:
      displayError(e.msg)
      return 1

  proc printPkgHelp() =
    echo "usage: carne pkg <command> [args] [options]"
    echo ""
    cmdHelp("init [dir]",
      "scaffold a new package (wizard, -Y skips it)")
    flagHelp("--yes, -Y", "skip the wizard, use defaults")
    cmdHelp("install <spec>",
      "registry name, git URL, gh:user/repo alias, name#ref, or name + source URL")
    flagHelp("--url:<url>", "pin a source URL")
    flagHelp("--npm", "resolve name[@wanted] from registry.npmjs.org")
    cmdHelp("remove <name> [ver]", "uninstall one version, or all")
    flagHelp("--yes", "skip confirmation prompts")
    cmdHelp("update [name]", "update one package, or all")
    flagHelp("--npm", "update from registry.npmjs.org (npm-managed only)")
    cmdHelp("list", "list installed packages")
    cmdHelp("develop [path]",
      "editable install from a local directory (default: current dir)")
    cmdHelp("prune", "remove orphaned packages")
    flagHelp("--yes", "skip confirmation prompts")
    cmdHelp("refresh", "re-download registry data")
    cmdHelp("publish", "open a PR adding this package to the registry")
    flagHelp("--tags:<list>", "comma-separated tags")
    flagHelp("--web:<url>", "package website URL")
    flagHelp("--url:<url>", "pin a source URL")
    flagHelp("--dry-run", "no network, git, or secret changes")
    flagHelp("--yes", "skip confirmation prompts")
    cmdHelp("token", "store the GitHub publish token (encrypted)")

  proc runPkg(args: seq[string], pkgUrl, pkgTags, pkgWeb: string,
      pkgDryRun, pkgYes, pkgNpm: bool): int =
    ## Package management on the ~/.carne home (CARNE_HOME overrides).
    if args.len == 0:
      printPkgHelp()
      return 1
    if pkgNpm and args[0] notin ["install", "update"]:
      if args[0] == "publish":
        displayError("carne pkg publish does not support --npm " &
          "(publishing targets the carne registry)")
      else:
        displayError("option --npm is only valid with pkg install and pkg update")
      return 1
    let cfg = newCarnePkgConfig()
    case args[0]
    of "init":
      if args.len > 2:
        displayError("usage: carne pkg init [dir] [--yes]")
        return 1
      let target = if args.len == 2: args[1] else: ""
      return initCommand(getCurrentDir(), target, pkgYes)
    of "install":
      if args.len < 2:
        displayError("package name or URL is required")
        printPkgHelp()
        return 1
      if args.len > 2:
        displayError("only one package allowed")
        return 1
      try:
        withSpinner("Installing packages..."):
          if cfg.pkgInstall(args[1], url = pkgUrl, npm = pkgNpm):
            return 0
      except CatchableError as e:
        displayError(e.msg)
      return 1
    of "remove", "uninstall":
      if args.len < 2:
        displayError("package name is required")
        printPkgHelp()
        return 1
      if args.len > 3:
        displayError("usage: carne pkg remove <name> [version] [--yes]")
        return 1
      let version = if args.len > 2: args[2] else: ""
      let what = args[1] & (if version.len > 0: "@" & version
        else: " (all versions)")
      if not pkgYes and not confirm("Remove " & what & "?"):
        displayInfo("aborted")
        return 1
      try:
        if cfg.pkgRemove(args[1], version):
          return 0
      except CatchableError as e:
        displayError(e.msg)
      return 1
    of "update":
      if args.len > 2:
        displayError("usage: carne pkg update [name] [--npm]")
        return 1
      let name = if args.len > 1: args[1] else: ""
      try:
        withSpinner("Updating packages..."):
          if cfg.pkgUpdate(name, npm = pkgNpm):
            return 0
      except CatchableError as e:
        displayError(e.msg)
      return 1
    of "list":
      try:
        cfg.pkgList()
        return 0
      except CatchableError as e:
        displayError(e.msg)
      return 1
    of "develop":
      if args.len > 2:
        displayError("usage: carne pkg develop [path]")
        return 1
      let dir = if args.len == 2: args[1] else: getCurrentDir()
      try:
        if cfg.pkgDevelop(dir):
          return 0
      except CatchableError as e:
        displayError(e.msg)
      return 1
    of "prune":
      if not pkgYes and not confirm("Prune orphaned packages?"):
        displayInfo("aborted")
        return 1
      try:
        withSpinner("Pruning orphaned packages..."):
          cfg.pkgPrune()
        return 0
      except CatchableError as e:
        displayError(e.msg)
      return 1
    of "refresh":
      try:
        withSpinner("Refreshing registry..."):
          if cfg.refreshAllSources():
            return 0
      except CatchableError as e:
        displayError(e.msg)
      return 1
    of "publish":
      if args.len > 1:
        displayError("usage: carne pkg publish [--tags=..] [--web=..] [--url=..] [--dry-run] [--yes]")
        return 1
      return publishCommand(getCurrentDir(), (tags: pkgTags, web: pkgWeb,
        urlOverride: pkgUrl, dryRun: pkgDryRun, yesMode: pkgYes))
    of "token":
      if args.len > 1:
        displayError("usage: carne pkg token")
        return 1
      return tokenCommand()
    else:
      displayError("unknown pkg command `" & args[0] & "`")
      printPkgHelp()
      return 1

  proc runTestFiles(files: seq[string]): int =
    ## Runs each test file in a fresh runtime (std/test owns
    ## semantics; the driver only isolates and summarizes).
    var failedFiles: seq[string] = @[]
    for f in files:
      display(span(grey("# " & f)))
      if runScriptFile(f, @[]) == 0:
        discard
      else:
        failedFiles.add(f)
    if files.len > 1:
      if failedFiles.len == 0:
        displaySuccess("pass " & $files.len & "/" & $files.len & " files")
      else:
        displayError("fail " &
          $(files.len - failedFiles.len) & "/" & $files.len &
          " files: " & failedFiles.join(", "))
    if failedFiles.len == 0: 0 else: 1

  proc runTestCommand(args: seq[string]): int =
    ## `carne test` runs tests/**/*.test.js; `carne test <file>`
    ## runs the given test module (file-only).
    if args.len == 0:
      let files = findTestFiles("tests")
      if files.len == 0:
        if not dirExists("tests"):
          displayError("no tests/ directory found")
        else:
          displayError("no test files found (tests/**/*.test.js)")
        return 1
      return runTestFiles(files)
    var files: seq[string] = @[]
    for a in args:
      let f = resolveTestArg(a)
      if f == "":
        displayError("test file not found: `" & a & "`")
        return 1
      files.add(f)
    return runTestFiles(files)

  proc runBump(args: seq[string]; level, dep, missing: string): int =
    ## `carne bump [semver] [--level=..] [--dep=..]`: semver bumps for
    ## the local package.json (or one direct dependency with --dep).
    if missing.len > 0:
      displayError("option --" & missing & " needs a value")
      return 1
    if args.len > 1:
      displayError("usage: carne bump [semver] " &
        "[--level=major|minor|patch] [--dep=name]")
      return 1
    let v = if args.len == 1: args[0] else: ""
    bumpCommand(getCurrentDir(), v, level, dep)

  proc runDump(args: seq[string]): int =
    ## `carne dump [pkg[@ref]]`: print a package.json (cwd or store).
    if args.len > 1:
      displayError("usage: carne dump [pkg[@ref]]")
      return 1
    let spec = if args.len == 1: args[0] else: ""
    dumpCommand(getCurrentDir(), spec)

  proc runUpgrade(args: seq[string]; dryRun: bool): int =
    ## `carne upgrade [version]`: self-update from GitHub releases
    ## into ~/.carne/bin.
    if args.len > 1:
      displayError("usage: carne upgrade [version] [--dry-run]")
      return 1
    let v = if args.len == 1: args[0] else: ""
    upgradeCommand(v, dryRun = dryRun)

  proc printStdHelp() =
    echo "usage: carne std <init|update|list>"
    echo ""
    echo "  init                        " & grey("download JS stdlib (std/*) into ~/.carne/std")
    echo "  update                      " & grey("refresh all JS stdlib files")
    echo "  list                        " & grey("show all std modules (built-in and JS)")

  proc runStd(args: seq[string]): int =
    ## Standard library inventory: Nim modules are embedded in the
    ## binary (built-in), JS modules live in the ~/.carne home
    ## (`carne std init` downloads them; CARNE_HOME overrides).
    if args.len == 0:
      printStdHelp()
      return 1
    case args[0]
    of "init", "update":
      if args.len > 1:
        displayError("usage: carne std <init|update>")
        return 1
      try:
        let r = stdSync()
        if r.upToDate:
          displayInfo("std " & r.version & " (" & r.refUsed &
            "): already up to date")
        elif r.count == 0:
          displaySuccess("std " & r.version & " (" & r.refUsed &
            "): manifest updated, files unchanged")
        else:
          displaySuccess("std " & r.version & " (" & r.refUsed & "): " &
            $r.count & " files in " & stdJsStore())
        return 0
      except CatchableError as e:
        displayError(e.msg)
      return 1
    of "list":
      if args.len > 1:
        displayError("usage: carne std list")
        return 1
      let s = stdStatus()
      if s.found:
        let at = if s.refUsed.len > 0: " (" & s.refUsed & ")" else: ""
        displayInfo("std " & s.version & at & ":")
      else:
        displayInfo("std (no JS stdlib installed, run `carne std init`):")
      for name in registeredStdNames():
        display(span("  " & name & "  " & grey("(built-in)")))
      if s.found:
        var names: seq[string] = @[]
        for e in s.entries:
          names.add(e.name)
        for name in sorted(names):
          for e in s.entries:
            if e.name == name:
              let mark = if e.present: "installed" else: "missing"
              display(span("  std/" & e.name & "  " &
                grey(e.file & " (" & mark & ")")))
      return 0
    else:
      displayError("unknown std command `" & args[0] & "`")
      printStdHelp()
      return 1

  proc printGenHelp() =
    echo "usage: carne gen <command> [args] [options]"
    echo ""
    cmdHelp("docs", "generate API reference into carnedocs/ (JSON and/or HTML)")
    flagHelp("--format:<json|html|all>", "docs output selection (default: all)")
    flagHelp("--out:<dir>", "docs output directory (default: carnedocs)")
    flagHelp("--entry:<file>", "document one file instead of the whole package")
    echo ""
    cmdHelp("ast <file>", "dump the JavaScript AST of <file> (JSON or binary .ast)")
    flagHelp("--format:<json|bin>", "ast output selection (default: json)")
    flagHelp("--out:<dir>", "ast output directory (default: alongside the input)")
    cmdHelp("addon <dir>", "scaffold a native addon project in <dir>")
    echo ""
    cmdHelp("bundle <entry>", "bundle JS/CSS (resolve imports, minify by default)")
    flagHelp("--out:<file>", "bundle output file (default: stdout)")
    flagHelp("--format:<fmt>", "es, cjs, iife, umd, amd or system (default: es)")
    flagHelp("--name:<name>", "module name for iife and umd wrappers")
    flagHelp("--minify:<bool>", "minify JS output (default: true)")
    flagHelp("--mangle", "mangle JS identifiers, implies minify")
    flagHelp("--sourcemap", "emit a source map next to output, es format only")
    flagHelp("--preserve-comments", "keep comments")
    flagHelp("--external:<a,b>", "leave these bare imports untouched")
    flagHelp("--node-path:<dir>", "extra node_modules lookup dir")

  proc runGen(args: seq[string]; format, outDir, entry: string;
      bundleName: string; bundleMinify, bundleMangle, bundleSourceMap,
      bundlePreserve: bool; bundleExternals, bundleNodePaths: seq[string]): int =
    ## Code generation commands. `gen` groups generator subcommands so
    ## future generators slot in beside `docs`.
    if args.len == 0:
      printGenHelp()
      return 1
    case args[0]
    of "docs":
      if args.len > 1:
        displayError(
          "usage: carne gen docs [--format:json|html|all] [--out:dir] [--entry:file]")
        return 1
      let f = if format.len > 0: format else: "all"
      let o = if outDir.len > 0: outDir else: "carnedocs"
      return gendocs.docsCommand(getCurrentDir(), f, o, entry)
    of "ast":
      if args.len != 2:
        displayError(
          "usage: carne gen ast <file> [--format:json|bin] [--out:dir]")
        return 1
      let f = if format.len > 0: format else: "json"
      return genast.astCommand(args[1], f, outDir)
    of "addon":
      if args.len != 2:
        displayError("usage: carne gen addon <dir>")
        return 1
      return genaddon.addonCommand(args[1])
    of "bundle":
      if args.len != 2:
        displayError("usage: carne gen bundle <entry> [--out:file] " &
          "[--format:es|cjs|iife|umd|amd|system] [--name:name] " &
          "[--minify:false] [--mangle] [--sourcemap] " &
          "[--preserve-comments] [--external:a,b] [--node-path:dir]")
        return 1
      var fmt: genbundle.BundleFormat
      try:
        fmt = genbundle.parseBundleFormat(format)
      except genbundle.BundleError as e:
        displayError(e.msg)
        return 1
      var nodePaths = bundleNodePaths
      let nodePathEnv = getEnv("NODE_PATH")
      if nodePathEnv.len > 0:
        for p in nodePathEnv.split(PathSep):
          if p.len > 0:
            nodePaths.add(p)
      return genbundle.bundleCommand(args[1], outDir,
        bundleMinify, bundleMangle, bundleSourceMap, bundlePreserve,
        fmt, bundleName, bundleExternals, nodePaths)
    else:
      displayError("unknown gen command `" & args[0] & "`")
      printGenHelp()
      return 1

  proc main(): int =
    var command = ""
    var positionals: seq[string] = @[]
    var showHelp = false
    var showVersion = false
    var pkgUrl = ""
    var pkgTags = ""
    var pkgWeb = ""
    var pkgDryRun = false
    var pkgYes = false
    var pkgNpm = false
    var bumpLevel = ""
    var bumpDep = ""
    var bumpPending = ""
    var bumpMissing = ""
    var genFormat = ""
    var genOut = ""
    var genEntry = ""
    var bundleName = ""
    var bundleMinify = true
    var bundleMangle = false
    var bundleSourceMap = false
    var bundlePreserve = false
    var bundleExternals: seq[string] = @[]
    var bundleNodePaths: seq[string] = @[]
    var buildRelease = false
    var isattyFlag = ""
    var hasIsatty = false
    # Verbatim script tail: for `run <script> ...` (and a bare
    # `<script> ...`) everything after the script path bypasses
    # carne's option parser and reaches the script untouched.
    let split = splitScriptArgs(commandLineParams())
    let runExtra = split.extra
    var p = initOptParser(split.cli)
    for kind, key, val in p.getopt():
      case kind
      of cmdArgument:
        if bumpPending.len > 0:
          case bumpPending
          of "level": bumpLevel = key
          of "dep": bumpDep = key
          else: discard
          bumpPending = ""
        elif command == "":
          command = key
        else:
          positionals.add(key)
      of cmdLongOption, cmdShortOption:
        if bumpPending.len > 0:
          # `--level`/`--dep` with no value before the next option.
          bumpMissing = bumpPending
          bumpPending = ""
        case key
        of "help", "h":
          showHelp = true
        of "version":
          showVersion = true
        of "url":
          pkgUrl = val
        of "tags":
          pkgTags = val
        of "web":
          pkgWeb = val
        of "dry-run":
          pkgDryRun = true
        of "npm":
          pkgNpm = true
        of "yes", "Y":
          pkgYes = true
        of "level":
          if val.len > 0:
            bumpLevel = val
          else:
            bumpPending = "level"
        of "dep":
          if val.len > 0:
            bumpDep = val
          else:
            bumpPending = "dep"
        of "format":
          genFormat = val
        of "out":
          genOut = val
        of "entry":
          genEntry = val
        of "name":
          bundleName = val
        of "minify":
          bundleMinify = val notin ["false", "0"]
        of "mangle":
          bundleMangle = val notin ["false", "0"]
        of "sourcemap", "source-map", "map":
          bundleSourceMap = val notin ["false", "0"]
        of "preserve-comments", "preserveComments":
          bundlePreserve = val notin ["false", "0"]
        of "external", "externals":
          for e in val.split(','):
            let v = e.strip()
            if v.len > 0:
              bundleExternals.add(v)
        of "node-path", "nodePath", "nodepath":
          if val.len > 0:
            bundleNodePaths.add(val)
        of "release":
          # --release (bare flag): optimized addon build (-d:release).
          buildRelease = true
        of "isatty":
          # --isatty=true|false (bare --isatty means true): overrides
          # TTY detection for this run's output, CLI and std/terminal.
          hasIsatty = true
          isattyFlag = val
        of "compat":
          # --compat (bare flag): bare require("name") resolves from
          # installed packages, like pkg/name (npm/Node compat).
          compatNpm = true
        else:
          displayError("unknown option --" & key)
          printHelp()
          return 1
      of cmdEnd:
        discard
    if bumpPending.len > 0:
      bumpMissing = bumpPending
      bumpPending = ""
    if hasIsatty:
      case isattyFlag
      of "", "true":
        colorTtyOverride = some(true)
      of "false":
        colorTtyOverride = some(false)
      else:
        displayError("option --isatty needs true or false")
        printHelp()
        return 1
    if showVersion:
      echo versionStr
      return 0
    if showHelp:
      printHelp()
      return 0
    if command == "":
      printHelp()
      return 0
    case command
    of "run":
      # run a .js script file
      if positionals.len == 0:
        displayError("script is required")
        printHelp()
        return 1
      let script = positionals[0]
      let extra = if positionals.len > 1: positionals[1 .. ^1] else: @[]
      return runScriptFile(script, extra & runExtra)
    of "pkg":
      # package management on the ~/.carne home
      return runPkg(positionals, pkgUrl, pkgTags, pkgWeb, pkgDryRun, pkgYes,
        pkgNpm)
    of "bump":
      # local semver bumps for package.json (or one direct dep)
      return runBump(positionals, bumpLevel, bumpDep, bumpMissing)
    of "dump":
      # print a package.json (cwd upward, or an installed package)
      return runDump(positionals)
    of "upgrade":
      # self-update from GitHub releases into ~/.carne/bin
      return runUpgrade(positionals, pkgDryRun)
    of "test":
      # test runner over tests/**/*.test.js
      return runTestCommand(positionals)
    of "build":
      # compile a native addon: project (no args), file (one arg),
      # or explicit input + output.
      case positionals.len
      of 0:
        let src = discoverAddonInput()
        if src.len == 0:
          displayError("no addon project found: run `carne build` inside " &
            "a directory with a .nimble and native/<name>.nim " &
            "(or pass <input.nim>)")
          return 1
        return buildCommand(src, defaultAddonOutput(src), buildRelease)
      of 1:
        if not fileExists(positionals[0]):
          displayError("file not found: " & positionals[0])
          return 1
        return buildCommand(positionals[0],
          defaultAddonOutput(positionals[0]), buildRelease)
      of 2:
        return buildCommand(positionals[0], positionals[1], buildRelease)
      else:
        displayError("usage: carne build [--release] [input.nim [output]]")
        return 1
    of "std":
      # JS-based standard library management
      return runStd(positionals)
    of "gen":
      # code generation commands (docs now, more generators later)
      return runGen(positionals, genFormat, genOut, genEntry, bundleName,
        bundleMinify, bundleMangle, bundleSourceMap, bundlePreserve,
        bundleExternals, bundleNodePaths)
    else:
      # default command: a bare script path runs like `run <script>`
      if positionals.len >= 0 and fileExists(command):
        return runScriptFile(command, positionals & runExtra)
      displayError("unknown command `" & command & "`")
      printHelp()
      return 1

  quit(main())
