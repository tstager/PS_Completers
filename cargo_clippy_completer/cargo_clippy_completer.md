# cargo-clippy completer

## Overview

`cargo_clippy_completer.ps1` registers a standalone native PowerShell completer for:

- `cargo-clippy`
- `cargo-clippy.exe`

The implementation is help-driven and stays within the repo's importer-safe top-level shape:

- `cargo-clippy --help` supplies Clippy-specific switches
- `cargo check --help` supplies the Cargo option surface that `cargo clippy` inherits
- `cargo fix --help` supplies the `cargo fix` pass-through flags (`--allow-dirty`, `--allow-staged`, `--allow-no-vcs`, `--broken-code`, `--edition`, `--edition-idioms`), read lazily the first time `--fix` is on the line
- `cargo -Z help` supplies local unstable flag values for `-Z`
- `clippy-driver -W help` supplies lint and lint-group names
- `rustup target list --installed`, falling back to `rustc --print target-list`, supplies target triples
- the nearest `Cargo.toml`, found by walking up from the current directory (or the `-m`/`--manifest-path` already on the line), supplies profile, feature, package, and target names; its workspace root adds every `[workspace].members` package (globs expanded, `exclude` honoured), and targets are also auto-discovered from `src/main.rs`, `src/bin`, `examples`, `tests`, and `benches` the way Cargo does
- manifest facts are file reads only (no process) and are cached for 10 seconds per manifest path

Option tokens are keyed ordinally, so `-V` (`--version`) and `-v` (`--verbose`) stay distinct and `-F` keeps its `--features` meaning before `--`. Value-taking options are matched case-exactly too, so `-f`, `-P` or `--Features` opens no value slot. A value slot with no known source echoes what has been typed rather than collapsing to nothing.

The word under the cursor comes from the parser, so an open-quoted value with spaces (`--target-dir "C:\Program F`) completes as one word. A path or echoed value that needs quoting is quoted exactly once, in the quote style the user typed (single quotes when none), including after `--opt=`. A relative `-m`/`--manifest-path` resolves against the session's FileSystem location, so it also works while the current location is another provider such as `HKCU:\`.

## Completion behavior

Before `--`, the completer offers:

- Clippy-specific options like `--no-deps`, `--fix`, and `--explain`
- inherited Cargo check options like `--package`, `--target`, `--profile`, `--manifest-path`, and `--message-format`
- once `--fix` appears anywhere before `--` (Clippy then runs `cargo fix`), the `cargo fix` flags `--allow-dirty`, `--allow-staged`, `--allow-no-vcs`, `--broken-code`, `--edition`, and `--edition-idioms`; all are valueless, and `cargo check` rejects them without `--fix`, so they are not offered then
- the literal `--` argument barrier

After `--`, the completer switches to Clippy lint arguments:

- `-W`, `--warn`
- `-A`, `--allow`
- `-D`, `--deny`
- `-F`, `--forbid`

Representative value behavior:

- `--color` -> `auto`, `always`, `never`
- `--message-format` -> documented Cargo formats
- `-Z` -> locally discovered unstable Cargo flags
- `-m`, `--manifest-path`, `--target-dir` -> filesystem completion
- `--config` -> filesystem completion plus `<KEY=VALUE>`
- `--profile` -> the built-in profiles plus every `[profile.<name>]` in the manifest
- `--features`, `-F` -> `[features]` keys from the manifest
- `--package`, `-p`, `--exclude` -> the package plus every workspace member's package name
- `--bin`, `--example`, `--test`, `--bench` -> explicit `[[bin]]`/`[[example]]`/`[[test]]`/`[[bench]]` names plus auto-discovered targets (respecting `autobins`-style keys, explicit `path` overrides, and the edition 2015 rule) for the package Cargo would select: the current package, or at a workspace root its `default-members` (all members when the root is virtual)
- `--target` -> installed target triples
- `--explain` and the lint flags after `--` -> lint and lint-group names from `clippy-driver -W help`; lint flags are matched case-exactly, so `-d` or `--Deny` gets no lint names

## Import-CompleterScript safety

The script keeps the top level limited to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or external command calls.

## Validation targets

Validate in clean `pwsh -NoProfile` sessions with:

- parser check
- dot-source load
- `TabExpansion2 'cargo-clippy -'`
- `TabExpansion2 'cargo-clippy --color '`
- `TabExpansion2 'cargo-clippy --manifest-path .\'`
- `TabExpansion2 'cargo-clippy --fix --allow-'`
- `TabExpansion2 'cargo-clippy -- -'`
- `TabExpansion2 'cargo-clippy -- -W '`
- `TabExpansion2 'cargo-clippy.exe -'`
