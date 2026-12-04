# gawk completer

## What it completes / overview

`gawk_completer.ps1` registers a standalone native PowerShell argument completer for GNU awk command lines.

The script uses a hybrid, help-validated design rather than a subcommand tree:

- it keeps an embedded option-definition table with value metadata,
- it probes `gawk --help` once to filter that table to the options exposed by the local install,
- it computes safe unique long-option abbreviations from the discovered long options,
- and it adds context-aware value completion for source files, output-file options, lint values, load extensions, field separators, assignments, and trailing input files.

This is a single-command completer for `gawk` / `awk`, not a nested command-router.

## Registration and command names

The script registers the same native completer script block for:

- `gawk`
- `gawk.exe`
- `awk`
- `awk.exe`

Registration is done with:

```powershell
Register-ArgumentCompleter -Native -CommandName @('gawk', 'gawk.exe', 'awk', 'awk.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-GawkNative -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
```

## How completion works

### 1. One-time catalog initialization

`Initialize-GawkCompletionCatalog` populates `$script:GawkCompletionCatalog` once per session.

It stores:

- the resolved executable path,
- the available option-definition table,
- short/long/canonical option maps,
- unique-prefix and minimal-abbreviation maps for long options,
- a prebuilt list of long-option suggestions,
- discovered load-extension names,
- lint values,
- field-separator hints,
- and assignment suggestion templates.

### 2. Help-validated option discovery

The script resolves the executable with `Get-GawkExecutablePath`, trying:

- the invoked command name,
- `gawk.exe`
- `gawk`
- `awk.exe`
- `awk`

Each name is resolved as an application only, so a `gawk.ps1`, function or alias of that name is never run on Tab. If an executable is available, `Get-GawkHelpText` runs:

```powershell
gawk --help
```

`Get-GawkHelpOptionTokens` extracts short and long option tokens from that help text. The embedded static option table is then filtered so completion tracks the locally installed command surface more closely.

If help probing fails or returns nothing parseable, the completer falls back to the full embedded option table.

### 3. Safe long-option abbreviation handling

`Get-GawkUniqueLongPrefixMaps` computes all unique prefixes for the available long options.

That data is used in two ways:

- parsing accepts any long-option prefix that resolves uniquely to one real long option,
- option suggestions include the full long name and, conservatively, only the minimal unique abbreviation for that long option.

This lets the completer recognize safe GNU-style long-option abbreviations without flooding the menu with every possible prefix.

### 4. Parse-state tracking

`Complete-GawkNative` tokenises the raw command text from the command name up to the cursor itself (quoted segments kept whole; a leading `&` is skipped) rather than using `CommandElements`, because the PowerShell parser drops a bare comma such as the one in `-F,` and because text after the cursor must not influence the parse state when editing mid-line.

`Update-GawkParseState` walks the already completed tokens and keeps a small state object:

- `EndOfOptions`
- `ProgramSourceProvided`
- `PendingSeparateOption`
- `AssignmentsAllowed`

That state is used to distinguish:

- option positions,
- option values that must come in the next token,
- the program-source position,
- trailing `name=value` assignments,
- and positional input-file arguments.

Important semantics handled by the parser:

- `--` stops option parsing,
- an unrecognised long option (a typo or an option from a newer gawk) is skipped as an option instead of being charged as the program text,
- `-f`, `--file`, `-e`, `--source`, and `-E`, `--exec` count as providing program source,
- if no program source has been provided yet, the first non-option positional token is treated as the awk program source,
- after program source exists, trailing tokens can be assignments and/or input files,
- `-E` / `--exec` both provide program source and stop option parsing,
- `-E` / `--exec` also disable later assignment suggestions so trailing tokens are treated as input files only.

### 5. Value-aware completion

`Get-GawkValueCompletions` routes value-taking options by `ValueKind`:

- `SourceFile`
  - `-f`, `--file`
  - `-i`, `--include`
  - `-E`, `--exec`
  - completes filesystem paths, with `.awk`, `.gawk`, and `.inc` files sorted earlier
- `OutputFile`
  - `-d`, `--dump-variables`
  - `-D`, `--debug`
  - `-o`, `--pretty-print`
  - `-p`, `--profile`
  - completes filesystem paths for the optional attached or `--long=` file value forms
