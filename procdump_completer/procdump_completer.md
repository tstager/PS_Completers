# procdump completer

## What it completes / overview

`procdump_completer.ps1` registers a native PowerShell completer for `procdump` and `procdump.exe`.

It is intentionally static-first and placeholder-heavy because ProcDump exposes a wide, context-sensitive surface:

- dump-type switches
- trigger and threshold switches
- install / uninstall / launch-mode entry points
- counter, numeric, comment, and path values
- target process name or PID hints

## Registration and command names

- Registers with `Register-ArgumentCompleter -Native`
- Command names: `procdump`, `procdump.exe`
- The file enables `Set-StrictMode -Version 2.0`

Load it with:

```powershell
. .\procdump_completer.ps1
```

## How completion works

### Static switch catalog

The completer seeds the validated root surface, including:

- dump types such as `-mm`, `-ma`, `-mac`, `-mt`, `-mp`, `-mc`, `-md`, `-mk`
- trigger and threshold switches such as `-n`, `-s`, `-c`, `-cl`, `-cp`, `-m`, `-ml`, `-p`, `-pl`, `-f`, `-fx`, `-dc`, `-r`, `-at`, `-pt`
- exception and event switches such as `-e`, `-g`, `-b`, `-ld`, `-ud`, `-ct`, `-et`
- mode switches such as `-w`, `-x`, `-i`, `-u`, `-cancel`, `-accepteula`

### Context tracking

The completer tracks:

- whether ProcDump is in capture, install, uninstall, or `-x` launch mode, and restricts the offered switches accordingly: install mode offers only the fourteen switches v12.01's Install Usage lists beside `-i`, and uninstall mode offers none at all, because Uninstall Usage is literally `procdump.exe -u`
- whether the current slot is the value for a numeric/path/string switch
- when `-p` or `-pl` is waiting on counter path versus numeric threshold
- when `-e` is waiting for the optional first-chance `1`
- whether a capture target or dump path has already been supplied

Earlier words are the parser's elements, read by the value ProcDump receives, so a quoted comment with spaces (`-dc 'two words'`) is one value. `-r` takes an optional clone limit of 1 to 5: only such a count is consumed as its value, so in `procdump -r Dummy ` and `procdump -r Alp` the word after `-r` is the capture target.

### Local process hints

For capture targets and `-cancel`, the script uses `Get-Process` to build a short-lived cache of:

- process names
- process IDs

Everything else stays placeholder-driven.

## Key completion behaviors / supported values

### Root and switch completion

At `procdump ` and `procdump -`, the completer returns ProcDump-specific switches instead of filesystem fallback.

### Numeric and threshold slots

Representative examples:

- `-mc` -> hexadecimal mask samples plus `<hex-mask>`
- `-n` -> dump-count samples plus `<count>`
- `-s` -> second samples plus `<seconds>`
- `-c` / `-cl` -> CPU threshold samples plus `<cpu-percent>`
- `-cp` -> worker-count samples plus `<workers>`
- `-m` / `-ml` -> commit MB samples plus `<commit-mb>`
- `-r` -> clone concurrency samples plus `<concurrency>`
- `-at` -> timeout samples plus `<timeout-seconds>`

### Counter workflow

For `-p` and `-pl`:

- first value -> representative counter paths plus `<counter>`
- second value -> numeric threshold samples plus `<threshold>`

A counter path holds spaces and parentheses, so it is inserted single-quoted (`'\Process(*)\Handle Count'`), or in the quote the user typed; the menu shows the raw path.

### Free-form and path slots

Genuinely path-shaped slots are completed from the filesystem with
`[System.Management.Automation.CompletionCompleters]::CompleteFilename`, narrowed to
what the slot accepts, and fall back to their placeholder only when nothing matches:

- `-md` -> directories and `*.dll`
- `-i` and `-x` dump folder -> directories only
- `-x` image file -> directories and `*.exe`
- final capture dump file/folder slot -> directories and `*.dmp`

The remaining value slots are free text, not paths, so they stay placeholder-driven:

- `-f` / `-fx` filter text
- `-dc` dump comment

### Capture targets

At the capture target position, the completer offers:

- local process names
- local process IDs
- `<service-name>`, a menu label that inserts an empty quoted value (`''`) to fill in, since `<` is a PowerShell redirection; every other `<name>` placeholder works the same way, and after `-u` (uninstall) nothing is offered

A process name with spaces or PowerShell syntax (`Alpha Process`, `semi;colon`) is inserted as one single-quoted argument, or in the quote the user typed.

## Dependencies or external command expectations

- `Get-Process` is used for local target hints
- no live performance-counter enumeration is attempted
- path slots use the in-process `CompleteFilename` completer; no external command is run

## Usage / loading example

```powershell
. .\procdump_completer.ps1

# Example completions
# procdump <TAB>
# procdump -<TAB>
# procdump -p <TAB>
# procdump -mc <TAB>
# procdump pwsh <TAB>
```

## Validation notes

Validated with `pwsh -NoProfile` and `TabExpansion2` for both root and representative value contexts, including `-p <counter>`.

## Limitations / notes

- The completer prefers placeholders over live introspection everywhere except the path slots and the `Get-Process` target cache.
- Service names are not enumerated.
- Counter paths are representative samples, not discovered from the local machine.
