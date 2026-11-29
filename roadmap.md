# Carne roadmap: core + std + pkg + tooling

Scope: `src/carne/runtime.nim`, `src/carne/bridge.nim`, `src/carne/modules.nim`, `src/carne/cli.nim`, `src/carne/std/*`, `src/carne/pkg/*`, `src/carne/gen/*`. Current version: `0.1.9` (`carne.nimble:3`).

How to verify each item: `clue build`, `clue test <name>`, `./bin/carne run <file>`, docs snippets run against the built binary.

## 0. Core runtime

Base: `src/carne/runtime.nim:162` (`runCodeEx`), `src/carne/modules.nim:48` (lazy registry), `src/carne/bridge.nim:1` (`registerFn` DSL).

- [x] JSC runtime: console/process/require/timers CLI.
- [x] Top-level `await` in entry scripts without manual async IIFE wrapper. Keep sync path byte-identical, preserve line numbers on syntax errors, keep `pkg/*` requires sync.
- [x] `exportClass` in the module DSL alongside `registerFn`. Same arity checks and error prefix, teardown-safe.
- [x] Error contract: one `fn:` prefix, JSDoc-first type mismatches, `TypeError` for arg validation. Audit all std modules for bare `options.*` messages.
- [x] Lazy event loop stays lazy: pure-sync scripts never create a powpow loop (`src/carne/runtime.nim:224`). Keep per-run TLS and cached spec data.
- [x] Require cache and teardown: per-run `instances`, ordered `onTeardown`, worker thread isolation (`src/carne/modules.nim:40`).
- [x] CLI help stays in sync: top-level usage and `gen` sub-help list the same commands and flags.
- [x] Lazy startup (deferred event loop, per-run TLS, cached spec data).
- [x] Beyond macOS (Linux via JavaScriptCoreGTK 4.1).
- [x] Benchmark suite + results (`bench/js`, `bench/http-hello`).

Verify: `clue test test_run`, bench scripts in `bench/`.

## 1. Std: formats, text, ids

Base: `src/carne/std/yaml.nim`, `toml.nim`, `ical.nim`, `plist.nim`, `bson.nim`, `csv.nim`, `xml.nim`, `html.nim`, `markdown.nim`, `vcard.nim`, `feed.nim`, `sql.nim`, `mimetype.nim`, `path.nim`, `css.nim`, `diff.nim`, `gettext.nim`, `qr.nim`, `svg.nim`, `url.nim`, `uuid.nim`, `nanoid.nim`, plus JS shims in `src/carne/std/js/*`.

- [x] Format std libs: yaml, toml, ical, plist, bson, csv, xml (+ parse/stringify round-trips).
- [x] `std/html`, `std/vcard`, `std/feed`: parse + `stringify` with round-trip tests (README used to label them parse-only; fixed).
- [x] `std/csv`: `parse` + `stringify`.
- [x] `std/sql`: parse, stringify, format, validate for sqlite, postgres, mysql; dialect parity hardening, stable validate behavior.
- [x] `std/markdown` via marvdown: `toHtml` + `toAst` + `frontMatter` + `toc` + `title` (`examples/markdown.js`, `tests/test_markdown.nim`).
- [x] `std/path`: `parse` + `format`, `join`, `normalize`. Absent options stay absent.
- [x] `std/mimetype`: `lookup`, `info`, `isExtension`, `has` + `charset` handling, exact lowercase match.
- [x] `std/css`: parsing + declaration validation.
- [x] `std/diff`: unified diffs.
- [x] `std/gettext`: `.po` parsing/translation + `.mo` file catalogs.
- [x] `std/qr`: generation (model2/model1/micro/rmqr/aqr/sqrc), matrix decoding, payload builders.
- [x] `std/svg`: parsing + stringify.
- [x] `std/url`: parsing + formatting.
- [x] `std/uuid` (v1-v8 generation, parse/inspect, RFC namespace constants), `std/nanoid`.
- [x] `std/colors`, `std/str`: pure-JS shims with manifest versioning + `stdsync` refresh path (`src/carne/std/js/manifest.json`).
- [x] `std/benchmark`: regression harness for core + std perf checks.

Verify: `clue test test_html test_vcard test_feed test_path test_csv test_sql test_mimetype test_markdown test_css test_diff test_gettext test_qr test_svg test_url test_uuid test_nanoid test_str test_colors test_stdsync`, round-trip tests for every parse/stringify pair.

