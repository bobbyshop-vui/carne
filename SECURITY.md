# Security Policy

Carne is experimental (0.x, macOS and Linux). Do not run untrusted
scripts or install untrusted packages in a privileged environment.

## Supported Versions

| Version | Supported          |
| ------- | ------------------ |
| 0.1.x (latest release) | Yes, best effort |
| Older releases | No, upgrade first |

Security fixes target the latest release only. Parser, package
manager, upgrade, and native loader issues get priority.

## Reporting a Vulnerability

Do not open a public issue for a suspected vulnerability.

1. Use GitHub **Security Advisories > Report a vulnerability** on
   `getcarne/carne` (preferred), or email `[TODO: security contact]`.
2. Include:
   - `carne --version` output, OS and arch (`std/os` platform/arch)
   - minimal repro script and exact command (`carne run ...`)
   - `package.json` or install spec if package related
   - observed vs expected behavior, no secrets or tokens
3. Do not publish a PoC before a fix is released.

We target acknowledgement within `[TODO: e.g. 72 hours]`. We will
keep the report private until a fix and an advisory are published.
Good faith research is welcome; do not exfiltrate data, disrupt
services, or pivot to other systems.

## Threat Model: No Sandbox

`carne run app.js` runs with your full user privileges. There is no
Deno-style permission model. A script can use:

- `std/os`: file and directory read/write, `exec` (blocking),
  `spawn` (streaming), process control
- `std/env`: args, environment variables, `.env` files, cwd, exit
- `std/terminal`: TTY reads, raw output, password prompts
- Network: `std/http`, `std/ws`, `std/tcp` (optional TLS),
  `std/udp`, workers sharing one port
- `std/watcher`: file watching; `std/db`: sqlite and postgres
- `carne pkg`, `carne upgrade`: writes under `~/.carne`

Only run scripts you trust, as the OS user you can afford to lose.
For untrusted code, use a separate OS user, VM, or container.

## Supply Chain

### Package install (`carne pkg install`)

- Registry packages (`carnepkgs`): resolved through
  `~/.carne/registries/carne.json`. Use `carne pkg refresh` to
  re-download registry data.
- npm packages (`--npm` from `registry.npmjs.org`): tarballs are
  verified against `dist.integrity` (or legacy `dist.shasum`) and
  rejected on mismatch or missing integrity data.
- Git URLs, forge aliases (`gh:`, `gl:`, `cb:`, `srht:`), `#ref`
  pins, and `--url` pins: the cloned repo must contain a valid root
  `package.json`, but there is no hash pin. Raw URL installs warn
  that they are unverified.
- Lifecycle scripts never run. ESM packages are rejected (CommonJS
  v1 only); packages with no loadable entry fail with a clear error.
- `require("pkg/<name>")` supports `@version` pins and subpaths.
  With `--compat`, bare `require("<name>")` resolves from the same
  store, so review transitive requires before enabling it.

Pin versions (`pkg/<name>@x.y.z`), inspect with `carne dump`,
and prefer registry or pinned git refs over floating branches.

### JS stdlib sync (`carne std init` / `update` / `list`)

Downloads `std/*` JS shims into `~/.carne/std` with manifest
versioning (`manifest.json`). Review `carne std list` output after
updates in sensitive environments.

### Self update (`carne upgrade`)

Downloads release binaries from `getcarne/carne` releases into
`~/.carne/bin` and keeps the previous binary as
`carne.prev.<old>`. There is currently no checksum or signature
verification beyond TLS to GitHub. Use
`carne upgrade --dry-run` to inspect the resolved URL first, and
verify out of band where it matters.

## Native Code Escapes All Guarantees

`.addon` files (Nim shared libraries loaded via `require("./x.addon")`,
built with `carne build`, scaffolded with `carne gen addon`) and any
future N-API `.node` support run arbitrary native code in the carne
process. The loader only checks a major version match. Treat addons
like any native binary: build from source you trust, ship per OS and
arch, and never load an addon from an untrusted package.

## Secrets Handling

- `carne pkg token` stores the GitHub publish token in
  `~/.carne/.tokens`, sealed with XChaCha20-Poly1305 under an
  Argon2id key derived from your password (minimum 6 chars).
- `carne pkg publish` prompts for the password to decrypt it.
  A legacy plaintext token file is encrypted in place on next use.
- Never paste tokens, passwords, or private registry URLs into
  issues, repro scripts, or published packages. `--dry-run` prints
  the publish entry without network or secret changes.
- Keep `~/.carne` owner-only (`chmod 700 ~/.carne`).

## Cryptography Notes

`std/crypto` (hashing, HMAC, AEAD, XChaCha20-Poly1305, AES-GCM,
ed25519/X25519, ECDSA/ECDH, RSA, `password.hash`/`verify`) is built
on nimcypher and has not had an independent audit. Do not roll your
own protocol around it. Report padding oracles, nonce reuse,
timing oracles, KDF parameter issues, and weak defaults as security
bugs. Use `password.hash`/`verify` for passwords, never raw hashes.

TLS clients and servers use system CAs. PEM handling and hostname
verification options are the caller's responsibility; misconfigured
`serve`/`connect` options fail open in the same way as any TLS
misconfiguration.

## Secure Use Checklist

- [ ] Run `carne --version` and stay on the latest 0.1.x.
- [ ] Pin deps (`@version`, git `#ref`) and review `carne dump`.
- [ ] Prefer registry installs over raw URLs; avoid `--compat`
      unless you need bare requires.
- [ ] Use `--dry-run` for `pkg publish` and `upgrade` first.
- [ ] Keep `~/.carne`, `~/.carne/.tokens`, and project
      `package.json` out of backups, dotfiles repos, and screenshots.
- [ ] Block network or use a sandbox user for scripts that parse
      untrusted input (`yaml`, `toml`, `xml`, `html`, `csv`, `bson`,
      `feed`, `markdown`, `archive` extract paths).

## Contributor Guidelines

- Never commit secrets, tokens, or private URLs. No new network
  fetch without an integrity check.
- Parser changes need round trip tests plus malformed input tests
  (empty, truncated, overlong, deeply nested, wrong types).
- Error paths must not leak secret bytes in messages.
- Native bridge code (`bridge.nim`, `std/*`, `api/addon`) must keep
  GC protections and arity/type checks; do not bypass them for speed
  without a security review.
- Test with `clue test <name>` and run the JS differential corpus
  for format modules before submitting.
