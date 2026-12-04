# ptx completer

## What it completes / overview

ptx_completer.ps1 registers a standalone native PowerShell completer for ptx and ptx.exe.

It is a help-driven completer with a static fallback for the ptx workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`; `--format` is accepted by that build but not listed there):

- `-G`
- `-A`
- `--auto-reference`
- `--traditional`
- `-F`
- `--flag-truncation`
- `-M`
- `--macro-name`
- `-O`
- `--format`
- `-R`
- `--right-side-refs`
- `-w`
- `-S`
- `--sentence-regexp`
- `-T`
- `-W`
- `--word-regexp`
- `-b`
- `--break-file`
- `-f`
- `--ignore-case`
- `-g`
- `--gap-size`
- `-i`
- `--ignore-file`
- `-o`
- `--only-file`
- `-r`
- `--references`
- `-t`
- `--typeset-mode`
- `--width`
- `-h`
- `--help`
- `-V`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'ptx', 'ptx.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Ptx -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\ptx_completer\ptx_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list holding the options listed above is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below. The option that owns a value slot is the last argument ending before the word being completed, so later arguments do not change it (`ptx --width 80 tail` with the cursor inside `80` still offers widths).
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it. The echo is the whole word, text right of the cursor included, because PowerShell replaces all of it.
- A `<placeholder>` value is inserted as a quoted literal to edit (`'<regexp>'`, or in the quote you typed), never as bare `<` redirection; the menu still shows it unquoted.
- Help is read only from an installed `ptx` application, so a `ptx.ps1` script, function or alias of that name is never run on Tab. The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-F`, `--flag-truncation`, `-M`, `--macro-name`: `<string>`
- `-S`, `--sentence-regexp`, `-W`, `--word-regexp`: `<regexp>`
- `-b`, `--break-file`, `-i`, `--ignore-file`, `-o`, `--only-file`: filesystem paths
- `-g`, `--gap-size`: `1`, `2`, `3` (default `3`)
- `-w`, `--width`: `72` (default), `80`, `100` (the `-t` default), `132`

The `<string>` and `<regexp>` placeholders are offered only while the value is empty. Once a value is typed in any non-path value slot, the completer returns only the values that match it and no longer falls through to its own path completion. When nothing matches, PowerShell's built-in filesystem fallback applies as it does for any empty result.

## Representative validation scenarios

```powershell
ptx -
ptx --
ptx --flag-truncation 
ptx --flag-truncation=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--flag-truncation` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the ptx workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