## 2. Std: crypto, archive, db

Base: `src/carne/std/crypto.nim:1`, `src/carne/std/archive.nim:1`, `src/carne/std/db.nim:1` + `src/carne/std/js/db.js`.

- [x] `std/crypto`: hashing, HMAC, AEAD/XChaCha20-Poly1305 + AES-GCM sealing, ed25519/X25519, ECDSA/ECDH, RSA, passwords (`password.hash`/`verify`).
- [x] `std/archive`: tar/zip/rar creation + extraction, gz/lz4/bz2/brotli, in-memory and file APIs.
- [x] `std/db`: async + sync driver, fluent builder, models, migrations; sqlite + postgres; placeholder rules (`?` vs `$N`), lazy libpq load, sync/async parity.
- [x] i18n via GNU Gettext PO/MO; CSS/JS bundler hooks.

Verify: `clue test test_crypto test_archive test_db`, `examples/crypto.js`, `examples/db.js`.

## 3. OS, process, terminal, watcher

Base: `src/carne/std/os.nim:29` (`exec` blocks loop), `src/carne/std/terminal.nim:14-15` (blocking reads), `src/carne/std/watcher.nim:8-13` (watch vs watchOnce).

- [x] `std/os`: file and dir ops stay sync. Streaming `spawn` with stdout/stderr chunks + exit code. `exec` stays capture-only.
- [x] `std/env`: args, env parse/load, cwd, exit codes. Coverage only, no behavior change.
- [x] `std/terminal`: blocking `readLine`/`readPassword` contract explicit (server stall risk documented), newline-free `write`, TTY detection, `--isatty` override, `parseArgs` parity.
- [x] `std/watcher`: async `watch` close semantics (final, idempotent), `watchOnce` timeout behavior, behavior in http workers defined.

Verify: `clue test test_os test_terminal test_watcher test_env test_benchmark`, manual TTY + pipe runs.

## 4. Networking and workers

Base: `src/carne/std/http.nim:1`, `src/carne/std/tcp.nim:1`, plus `ws`, `udp`, `httpworkers`.

- [x] `std/http`: async client + server, worker mode, zero-copy file responses (sendfile, ETag/Range), method helpers. Handler return contract stable (string, JSON, Uint8Array, file).
- [x] `std/http` workers (cluster-style threads, `process.isWorker` gating, teardown joins, shared-state limits documented).
- [x] `std/ws`: async + sync client, server, binary, ping, protocol, `wss` client path.
- [x] `std/tcp`: client + server, optional TLS, `conn.close` releases pending slot, no hang on timer-close. Server `onClose` fires on remote close.
- [x] `std/udp`: bind + connect, message boundaries, echo behavior.
- [x] TLS: serve + connect opts, PEM handling, system CA path, per-run shared client context.

Verify: `clue test test_http test_http_workers test_ws test_tcp test_udp`, `bench/http-hello` for regressions.

## 5. Package manager + registry

Base: `src/carne/pkg/pkgman.nim`, `pkgmanifest.nim`, `loader.nim`, `npm.nim`, `publish.nim`, `stdsync.nim`.

