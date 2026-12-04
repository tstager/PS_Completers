# rustc completer

## What it completes / overview

`rustc_completer.ps1` registers a standalone native PowerShell completer for `rustc` and `rustc.exe`.

It is a **help-driven** completer with a small amount of safe local discovery:

- offers documented switches from a static table taken from `rustc --help -v` (no process starts for a flag)
- reads local `rustc -W help` output for lint names
- reads local `rustc -C help` output for codegen option names and descriptions
- reads `-C` option values lazily, one option at a time (see below)
- reads local `rustc --print target-list` output for target triples
- reads local `rustc --print target-cpus` output for CPU names
- completes local files and directories for input/output path slots

The completion path does not compile code or probe remote state.

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName @('rustc', 'rustc.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $tokenState = Get-RustcTokenState -Line $commandAst.ToString() -CursorPosition $cursorPosition
    $currentToken = if ($null -eq $tokenState.CurrentToken) { $wordToComplete } else { $tokenState.CurrentToken }
    $tokensBeforeCurrent = @($tokenState.TokensBeforeCurrent)
    if ([string]::IsNullOrEmpty($wordToComplete) -and -not [string]::IsNullOrEmpty($currentToken)) {
        $tokensBeforeCurrent = @($tokensBeforeCurrent + $currentToken)
        $currentToken = ''
    }
    $tokensBeforeCurrent = @($tokensBeforeCurrent | Select-Object -Skip 1)
    $state = Get-RustcState -TokensBeforeCurrent $tokensBeforeCurrent

    if ($state.PendingValueKind) {
        return Get-RustcValueKindSuggestions -ValueKind $state.PendingValueKind -CurrentToken $currentToken
    }

    $cleanCurrent = Remove-RustcOuterQuotes -Value $currentToken
    if ($cleanCurrent -match '^(--[A-Za-z0-9\-]+)=(.*)$') {
        $catalog = Get-RustcCatalog
        $optionName = $matches[1]
        if ($catalog.AliasLookup.ContainsKey($optionName)) {
            $spec = $catalog.AliasLookup[$optionName]
            if ($spec.ValueKind) {
                return Get-RustcValueKindSuggestions -ValueKind $spec.ValueKind -CurrentToken $matches[2]
            }
        }
    }

    if ($cleanCurrent.StartsWith('-') -or [string]::IsNullOrEmpty($cleanCurrent)) {
        return Get-RustcSwitchSuggestions -CurrentToken $currentToken
    }

    if ($state.OperandCount -eq 0) {
        return Get-RustcValueKindSuggestions -ValueKind 'InputFile' -CurrentToken $currentToken
    }

    Get-RustcPathCompletions -CurrentToken $currentToken -FilesOnly $true
}
```

Load it with:

```powershell
. .\rustc_completer\rustc_completer.ps1
```

The script also enables:

```powershell
Set-StrictMode -Version 2.0
```

## Import-CompleterScript compatibility

The file keeps its top level compatible with `CompleterActions`:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, `try` blocks, helper invocations, or external command calls.

## How completion works

### Switch surface

The completer suggests the documented option surface for common `rustc` flags, including:

- `-h`, `--help`
- `--cfg`
- `--check-cfg`
- `-L`
- `-l`
- `--crate-type`
- `--crate-name`
- `--edition`
- `--emit`
- `--print`
- `-g`
- `-O`
- `-o`
- `--out-dir`
- `--explain`
- `--test`
- `--target`
- `-A`, `--allow`
- `-W`, `--warn`
- `--force-warn`
- `-D`, `--deny`
- `-F`, `--forbid`
- `--cap-lints`
- `-C`, `--codegen`
- `-V`, `--version`
- `-v`, `--verbose`

and the options that only `rustc --help -v` documents but that `rustc` accepts on
every invocation:

- `--extern`
- `--sysroot`
- `--error-format`
- `--json`
- `--color`
- `--diagnostic-width`
- `--remap-path-prefix`
- `--remap-path-scope`

Spellings are matched ordinally, because rustc's short flags are case-distinct in
three pairs: `-L`/`-l`, `-O`/`-o` and `-V`/`-v`. A case-insensitive match followed
by a case-insensitive `Sort-Object -Unique` keeps only one spelling of each pair.

### Representative value slots

The completer gives value suggestions for several non-path slots:

- `--edition` → `2015`, `2018`, `2021`, `2024`, `future`
- `--crate-type` → standard crate kinds
- `--emit` → documented emit kinds
- `--print` → documented `rustc --print` topics
- `--target` → installed target triples from `rustc --print target-list`
- `-A`, `-W`, `-D`, `-F`, `--force-warn` → lint names **and lint groups** from
  `rustc -W help`. That command prints two tables; only the first was being read,
  so `warnings`, `unused`, `nonstandard-style`, `future-incompatible`,
  `rust-2021-compatibility` and the rest of the groups - the values people
  actually pass - were missing. A group's tooltip lists its sub-lints.
- `--cap-lints` → `allow`, `warn`, `deny`, `forbid`
- `-C`, `--codegen` → option names from `rustc -C help`
- `--error-format` → `human`, `json`, `short`
- `--color` → `auto`, `always`, `never`
- `--remap-path-scope` → `macro`, `diagnostics`, `debuginfo`, `coverage`,
  `object`, `all`
- `--json` → `artifacts`, `diagnostic-short`, `diagnostic-rendered-ansi`,
  `diagnostic-unicode`, `future-incompat`
- `--sysroot` → directories

Both value forms work. The attached form keeps its `--opt=` prefix on the
inserted text, so `rustc --emit=<TAB>` yields `--emit=asm` rather than a bare
`asm` that would replace the whole token and delete the option name.

`--crate-type`, `--emit` and `--remap-path-scope` take comma-separated lists,
in both the separate and the attached form. The segment after the last comma
is completed and the earlier segments are kept: `rustc --emit asm,ll<TAB>`
inserts `llvm-bc` / `llvm-ir`, `rustc --crate-type=lib,<TAB>` offers the crate
types instead of the switch list, and `rustc --emit asm=out.s,li<TAB>` skips the
`=FILE` suffix of the earlier segment. A comma inside quotes does not split
the word, so PowerShell replaces all of it: a quoted list is completed whole and
keeps the user's quote, also when the quote opens after the `=`
(`"lib,r<TAB>` -> `"lib,rlib"`, `--emit="asm,ll<TAB>` -> `--emit="asm,llvm-bc"`).

For `-C` / `--codegen`, the completer recognizes `name=value` forms and reads
each option's values from rustc itself, lazily, the first time that option's
value slot is completed, and caches them for the session:

- options whose `rustc -C help` description points at a `rustc --print` topic
  use that topic: `code-model` (`code-models`), `relocation-model`
  (`relocation-models`), `target-cpu` (`target-cpus`) and `target-feature`
  (`target-features`, offered as `+feature` / `-feature` plus `help`)
- every other listed option is probed once with `rustc -C <name>=?` and no
  input file; rustc's own error ("incorrect value `?` for codegen option ... -
  one of ... was expected") names the accepted values, e.g. `debuginfo`,
  `control-flow-guard`, `relro-level`, `linker-flavor`, `collapse-macro-debuginfo`,
  `overflow-checks` and the other booleans, `lto`, `panic`, `strip`,
  `split-debuginfo`, `symbol-mangling-version`, `link-self-contained`,
  `linker-features`. Values rustc marks "(with -Zunstable-options)" are dropped.
  Nothing is compiled or written: with no input file rustc stops after option
  parsing.
- options with free-form or numeric values (`codegen-units`, `dwarf-version`,
  `linker`, `link-arg`, ...) get a `name=<value>` menu entry that inserts only
  `name=` and any value already typed; `opt-level`,
  whose error has a different shape, uses the static list.

The values are the set rustc's parser accepts. Some of them are gated further
by channel or target - for example most `linker-flavor` values, `panic=immediate-abort`,
`symbol-mangling-version=legacy` and `split-debuginfo=off` need
`-Z unstable-options` or another target on stable rustc 1.98.1 for
`x86_64-pc-windows-msvc` - and rustc reports that precisely when used.

Signed lists (`target-feature`, `link-self-contained`, `linker-features`)
complete the segment after the last comma. Unquoted, PowerShell replaces only
that segment, so `rustc -C target-feature=+avx2,+ss<TAB>` inserts `+sse`,
`+sse2`, ...; inside quotes the whole value is replaced and the user's quote is
kept and closed (`'target-feature=+avx2,+sse'`, and
`target-feature="+avx2,+ss<TAB>` -> `target-feature="+avx2,+sse"`).

