# unexpand completer

## What it completes / overview

unexpand_completer.ps1 registers a standalone native PowerShell completer for unexpand and unexpand.exe.

It is a help-driven completer with a static fallback for the unexpand command surface. The script exposes the supported option catalog and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-a`
- `--all`
- `--first-only`
- `-t`
- `--tabs`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'unexpand', 'unexpand.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Unexpand -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\unexpand_completer\unexpand_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the resolved `unexpand` binary's `--help` output, cached in script scope and keyed on that binary's path and last-write time. The binary is resolved again when `$env:PATH` changes or the cached file disappears, so switching between the uutils and GNU builds (or upgrading one in place) refreshes the option list on the next Tab. A static fallback list is used when the tool is not installed; it is keyed the same way, and a missing binary is looked up again at most every 30 seconds, so a later install, even on the unchanged PATH, replaces it. Only option declaration rows of the help (an indented line starting with the option spellings) are read, so a note that mentions another option does not add it. The description text of each help line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. The option that owns the slot is read from the words before the cursor, so `unexpand --tabs 4<TAB> input` still offers `4`. A typed value that matches nothing is offered back unchanged, so PowerShell's filename fallback cannot put a file in the slot. A bare tab list with a comma (`-t 4,`) is an array to PowerShell, which would replace only the text after the comma, so it gets no completion (a null result; PowerShell before 7.7 still falls back to file names there); a quoted list (`-t '4,`) completes.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. After a `--` (quoted or not) every word is an operand, so `unexpand -- -` completes `.\-flag` instead of options. A bare word with backtick escapes (``a` b``) is decoded like a quoted one and completes `'a b.txt'`.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-t`, `--tabs`: `4`, `8`, and `'4,8'` as an editable example of a comma-separated `<list>` (the notation stays in the tooltip)

## Representative validation scenarios

```powershell
unexpand -
unexpand --
unexpand --tabs 
unexpand --tabs=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--tabs` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the core unexpand option surface and the standard operand fallback.
- The implementation stays aligned with the repository's import-safe completer pattern.