- [x] Manifests: npm-spec `package.json`, mandatory `description` + `license` + `keywords` for publish; scoped names (`@scope/name`) valid.
- [x] Global store (`~/.carne`, no `node_modules`), DFS installs: `install` (name/git URL/`gh:user/repo` alias/`name#ref`/`--url`), `remove`, `update`, `list`, `prune`, `refresh`, `develop`.
- [x] Public registry ([getcarne/carnepkgs](https://github.com/getcarne/carnepkgs)), cached at `~/.carne/registries/carne.json`.
- [x] npm source: `pkg install <name>[@wanted] --npm` from `registry.npmjs.org` (exact/dist-tag/semver range, scoped incl.), tarballs verified against `dist.integrity`, same store layout so `list`/`remove`/`prune`/`require("pkg/<name>")` keep working. `publish`/`refresh` reject `--npm`.
- [x] `require("pkg/<name>")` (exports-map root, then `main`, `index.js`/`src/index.js`/`<name>.js` fallbacks; `@version` pin; subpaths; `./...` between files). `--compat` lets bare `require("<name>")` resolve the same way.
- [x] `carne pkg publish` (fork + insert into `packages.json` in name order + PR against `main`; `--tags`/`--web`/`--url`/`--dry-run`/`--yes`).
- [x] Encrypted auth: `.tokens` sealed with XChaCha20-Poly1305 under an Argon2id key (nimcypher, min 6-char password). `pkg token` stores/rotates; publish prompts to decrypt; missing file triggers first-time setup; legacy plaintext auto-migrates.
- [x] `bump` (version or `--dep` spec, range prefix kept, formatting preserved), `upgrade` (self-update from releases into `~/.carne/bin`), `dump` (cwd or installed `package.json`).

Verify: `clue test test_init test_manifest test_npm test_publish`, live `--npm` runs gated on `CARNE_NPM_LIVE=1`, pty runs for token prompts.

## 6. Tooling DX

Base: `src/carne/gen/docs.nim`, `ast.nim`, `addon.nim`; `src/carne/pkg/stdsync.nim`, `build.nim`.

- [x] `carne test`: discovers/runs `tests/**/*.test.js` (`std/test` runner).
- [x] `gen docs`: API reference into `carnedocs/` (JSON and/or HTML).
- [x] `gen ast`: JS AST dump (JSON or binary `.ast`).
- [x] `gen addon` + `carne build`: scaffold/compile Nim shared-library addons (`.addon`, `newAddon` macro, major-match against host).
- [x] `std init` / `std update` / `std list`: download/refresh JS stdlib into `~/.carne/std`, manifest versioning.
- [ ] `carne std dts`: generate TypeScript declarations into `~/.carne/types/std/` (see `plans/std-dts.md`).
  - [ ] Compile-time signature metadata in `bridge.nim` (`registeredStdSignatures()`).
  - [ ] `std dts` skeleton: mechanical `declare module "std/<name>"` per module (returns `any` until overlaid).
  - [ ] Overlay merge: checked-in `src/carne/std/types/<name>.d.ts` via `staticRead`; first trio `os`, `timers`, `str`.
  - [ ] JS-module path: JSDoc-driven decls for `colors`, `str`, `test`, `db`.
  - [ ] Refresh hook into std sync flow + sync tests + sweetsyntax TS-parse check; document `typeRoots`.

Verify: `clue test test_stdsync`, `carne gen docs/ast/addon` against `examples/addon/`; dts output parsed by TS parser once built.

## 7. Next: native compat (N-API)

See `plans/napi-support.md`. Goal: `require()` pure N-API `.node` binaries through a JSC-backed shim. Non-goals for v1: `node.h`/`libuv`/`v8.h` addons, NAN-only modules, full Node builtins, ESM-native addons, Windows, cross-compiled binaries.

- [ ] Phase 0 spike (time-boxed ~2-3 days, go/no-go): throwaway C addon via `node-addon-api`, `dlopen` + `napi_register_module_v1` from a scratch Nim harness on macOS; success = `require("./hello.node").hello()` returns from `carne run`. Stop and re-scope to Carne-native SDK if the toolchain/ABI fights back.
- [ ] Phase 1 loader + value core: `dlopen`/`dlsym`/`dlclose`, search order, per-`Runtime` cache + teardown, value bridge (undefined/null/bool/numbers/strings/objects/arrays, `typeof`), JSC error mapping. Fixture `.node` tests on macOS + Linux CI.
- [ ] Phase 2 functions/objects/errors/buffers: `create_function`, `get_cb_info`, properties, `define_class` minimal, throw/pending-exception mapping, ArrayBuffer/Uint8Array, external + finalizers, `wrap/unwrap` minimal.
- [ ] Phase 3 promises + threads: `create_promise`, async-work onto the powpow loop with `pending` accounting, thread-safe functions (single producer), per-thread handle isolation across http workers.
- [ ] Phase 4 packaging + docs: native entry in the `pkg/` store with per-OS/arch artifacts, `pkg install` fetching the right one, publish rules + binary hashing, security warning (native code escapes the JS sandbox).

## Non-goals

- No ESM or TS package loading changes in this roadmap.
- No Windows support.
- No full Node compat emulation.
- No JS ecosystem package wave (`plans/js-ecosystem.md` stays parked: `httptest`, `cors`, `jwt`, `schema`, `config`, `migrate`, `s3`, `smtp`/`redis` until demand appears).
