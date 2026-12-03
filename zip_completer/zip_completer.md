# zip completer

## Overview

`zip_completer.ps1` registers a native PowerShell argument completer for Info-ZIP `zip` / `zip.exe`.

The script is standalone and self-contained. It builds a cached option catalog from local `zip -h`, `zip -h2`, and `zip -so` output, structurally parses the `zip -so` option table, and then layers in a small amount of static metadata for richer value completion where the local help is not specific enough.

## What it completes

- native options discovered from local help
- help-oriented switches such as `-h`, `-H`, `-?`, `-h2`, `-so`, and `-L`
- first positional archive path (`zipfile`)
- subsequent input file and directory paths
- directory values for:
  - `-b`
  - `--temp-path`
- archive output paths for:
  - `--output-file`
  - `--out`
- include/exclude pattern lists for:
  - `-i`
  - `-x`
  - `--include`
  - `--exclude`
- date hints for:
  - `-t`
  - `-tt`
- suffix-list hints for:
  - `-n`
- selected enumerated values for:
  - `-Z` / `--compression-method`
  - `-s` / `--split-size`
  - `-UN` / `--unicode` (parsed from the `UN=quit, warn, ignore, no, escape` row in `zip -so`)
- menu hints for free-text values such as `-P <password>` and `-TT <command>`: the hint is list text only, and accepting it inserts an empty quoted string `''` in a separate slot (`zip -P ''`) or keeps an attached prefix as typed

## Behavior notes

- Uses `Register-ArgumentCompleter -Native` for:
  - `zip`
  - `zip.exe`
- Uses a script-scoped cache in `$script:ZipCompletionCatalog`.
- Help is read only from a `zip` that resolves as an application (a function or alias named `zip` is never run). The three help probes start that resolved path with stdin closed, keep at most 256 KB of output each and share one 5-second deadline; a probe that runs out is killed and contributes nothing, so the static metadata still applies.
- Path completion (archive, input files, `-b`/`--temp-path`, `-lf`, `--out`, and `-i`/`-x` patterns) only enumerates a local file system directory. A UNC parent in either spelling (`\\server\share\`, `//server/share/`), a mapped network drive or another provider's path gets the whole typed word back unchanged (including any text after the cursor) as the one candidate, so PowerShell's own file completion does not retry it on Tab.
- Recognizes both separate and attached short-option values such as:
  - `-t 20250101`
  - `-t20250101`
  - `-bC:\temp`
- A token that is itself a known option (`-sf`, `-so`, `-ic`, `-nw`, `-tt`) is always that option, never a shorter value option with a glued value, so `zip -sf` completes `-sf`/`-sf-`, `zip -ic ` does not open the `-i` pattern list, and `zip -tt ` offers dates.
- Recognizes long-option values supplied as either:
  - `--output-file archive.zip`
  - `--output-file=archive.zip`
  - `--out archive.zip`
  - `--out=archive.zip`
- A quote opened after the `=` (`--out="al`) belongs to the value: the value is decoded before lookup and the whole word is quoted once in that quote, so `--out="al` completes `"--out=alpha file.txt"`.
- A value the previous option still requires is completed before the word is read as a new option, so in `zip -Z -s` the `-s` is the compression-method value and no split sizes are offered.
- Value hints attached to a short option (`-s`, `-t`, `-n`, `-Z`) are shared with the long spelling from the same `zip -so` row, so `--split-size=` and `--from-date=` complete like `-s` and `-t`.
- An exactly typed short value option (`-t`, `-s`, `-x`) offers its sibling options (`-tt`, `-T`, `-TT`) before the glued value hints; once a value character follows, only values are offered and a typed value never falls back to the option list.
- Clustered short flags such as `-dbdcds` or `-rq` are decomposed against the catalog, so they no longer consume the archive positional; a cluster ending in a value option (`-ds`) opens that option's value slot, and a cluster ending in `-i`/`-x` keeps the pattern list open whether or not its first pattern is glued on (`zip -drxalpha ` continues the `-x` list).
- Treats an in-progress `-` token as a short-option prefix.
- Treats `--` as an option terminator and falls back to literal path completion after it.
- Treats an in-progress `--` token as a long-option prefix, while a completed `-- ` still switches to literal path completion.
- Keeps `-i` / `-x` list completion active until the next option, `@`, or end of line, matching the local help grammar.

## Loading

```powershell
. .\zip_completer.ps1
```

## Example scenarios

```powershell
zip <Tab>
zip -<Tab>
zip --<Tab>
zip archive.zip <Tab>
zip -b <Tab>
zip -t<Tab>
zip archive.zip -x <Tab>
zip archive.zip --out=<Tab>
zip archive.zip -- -leading-dash-file<Tab>
```

## Limitations

- The option catalog is only as complete as the locally installed `zip` help output (`-h`, `-h2`, `-so`) plus the script's targeted static metadata.
- Pattern completion is path-oriented plus a few wildcard hints; it does not attempt full archive-aware pattern expansion.
- Text-valued options such as passwords or test commands only get a menu hint, never real suggestions.
