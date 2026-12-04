# base64 completer

## What it completes / overview

base64_completer.ps1 registers a standalone native PowerShell completer for base64 and base64.exe.

It is a help-driven completer with a static fallback for the base64 encoding workflow. The script exposes a compact option catalog for common base64 flags and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for common short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-d`
- `--decode`
- `-i`
- `--ignore-garbage`
- `-w`
- `--wrap`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'base64', 'base64.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Base64 -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\base64_completer\base64_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is read only from a resolved `base64` application, never from a function, alias or script of the same name.
- Only a local file system directory is enumerated. On Windows a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share`, `/\server` or the backtick-escaped `` `\\server\share ``), a mapped network drive or another provider is echoed back whole, the text right of the cursor included, so neither the completer nor PowerShell's own file completion touches it and accepting the echo leaves the line unchanged. On Linux and macOS two leading slashes are not read as UNC, so `//usr` is treated as the path `/usr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. The documented `-` (read standard input) leads the empty operand slot and is offered for a bare `-` word ahead of the options.
- The parsed option set is seeded with the static list, so a lossy help parse can add spellings but never lose them, and the harvest lookahead accepts `]`/`)` so uutils' `decode data [alias: -D]` contributes `-D`.
- A single-dash word made only of known short flags (`-di`) is treated as a cluster and completed by appending each remaining flag; a cluster that already holds the value-taking `-w` is complete. A cluster ending in `-w` (`-diw`) leaves the `-w` value pending, so the next word completes the widths.
- A `--` left of the cursor (bare or quoted, since base64 receives `--` either way) ends option parsing: later words, including dash-leading ones, complete as operands (`-` and paths), never as options or option values. A `--` given as the separate value of a pending `-w` is that option's argument, not the terminator.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- A separate-form value slot belongs to the word that ends before the cursor, not the line's last word, so editing `base64 -w  file.txt` with the cursor in the gap still offers the `-w` values.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-w`, `--wrap`: `0`, `64`, `76`

## Representative validation scenarios

```powershell
base64 -
base64 --
base64 --wrap 
base64 --wrap=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--wrap` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the base64 workflow and the option set surfaced in this repository's import-safe pattern.
- The implementation stays aligned with the repository's import-safe completer pattern.