- `Lint`
  - `-L`, `--lint`
  - suggests `fatal`, `invalid`, and `no-ext`
- `LoadExtension`
  - `-l`, `--load`
  - suggests the extensions the resolved gawk can actually load: bare names for libraries on gawk's effective `AWKLIBPATH`, the full path without the suffix for install-local libraries that are not on it (see below)
- `FieldSeparator`
  - `-F`, `--field-separator`
  - suggests `,`, `:`, `;`, `|`, `\t`, and `[[:space:]]+`; a separator PowerShell would read as syntax is inserted quoted (`'|'`, `-F'|'`, `FS=';'`), so the value reaches gawk as one argument
- `Assignment`
  - `-v`, `--assign`
  - suggests `name=` and the assignable gawk variables (`FS=`, `OFS=`, `RS=`, `ORS=`, `IGNORECASE=`, `BINMODE=`, `CONVFMT=`, `OFMT=`, `FIELDWIDTHS=`, `FPAT=`, `SUBSEP=`, `LINT=`, `PREC=`, `ROUNDMODE=`, `TEXTDOMAIN=`, `AWKPATH=`, `AWKLIBPATH=`)
  - after the `=`, completes the value for variables with a known value set: separators for `FS`/`OFS`/`RS`/`ORS`, `0`/`1` for `IGNORECASE`, lint modes for `LINT`, `BINMODE` and `ROUNDMODE` modes, and paths for `AWKPATH`/`AWKLIBPATH`; the same applies to trailing `name=value` operands
  - a quote typed before the name (`-v "FS=`, `'FS=`) encloses the whole assignment, so the value is completed inside it (`"FS=|"`)

A value attached to a short option (`-F`, `-f`, `-vFS=`) shares PowerShell's parameter token, which ends at symbols such as `[` and `.` (`-fprog.awk` reaches gawk as `-fprog` and `.awk`). Every attached value except a plain word is therefore inserted quoted (`-F':'`, `-vFS='[[:space:]]+'`, `-f'prog.awk'`). When the typed word is already split there (`-F[`, `-vFS=[`), only the text PowerShell replaces is emitted (`-F[<TAB>` gives `-F'[[:space:]]+'`); after colon syntax (`-F:`) no insertion yields one argument, so the completer offers nothing.

The completer also supports:

- attached short-value forms such as `-fscript.awk`, `-F,`, and `-lname`
- long `--option=value` forms when the option allows equals syntax

