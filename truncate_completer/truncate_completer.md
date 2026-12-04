# truncate completer

## What it completes / overview

truncate_completer.ps1 registers a standalone native PowerShell completer for truncate and truncate.exe.

It is a help-driven completer with a static fallback for file truncation. The script exposes the command's option catalog and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-c`
- `--no-create`
- `-o`
- `--io-blocks`
- `-r`
- `--reference`
- `-s`
- `--size`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'truncate', 'truncate.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Truncate -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\truncate_completer\truncate_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is asked only of the first `truncate` application on the PATH (functions, aliases and `.cmd`/`.bat` batch files are never run), with standard input closed, one 3-second deadline over output and exit, and a 256 KB output cap; a child that hangs or floods is killed with its process tree. Standard error is discarded and a non-zero exit is a failure, so a diagnostic such as `error: cannot interpret --x` never replaces the fallback. Only option declaration rows (an indented line starting with the option spellings) are read, so prose or a note that mentions another option does not add it.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- The option that owns a separate value is read from the words before the cursor, so `truncate -s 1<TAB> file` completes the value, not a file. A value slot that matches no listed value keeps the whole typed word, so PowerShell's filename fallback cannot put a file in it.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. Only a local file system directory is listed: a typed path in a UNC location (`\\server\share\` or `//server/share/`), on a mapped network drive or under another provider is echoed back as typed (the whole word, text after the cursor included), so neither the completer nor PowerShell's own file completion touches it. A bare drive (`truncate -r C:`) lists that drive's current directory. After a `--` (quoted or not) every word is an operand, so `truncate -- -` completes `.\-flag` instead of options.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- The cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-r`, `--reference`: filesystem paths
- `-s`, `--size`: `1` (listed as `<size>`, an editable example), the six modifier forms `+1M`, `-1M`, `'<1M'`, `'>1M'`, `/1M`, `%1M` (`<` and `>` are PowerShell operators, so those two are emitted quoted) and the unit ladder `1K`, `1M`, `1G` (powers of 1024) and `1KB`, `1MB`, `1GB` (powers of 1000)
- the option that owns a value slot is the command element before the cursor, so `truncate -s 1M file.txt` with the cursor inside `1M` still completes sizes, and a leading `-` in the slot (`truncate -s -`) stays in the SIZE slot instead of switching to the option catalog

## Representative validation scenarios

```powershell
truncate -
truncate --
truncate --size 
truncate --size=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--size` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the file truncation workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
