# basename completer

## What it completes / overview

basename_completer.ps1 registers a standalone native PowerShell completer for basename and basename.exe.

It is a help-driven completer with a static fallback for the basename path-splitting workflow. The script exposes a compact option catalog for common basename flags and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for common short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-a`
- `--multiple`
- `-s`
- `--suffix`
- `-z`
- `--zero`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'basename', 'basename.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Basename -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\basename_completer\basename_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is read only from a resolved `basename` application, never from a function, alias or script of the same name.
- Only a local file system directory is enumerated. On Windows a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share`, `/\server` or the backtick-escaped `` `\\server\share ``), a mapped network drive or another provider is echoed back whole, the text right of the cursor included, so neither the completer nor PowerShell's own file completion touches it and accepting the echo leaves the line unchanged. On Linux and macOS two leading slashes are not read as UNC, so `//usr` is treated as the path `/usr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- A `--` left of the cursor ends option parsing, quoted (`'--'`) or bare, unless it is the separate value of `-s`, of a flag cluster ending in `s` (`-as`) or of `--suffix` or an abbreviation of it (`--suf`). Later words, including dash-prefixed ones, complete as paths, and a dash-leading file name is anchored as `.\-name`. PowerShell itself calls no completer for a single-dash word after a bare `--` (`basename -- -sa`); after `'--'` it does.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-s`, `--suffix`: `<suffix>` as the menu label; accepting it inserts the example `.txt`, never the placeholder

## Representative validation scenarios

```powershell
basename -
basename --
basename --suffix 
basename --suffix=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--suffix` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the basename workflow and the option set surfaced in this repository's import-safe pattern.
- The implementation stays aligned with the repository's import-safe completer pattern.