Path completions extend the text the user typed: an empty word lists the current directory by name (never as absolute paths), a trailing separator (`.\`, `sub\`, `..\`) lists that directory's children, and a rooted prefix keeps the drive. Only local directories are enumerated: a UNC path in either slash spelling (`\\host\share`, `//host/share`, the bare host `//host` included) or a path on a network drive is echoed unchanged and never looked up. A UNC word in a slot with no path completion of its own (the program text, or an operand before it) is echoed too, so PowerShell's own file completion never looks the host up.

## Key completion behaviors / supported values

### Option completion

The completer suggests:

- `--` as an explicit end-of-options marker
- short options such as `-f`, `-F`, `-v`, `-e`, `-E`, `-i`, `-l`, `-L`, `-p`, `-o`, `-d`, and `-D` (all 29 case-distinct pairs are offered; the menu is deduplicated ordinally)
- long options such as `--file`, `--field-separator`, `--assign`, `--source`, `--exec`, `--include`, `--load`, `--lint`, `--profile`, `--pretty-print`, `--dump-variables`, and the remaining help-validated gawk options
- minimal safe long-option abbreviations when a long option has a unique prefix

A typed single-dash word is matched case-sensitively, so `-V`, `-C`, `-S`, `-I`, `-P`, `-O` and `-n` complete only to themselves and never to their case twins; a typed `--` word keeps case-insensitive prefix matching.

### Output-file option behavior

For `-d`, `-D`, `-o`, and `-p`, the optional file value is completed only in the forms the script models as valid:

- attached short forms such as `-pprofile.out`
- `--long=value` forms such as `--profile=profile.out`

Those options are intentionally not treated as taking a separate next-token value.

### Program-source vs trailing arguments

The script intentionally distinguishes the program-source slot from later positional arguments:

- before any program source exists, the first positional token is treated as awk program text or source and does not get file completion
- after program source has been provided explicitly or already consumed positionally, later tokens can complete as assignments and/or input files
- once assignment syntax is no longer allowed, positional completion falls back to input-file path completion only

### Local load-extension discovery

gawk resolves a bare `--load` name only through its effective `AWKLIBPATH`: `$env:AWKLIBPATH` when set, otherwise a compiled-in default. That default can name the builder's machine (the scoop mingw build reports `d:/usr/lib/gawk/ext-4.1`), so a bare name fails there with `cannot open shared library` even though the DLL ships with the install. For `-l` / `--load`, the completer therefore:

- reads the effective search path once from the resolved gawk (`gawk 'BEGIN { print ENVIRON["AWKLIBPATH"] }'`, bounded to 5 s), adds `$env:AWKLIBPATH`, and maps msys POSIX entries such as `/usr/lib/gawk` under the directory that holds `usr\bin\gawk.exe` (Git for Windows)
- scans those directories plus the install's extension directories: the resolved executable (a scoop `.shim` target or symlink is followed first) is expected at `<prefix>\bin\gawk.exe`, and `<prefix>\lib\gawk` plus any `<prefix>\lib\gawk\ext-<API>` directory is scanned
- offers a bare name (`filefuncs`) for a library on the search path, and the full path without the suffix (`<dir>\filefuncs`, which gawk loads directly) for an install-local library that is not; a path value also matches on its extension name, so `--load fil<TAB>` finds it, and it is quoted when it contains a space or metacharacter
- caches the list for the session, keyed by the resolved executable and `$env:AWKLIBPATH`, so changing the variable takes effect on the next Tab

Discovered files are limited to local library files with extensions such as `.dll`, `.so`, `.dylib`, and `.bundle`; the executable's own `bin` directory is never scanned and names beginning with `lib`, `msys`, or `cyg` are skipped, so runtime DLLs are not offered as extensions.

When no gawk executable is found, a static list of the extensions gawk ships (`filefuncs`, `fnmatch`, `fork`, `inplace`, `intdiv`, `ordchr`, `readdir`, `readfile`, `revoutput`, `revtwoway`, `rwarray`, `time`) is offered instead.

## Dependencies or external command expectations

The completer works best when a local `gawk` or `awk` executable is available on `PATH`.

If an executable is found:

- `--help` is used to validate which options are available locally
- its effective `AWKLIBPATH` is read and nearby extension directories are scanned for `--load` value suggestions (only when a `--load` value is completed)

If no executable is found, the embedded metadata still provides static option and value completion, but help validation and install-local extension discovery are unavailable.

All completion data is local. The script does not make network calls.

## Usage / loading example

Dot-source the script:

```powershell
. .\gawk_completer.ps1
```

Example completion scenarios:

```powershell
gawk --<TAB>
gawk --file=.<TAB>
gawk -F <TAB>
gawk --lint=<TAB>
gawk --load <TAB>
gawk -v <TAB>
gawk -f .\script.awk FS=<TAB>
gawk -f .\script.awk .\in<TAB>
gawk -E .\script.awk .\in<TAB>
```

## Limitations / notes

- The completer is intentionally single-command and option-oriented; it does not implement a subcommand tree because gawk does not use one.
- Long-option abbreviation suggestions are conservative: the parser accepts any uniquely resolvable long prefix, but the menu only offers the minimal unique abbreviation plus the full long option.
- Before program source is known, the first positional token is treated as the awk program slot, so the completer intentionally avoids guessing file paths there.
- `--load` suggestions are local-only. They come from libraries found on gawk's effective `AWKLIBPATH` and in nearby install directories (or a static list when gawk is absent); the script does not search remote package sources or arbitrary system inventories.
- Help-based option filtering depends on the general shape of `gawk --help`. If that output changes significantly, the script falls back to the embedded definitions.
- `gawk -F,` with the cursor right after the comma is never handed to a native completer by the engine (the trailing comma is a parse error), so nothing can be offered there; `gawk -F, '{print $1}' <TAB>` works.
