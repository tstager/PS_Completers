# listdlls completer

## What it completes / overview

`listdlls_completer.ps1` registers a native PowerShell completer for `listdlls`, `listdlls.exe`, `Listdlls`, and `Listdlls.exe`.

The implementation is static-first with light safe runtime hints:

- it uses a static switch catalog and never starts Listdlls: asking it for help would mean passing `-accepteula` (accepting the Sysinternals EULA on your behalf) or meeting the first-run EULA prompt
- it adds local process-name hints for the positional `processname|pid` slot, and PID hints once the typed prefix is numeric
- it offers the DLL file names in the system directory (System32) for the `-d dllname` slot

## Registration and command names

- Registers with `Register-ArgumentCompleter -Native`
- Command names: `listdlls`, `listdlls.exe`, `Listdlls`, `Listdlls.exe`
- The file enables `Set-StrictMode -Version 2.0`

Load it with:

```powershell
. .\listdlls_completer.ps1
```

## How completion works

### Static switch catalog

The completer seeds these switches:

- `-r`
- `-v`
- `-u`
- `-d`
- `-accepteula`
- `-nobanner`
- `-?`
- `/?`
- `--help`

`-accepteula` and `-nobanner` are accepted by Listdlls v3.2 but never printed by its help. The tooltips are the catalog's own descriptions; no help text is read at runtime.

### Positional process hints

For the default `processname|pid` form, the completer uses `Get-Process` and a short-lived cache to surface:

- process names, sorted, when the typed prefix is empty or non-numeric
- process IDs, numerically sorted, only when the typed prefix is all digits (PIDs 0 and 4 are omitted because Listdlls cannot open them)

A process name is inserted as one literal argument: single-quoted when it contains whitespace or a PowerShell metacharacter (`$`, `;`, `#`, quotes and so on), or kept in the quote you typed with that quote's escaping. The menu shows the raw name.

Arguments before the cursor are read from the parser's command elements by their literal value, and the word under the cursor runs to the cursor, so a space inside an open quote (`-d "paper a`) stays part of the word. That word is matched by its decoded value: either quote style (typographic quotes included), `''` doubling and backtick escapes are undone by the tokenizer without evaluating anything, and a match is re-quoted in the quote style you opened with.

### DLL names for `-d`

For `-d`, the completer lists the `*.dll` file names in the system directory (`[Environment]::SystemDirectory`, normally `C:\Windows\System32`). The list is read from disk on the first `-d` Tab and cached for 300 seconds. No process is started and no running process is inspected.

- matching is a case-insensitive prefix match on the file name
- each tooltip shows the full path
- if you typed an opening quote (`'` or `"`), the results keep that quote; names that contain whitespace or PowerShell metacharacters are single-quoted
- if nothing matches, or the directory cannot be read, the completer falls back to `<dll-name>` (empty word) or echoes the typed value, which suppresses the filesystem fallback

## Key completion behaviors / supported values

### Root completion

At `listdlls ` the completer offers:

- relevant switches (including `-?`, `/?` and `--help` while nothing else has been typed)
- local process names (PIDs appear once you type a digit)

The `<dll-name>` placeholder is only offered in the real `-d` value slot, since a DLL name is not a legal bare operand.

### Context-sensitive switch handling

Modelled on the two usage forms `listdlls [-r] [-v | -u] [processname|pid]` and `listdlls [-r] [-v] [-d dllname]`:

- `-v` and `-u` are mutually exclusive: once one is present the other is hidden
- once `-d` or `-u` is in use, the other is hidden because `-u` does not apply to the DLL-search form
- once a positional process target is supplied, `-d` is no longer suggested
- help aliases are limited to the initial position

### `-d dllname`

`listdlls -d ker` returns the matching System32 DLL names, for example `kernel32.dll`, `KernelBase.dll` and `kerberos.dll`. Listdlls itself also accepts a partial name such as `kernel32`, so you can stop typing early.

## Dependencies or external command expectations

- `Get-Process` is used for local process hints
- Listdlls itself is never started during completion
- the `*.dll` file names in the system directory are enumerated for `-d` (a passive directory read, cached for 300 s)

## Usage / loading example

```powershell
. .\listdlls_completer.ps1

# Example completions
# listdlls <TAB>
# listdlls -<TAB>
# listdlls -d <TAB>
# listdlls note<TAB>
```

## Validation notes

Validated with `pwsh -NoProfile` and `TabExpansion2` for both bare and `.exe` command names.

## Limitations / notes

- The completer does not walk the modules loaded by running processes (that takes seconds); `-d` names come from System32 only, so DLLs loaded from other folders must be typed.
- Process hints are local-only and short-lived.
