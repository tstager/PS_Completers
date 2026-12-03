# link completer

## What it completes / overview

link_completer.ps1 registers a standalone native PowerShell completer for link and link.exe.

It is a static-first completer for filesystem link creation. The script exposes the common help flags and then falls back to filesystem path completion for both source and destination operands.

The completer covers:

- option-name suggestions for `--help` and `--version`
- file and directory operand completion for both link arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'link', 'link.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Link -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\link_completer\link_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Tokens that begin with `-` return `ParameterName` suggestions, until a settled `--` ends option parsing: after it every word is a FILE, so `link -- --he` completes dash-leading files (as `.\--he...`) instead of `--help`.
- Non-switch operand slots use filesystem path completion so common file and directory inputs resolve naturally. A typed word is matched by its value: quotes and backtick escapes (`park` pl`) are decoded before matching.
- link takes exactly two operands (FILE1 FILE2). Once both are settled the completer offers no further paths and echoes a typed word unchanged. At an empty position it returns a null result, which PowerShell 7.7 and later read as "no completions", so no files are listed; before 7.7 an empty position cannot be stopped without inserting text, and PowerShell's own filename fallback still lists files there.

## Representative validation scenarios

```powershell
link -
link .\
```

Expected behavior:

- `link -` shows the supported options
- `link .\` offers local filesystem path suggestions
- the completer remains importable through `Import-CompleterScript`
