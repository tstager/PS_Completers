# takeown completer

## What it completes / overview

`takeown_completer.ps1` registers a standalone native PowerShell completer for `takeown` and `takeown.exe`.

It is a **static-first** completer because `takeown.exe /?` exposes a small, stable switch surface and only a few value-bearing slots need special handling.

The completer covers:

- slash-style switches from the documented help surface
- switch/value state transitions for:
  - `/S <system>`
  - `/U <[domain\]user>`
  - `/P [password]`
  - `/F <filename>`
  - `/D <Y|N>`
- local file and directory completion for `/F`
- real values only for `/S` and `/U` (current machine and user); `/P` is never completed
- UNC-safe echo for `/F` values that begin with two slashes in any mix (`\\`, `//`, `/\`)

Placeholders such as `<user>` or `<share>\<file>` are never inserted: PowerShell reads a leading `<` as redirection, so the accepted line would not parse. The expected form of a value is in the tooltip instead.

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName @('takeown', 'takeown.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Takeown -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\takeown_completer\takeown_completer.ps1
```

Both bare and `.exe` names are registered because native completion should work for either invocation form.

## Import-CompleterScript compatibility

The file keeps its top level compatible with `CompleterActions`:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or external command calls.

## How completion works

### 1. Static switch catalog

The completer lazily builds a small in-memory catalog for:

- `/S`
- `/U`
- `/P`
- `/F`
- `/A`
- `/R`
- `/D`
- `/SKIPSL`
- `/?`

That keeps the top level import-safe while still centralizing switch descriptions and the current machine and user suggestions.

### 2. Switch/value state machine

The completer routes suggestions by the actual slash-switch context:

- every switch not yet on the line is offered in any order (takeown accepts them in any order); the documented ordering shows up as list-item hints such as `/D  (requires /R)` and `/SKIPSL  (only with /R)`
- a fully typed value switch (`/S`, `/U`, `/P`, `/F`, `/D`) completes as the switch itself; its value slot opens after the following space
- `/P` takes an optional value, so a `/`-prefixed word in its value slot completes the next switch (`takeown /S s /U u /P /F`)
- `/D` values are only meaningful with `/R`; without it the slot returns an advisory
- `/?` is terminal; once present, no further real arguments are suggested
- takeown has no operand outside a value switch, so any other word (a path in any spelling, quoted, typographic-quoted or provider-qualified such as `FileSystem::\\host\share`) is echoed back as typed and PowerShell's own file completion never looks it up
- a value word led by `//` or `/\` is a UNC value, not the next switch: `takeown /S //host/share /F <Tab>` treats `/S` as set

A run-together word such as `/FC:\Wind` is split into the switch and a partial value and completes with the `/F` prefix kept; the completer does **not** invent `:`-attached forms such as `/S:server` or `/D:Y`. A completed run-together word earlier on the line counts the same way, so `takeown /Sfixture /F <Tab>` gets the same share-relative `/F` handling as `takeown /S fixture /F <Tab>`.

Words are read from the parsed command: an earlier word counts by its value (`'/S'` is `/S`), and a space inside an open quote (`/F "1sample `) stays part of the value being completed instead of starting a new switch slot.

### 3. Safe value handling

Value behavior by switch:

- `/S`
  - the current machine name only; a typed name that does not match is echoed back
  - no remote probing
- `/U`
  - the current user (`user` and `domain\user`) only; a typed name that does not match is echoed back
- `/P`
  - no completion at all: the slot returns a handled empty result, so a typed password is never echoed, replaced or offered a file name
  - never reads or inspects secrets
- `/D`
  - enum completion for `Y` and `N`; a typed value that does not match is echoed back
- a value slot with nothing to offer returns a handled empty result, so PowerShell's file completion does not fill it
- `/F`
  - local path completion for files and directories, including hidden and system items such as `C:\ProgramData`, `C:\Program Files\WindowsApps`, and `AppData`
  - paths containing whitespace, a quote character, or an argument-mode metacharacter (`$ & ( ) ; , { } | < > @ #`) are quoted in the quote you typed (single by default), e.g. `'C:\$Recycle.Bin\'`
  - a typed directory part such as `.\` or `../` is kept exactly as typed, and a relative name that starts with a dash is led with `.\` (e.g. `.\-dash.txt`) so PowerShell does not read it as a parameter
  - UNC values in any slash spelling (`\\host\share\`, `//host/share/` or `/\host\share\`) echo the typed path without enumerating remote shares; a mapped network drive or a non-FileSystem provider is not enumerated either, and the typed value is echoed back
  - once `/S` names a remote system, the slot takes the documented share-relative form (`MyShare\Acme*.doc`): the typed value is echoed and an empty slot offers nothing, instead of listing the local directory

## Usage examples

```powershell
takeown /
takeown.exe /
takeown /S 
takeown /S server /
takeown /S server /U domain\user /
takeown /F C:\Win
takeown /R /
takeown /R /D 
```

## Validation commands

Representative clean-session checks:

```powershell
pwsh -NoProfile -Command '
$file = ".\takeown_completer\takeown_completer.ps1"
$null = $tokens = $errors = $null
[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $file), [ref]$tokens, [ref]$errors) | Out-Null
"PARSE_ERRORS=$($errors.Count)"
. $file
"LOADED=ok"
'
```

```powershell
pwsh -NoProfile -Command '
Import-Module CompleterActions -Force
$file = Resolve-Path ".\takeown_completer\takeown_completer.ps1"
$imported = @(Import-CompleterScript -LiteralPath $file)
"IMPORTED=$($imported.Count)"
$imported | Select-Object CommandName, ParameterName, CompleterType
'
```

```powershell
pwsh -NoProfile -Command '
. .\takeown_completer\takeown_completer.ps1
foreach ($s in @(
    "takeown /",
    "takeown.exe /",
    "takeown /S ",
    "takeown /S server /",
    "takeown /S server /U domain\user /",
    "takeown /F C:\Win",
    "takeown /R /",
    "takeown /R /D "
)) {
    "INPUT=$s"
    (TabExpansion2 $s $s.Length).CompletionMatches |
        Select-Object -First 12 CompletionText, ResultType |
        Format-Table -AutoSize
    "---"
}
'
```

## Runtime quirks / notes

- `takeown.exe` documents `/?` as the real help form, and the completer treats it as terminal.
- `/P` accepts an optional password but should never surface sensitive data, so its slot offers nothing.
- `/F` may point at UNC paths, but the completer avoids probing remote systems and echoes the typed path instead.

## Limitations

- `/F` path completion is local-only for actual enumeration.
- UNC and share-relative paths are echoed as typed rather than discovered over the network.
- This change does not update `README.md`; repository integration for that row was intentionally left for the separate follow-up todo.
