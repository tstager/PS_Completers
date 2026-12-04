# pr completer

## What it completes / overview

pr_completer.ps1 registers a standalone native PowerShell completer for pr and pr.exe.

It is a help-driven completer with a static fallback for page-formatting workflows. The script exposes the common option catalog and offers placeholder or enum values for several option-bearing slots while also supporting filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- value suggestions for `--columns`, `--header`, `--indent`, `--length`, `--width`, `--separator`, and `--page-range`
- filesystem path completion for operand slots
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `--pages`
- `--columns`
- `-a`
- `--across`
- `-c`
- `--show-control-chars`
- `-d`
- `--double-space`
- `-D`
- `--date-format`
- `-e`
- `--expand-tabs`
- `-F`
- `-f`
- `--form-feed`
- `-h`
- `--header`
- `-i`
- `--output-tabs`
- `-J`
- `--join-lines`
- `-W`
- `--sep-string`
- `-l`
- `--length`
- `-t`
- `-m`
- `--merge`
- `-n`
- `--number-lines`
- `-N`
- `--first-line-number`
- `-o`
- `--indent`
- `-w`
- `-r`
- `--no-file-warnings`
- `-s`
- `--separator`
- `-S`
- `--omit-header`
- `-T`
- `--omit-pagination`
- `-v`
- `--show-nonprinting`
- `--width`
- `--page-width`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'pr', 'pr.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Pr -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\pr_completer\pr_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. Only the declaration column is read: a line indented by at most eight spaces that is a comma-separated list of switches, each with an optional value placeholder (`--header <STRING>`, `--separator[=CHAR]`), followed by a run of two spaces or the end of the line. Switch-shaped words in descriptions, examples, continuation lines and single-spaced prose never become options, and a multi-letter single-dash placeholder such as `-COLUMN` is not an option. The description text after the declaration becomes the completion tooltip.
- The static fallback list is used when the tool is not installed, when `--help` exits with a nonzero status (its output is a diagnostic, not the option table), or when no declaration is found.
- Words are read only to the left of the cursor, so editing a value mid-line (`pr --width 7| note.txt`) completes that value (`72`) exactly as at the end of the line.
- After a committed `--`, bare or quoted (`'--'`, `"--"`), every word is a FILE operand: no option names or option values are offered, and a dash-leading file completes (`pr -- -` gives `.\-dash.txt`). This follows the installed uutils `pr`, which ends its options at any `--`, even right after an option that needs a value (`pr -h -- note.txt` reports the missing header value). Checking for `--` never starts `pr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it. The echo is the whole word, text right of the cursor included, because PowerShell replaces all of it.
- A `<placeholder>` value is inserted as a quoted literal to edit (`'<cols>'`, or in the quote you typed), never as bare `<` redirection; the menu still shows it unquoted.
- Help is read only from an installed `pr` application, so a `pr.ps1` script, function or alias of that name is never run on Tab. The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `--pages`: `1`, `1:2`, `<first>[:<last>]` (`FIRST_PAGE[:LAST_PAGE]`, separate or attached form)
- `--columns`: `<n>`
- `-D`, `--date-format`: `<format>`
- `-e`, `--expand-tabs`, `-i`, `--output-tabs`, `-s`, `--separator`: `<char>`
- `-h`, `--header`: `<header>`
- `-l`, `--length`: `66`, `<lines>`
- `-n`, `--number-lines`: `<sep>`
- `-N`, `--first-line-number`: `<number>`
- `-o`, `--indent`: `<margin>`
- `-S`, `--sep-string`: `<string>`
- `-w`, `--width`, `-W`, `--page-width`: `72`, `<cols>`

Optional-argument options are build-aware. When the installed `pr` documents an option's argument as attached-only (GNU coreutils: `-s[CHAR], --separator[=CHAR]`, likewise `-e`/`--expand-tabs`, `-i`/`--output-tabs`, `-n`/`--number-lines`, `-S`/`--sep-string`), its values are offered only in the attached form (`--separator=`), because GNU `pr` parses a separate word as a FILE. In that slot the completer returns nothing, so the usual file completion applies. uutils coreutils documents them as `--separator [<char>]` and consumes a separate word as the value, so the separate form keeps its value hints there. The attached-only set is read from the same `--help` pass as the option names.

## Representative validation scenarios

```powershell
pr -
pr --
pr --columns 
pr --columns=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--columns` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`