Without rustc on PATH the static tables (`opt-level`, the common booleans,
`code-model`, `lto`, `panic`, `strip`, `split-debuginfo`,
`symbol-mangling-version`) are used.
### Path completion

The completer uses local-only filesystem enumeration for:

- the INPUT operand, filtered to directories and `.rs` files, and reachable from
  a bare TAB alongside the switch list
- `-L` library search paths, bare or after the `KIND=` prefix that `rustc --help`
  documents (`dependency`, `crate`, `native`, `framework`, `all`): `-L native=sr<TAB>`
  completes `native=src\`
- `-o` output file paths
- `--out-dir` and `--sysroot` directories

A typed path in a UNC location (`\\server\share\` or `//server/share/`), on a
mapped network drive or under another provider is echoed back as typed and never
listed, so neither the completer nor PowerShell's own file completion touches it.
A UNC word is echoed in every slot, not only the path slots: `--target` also takes
a target-spec file, an `@` argument file can name one, and `-L KIND=` keeps its
prefix. The echo is the whole word, text after the cursor included, since
PowerShell replaces the whole word.

Paths are split on the last separator rather than with `Split-Path`. `Split-Path`
throws on an empty string, which aborted the whole completion scriptblock and
silently degraded every empty or bare path slot to PowerShell's filename
fallback; on a trailing separator it also returns the directory itself as the
leaf, so a slot could never descend.

