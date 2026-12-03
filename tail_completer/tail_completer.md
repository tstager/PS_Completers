# tail completer

## What it completes / overview

tail_completer.ps1 registers a standalone native PowerShell completer for tail and tail.exe.

It is a help-driven completer with a static fallback for the file tail preview workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-c`
- `--bytes`
- `-f`
- `--follow`
- `-F`
- `--retry`
- `-n`
- `--lines`
- `--max-unchanged-stats`
- `--pid`
- `-q`
- `--quiet`
- `--silent`
- `-s`
- `--sleep-interval`
- `-v`
- `--verbose`
- `-z`
- `--zero-terminated`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'tail', 'tail.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tail -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\tail_completer\tail_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. Hidden and system entries (dotfile logs, `.git\`) are included, matching PowerShell's own filesystem completion. The directory part is kept exactly as typed and only the leaf is completed, so `.\.g` completes to `.\.git\` and `./lo` to `./logs\`. A name starting with a dash gets a `.\` prefix (`.\-dash.txt`) so PowerShell does not read it as a parameter. Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it.
- The value slot is decided by the word before the cursor, not the last word on the line, so editing mid-line (`tail -n <Tab> -f x.log`) still offers the option's values.
- A value slot owns its word: a typed value with no matching suggestion (`tail -n 1`) is echoed back, so a file such as `1sample` is never offered as the count.
- After a standalone `--` (other than a separate option value) every word is an operand: `tail -- --he` completes the file `.\--help.txt`, not the `--help` option.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Help is read only from the resolved `tail` application, with standard input closed, a 3-second deadline and a 256 KB output cap; a tool that hangs, floods or fails leaves the static fallback in place for 60 seconds, after which help is asked again; a successful parse is kept for the session. The cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-c`, `--bytes`, `-n`, `--lines`: listed as `<num>` and `+<num>`, which insert the editable examples `10` and `+10` (a `<num>` placeholder would not parse: PowerShell reads a leading `<` as redirection). Once a digit is typed the examples step aside and the typed number is echoed.
- `-f`, `--follow`: `name`, `descriptor`, attached form only (`--follow=name`, `-f=name`). The value is optional, so in the separate form (`tail --follow <Tab>`) the next word is a FILE and completes as a path.
- `--max-unchanged-stats`: listed as `<number>`, inserts the editable example `5` (the default)
- `--pid`: ids of running processes
- `-s`, `--sleep-interval`: `1`, `5`

## Representative validation scenarios

```powershell
tail -
tail --
tail --bytes 
tail --bytes=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--bytes` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the file tail preview workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
