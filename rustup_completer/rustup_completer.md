# rustup PowerShell completer

This standalone completer adds native PowerShell tab completion for `rustup` and `rustup.exe`.

## Approach

It uses a help-driven command model built from the installed `rustup --help` and subcommand `--help` output, with safe local discovery for:

- installed toolchains via `rustup toolchain list`
- targets via `rustup target list` and `rustup target list --installed`
- components via `rustup component list` and `rustup component list --installed`
- host triples inferred from installed toolchains and installed targets

Component and target lists follow the toolchain on the line: `--toolchain <name>`, `--toolchain=<name>`, or a leading `+<name>` scopes the list call with `--toolchain` and the installed toolchain's full name, so `rustup +1.95.0 component remove <Tab>` offers what is installed on 1.95.0. Only an installed toolchain (exact name, or a short name like `stable` or `1.95.0` whose form for the default host is installed) scopes the list. As rustup does, a short name is completed with the default host triple, read here from the default toolchain's name in `rustup toolchain list`: with `stable-i686-pc-windows-msvc` and `stable-x86_64-pc-windows-msvc (default)` installed, `+stable` scopes to the x86_64 toolchain. A rolling `nightly` does not match an installed dated nightly, a custom toolchain such as `beta-lab-build-x` is not taken for `beta`, and without a default toolchain only exact names scope. Any other name keeps the default toolchain's list, so completion never queries or installs a missing toolchain. Each list is cached per toolchain for the session.

The script caches parsed help and discovery results in script scope on first use. Nothing is executed at import time besides the literal `Register-ArgumentCompleter -Native` call, which keeps it safe for `Import-CompleterScript`-style loading.

## Covered completion surfaces

- root commands and root switches
- nested commands such as `toolchain`, `target`, `component`, `override`, `self`, `set`, `show`, and `completions`
- toolchain-valued commands such as `install`, `update`, `default`, `override set`, and `run`
- target and component values for add/remove flows
- known enum-like values such as profiles, shells, auto-update modes, and auto-install modes
- `--path` path completion for override commands
- `toolchain link` path completion for the linked directory; only a local file system directory is listed, and a typed path in a UNC location (`\\server\share\` or `//server/share/`), on a mapped network drive or under another provider is echoed back as typed (the whole word, text after the cursor included), so neither the completer nor PowerShell's own file completion touches it. A UNC word in any other slot, such as the `run <toolchain> <command> [args]` operands, is echoed back the same way
- placeholders for non-path free-form slots like `run <command>`, `doc [TOPIC]`, and custom toolchain names; the placeholder is menu text only, and accepting it on an empty slot inserts an empty `''` argument to fill in

## Notes

- The completer prefers authoritative local help over hardcoded switch tables.
- It intentionally avoids destructive actions and only uses read-only `rustup` commands during completion.
- Only a native `rustup` (an `.exe` or extensionless file on `PATH`) is run; a function, alias, script or `rustup.cmd`/`rustup.bat` batch file is never started.
- Some operand slots remain placeholder-based because live discovery would either be noisy or require guessing user intent.