A path is quoted when a bare word could not carry it (whitespace, `$`, `'`,
`(`, a leading `@`, ...), in the quote the user typed or else in single quotes
(`it's.rs` -> `'it''s.rs'`). The typographic quotes count as the matching ASCII
quote, as they do for PowerShell.

### Placeholder-only slots

Some `rustc` value grammars are free-form or too noisy for reliable live enumeration. For those, the completer intentionally returns example values instead of trying to discover data:

- `--cfg`: `test`, `debug_assertions`, and `feature="<name>"`, which inserts `'feature=""'`
- `--check-cfg`: `cfg(<name>)` and `cfg(<name>, values("<value>"))`, which insert `'cfg()'` and `'cfg(name, values("value"))'`
- `-l`: `static=<name>`, `dylib=<name>`, `framework=<name>` and `static:+bundle=<name>`, which insert the kind and `=`
- `--crate-name`: `my_crate`
- `--explain`: a few common error codes
- `--diagnostic-width`: `<width>`, which inserts `80`
- `--remap-path-prefix` and `--extern`: `<from>=<to>` and `<name>=<path>`, which insert an empty `''` to fill in

Metasyntax such as `<name>` is menu text only and never reaches the command line. That avoids falling back to unrelated filesystem completions in non-path slots.

## Usage examples

```powershell
rustc -<TAB>
rustc --edition <TAB>
rustc --target <TAB>
rustc -W <TAB>
rustc -C <TAB>
rustc -C target-cpu=<TAB>
rustc -L <TAB>
rustc .\<TAB>
rustc.exe --print <TAB>
```

## Runtime notes

- The completer registers both `rustc` and `rustc.exe` because both names resolve locally on this machine.
- Help/output harvesting is lazy and cached in script scope. Switch names and
  their tooltips come from a static table that also covers the options only
  `rustc --help -v` documents, so completing a flag starts no process.
- Each discovered list is read only by the slot that needs it: lint values
  `rustc -W help`, `-C` names `rustc -C help`,
  `--target` values `rustc --print target-list` and `target-cpu=` values
  `rustc --print target-cpus`, each once per session.
- Help text is treated as authoritative even though native tools do not always use conventional exit codes for help paths.
- `$cursorPosition` is rebased by `$commandAst.Extent.StartOffset` before it is
  applied to the command-relative extent text.
- Every rustc call is bounded: stdin closed, stdout and stderr drained
  asynchronously, killed after 5 s, ANSI-stripped.
- A `-C` value slot's first Tab costs one rustc call (about 110-260 ms with the
  catalog warm); later Tabs read the cache (about 35-130 ms).
- rustc version during this revision: `1.98.1`.

### Representative validation

Clean `pwsh -NoProfile` `TabExpansion2` runs:

- `rustc -` 31 -> 42 spellings, gaining the eight verbose-only options plus
  `-L`, `-O` and `-V`
- `rustc --extern ` 31 switch names -> `<name>=<path>` (inserts `''`)
- `rustc --color ` 31 switch names -> `auto always never`
- `rustc --error-format ` 31 switch names -> `human json short`
- `rustc --remap-path-scope ` 31 switch names -> the six scopes
- `rustc --json ` 31 switch names -> the five JSON configs
- `rustc --sysroot ` 31 switch names -> 174 directories
- `rustc -W ` 245 -> 258 values, adding the 13 lint groups
- `rustc -W unu` 24 -> 25, adding the `unused` group
- `rustc --emit=` -> `--emit=asm` ... instead of a bare `asm`
- `rustc --crate-type=b` -> `--crate-type=bin`
- `rustc -L ` and `rustc --out-dir ` filename fallback -> 174 directories
- `$x = 1; rustc --edi` identical to the same input at the start of a line
- `$Error` did not grow across the probe set; it grew by 2 before

## Limitations

- The completer does not parse every possible nested `rustc` value grammar; the
  `--emit` `=FILE` suffix, `--print` `=FILE` and comma-separated `--json` lists
  are not modelled.
- `-L` and `-l` support richer syntaxes than simple directory/library-name hints; the completer keeps those slots conservative.
- Path completion is local-only and prefix-based.
