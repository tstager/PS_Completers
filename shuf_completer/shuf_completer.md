# shuf completer

## What it completes / overview

shuf_completer.ps1 registers a standalone native PowerShell completer for shuf and shuf.exe.

It is a help-driven completer with a static fallback for the shuf workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-e`
- `-i`
- `--echo`
- `--input-range`
- `-n`
- `--head-count`
- `-o`
- `--output`
- `--random-source`
- `-r`
- `--repeat`
- `-z`
- `--zero-terminated`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'shuf', 'shuf.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Shuf -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\shuf_completer\shuf_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. Only a run that exits with status 0 is trusted, and only its option declaration column is read (an indented line that starts with the option spellings, each of which may carry a value placeholder after one space, as in `-n, --head-count <COUNT>`), so a diagnostic or a prose line that mentions an option never becomes a candidate. The static fallback list is used when the tool is not installed or its help yields no declaration. The description text of each declaration line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below. The value slot is read from the words left of the cursor, so `shuf -n 2| tail` still completes the count, and a typed value that matches no example (`shuf -n 2`) is kept as typed rather than replaced by file names; an attached one keeps its quote (`shuf --input-range='a b` keeps `--input-range='a b'` as one argument). The word after a value option is that option's value even when it starts with a dash (`shuf -n -` offers no option names).
- A settled `--` (quoted or not) ends option parsing: later words are operands (`shuf -- -` offers `.\-name` files), and `-n` after `--` is an operand, not an option waiting for a value.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated. A word whose value starts with two slashes in any mix is a UNC path, a bare host included (`\\server`, `//server`, `\\server\share`, `/\server\share`, or the backtick-escaped `` `/`/server ``), and is recognised before the word is split; it, a mapped network drive and another provider are never tested or enumerated. The whole word under the cursor (also with the cursor inside it) is offered back unchanged, so neither the completer nor PowerShell's own file completion reaches the share. A bare word's backtick escapes are undone the same way before the path is matched, so ``.`\al`` completes the same names as `.\al`.
- Help is read only from a resolved `shuf` application, never from a function, alias or script of the same name.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-i`, `--input-range`: the editable example `1-10` (the tooltip names the LO-HI slot)
- `-n`, `--head-count`: the editable example `10` (the tooltip names the COUNT slot)
- `-o`, `--output`, `--random-source`: filesystem paths

## Representative validation scenarios

```powershell
shuf -
shuf --
shuf --input-range 
shuf --input-range=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--input-range` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the shuf workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
