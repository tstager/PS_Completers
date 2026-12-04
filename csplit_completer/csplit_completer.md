# csplit completer

## What it completes / overview

csplit_completer.ps1 registers a standalone native PowerShell completer for csplit and csplit.exe.

It is a help-driven completer with a static fallback for the csplit file-splitting workflow. The script exposes a compact option catalog for common csplit flags, completes the FILE operand with filesystem paths and every later PATTERN operand with csplit's pattern grammar.

The completer covers:

- option-name suggestions for common short and long flags
- FILE operand completion (filesystem paths, plus `-` for standard input)
- PATTERN placeholders for every operand after FILE: `<INTEGER>`, `/REGEXP/`, `%REGEXP%`, `{INTEGER}` and `{*}`, filtered by the typed prefix. The placeholder is the menu label: `<INTEGER>` inserts the example `10`, `/REGEXP/` the example `/x/`, `%REGEXP%` the example `%x%`, `{INTEGER}` the quoted example `'{1}'` and `{*}` the quoted literal `'{*}'` (a bare `<word>` reparses as a redirection and a bare `{...}` as a script block). A typed UNC path or mapped network drive in a PATTERN slot is echoed back as typed, so PowerShell's own file completion does not enumerate it.
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-b`
- `--suffix-format`
- `-f`
- `--prefix`
- `-k`
- `--keep-files`
- `--suppress-matched`
- `-n`
- `--digits`
- `-s`
- `--quiet`
- `--silent`
- `-z`
- `--elide-empty-files`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'csplit', 'csplit.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Csplit -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\csplit_completer\csplit_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is read only from a resolved `csplit` application, never from a function, alias or script of the same name.
- Only a local file system directory is enumerated. On Windows a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share`, `/\server` or the backtick-escaped `` `\\server\share ``), a mapped network drive or another provider is echoed back whole, the text right of the cursor included, so neither the completer nor PowerShell's own file completion touches it and accepting the echo leaves the line unchanged. On Linux and macOS two leading slashes are not read as UNC, so `//usr` is treated as the path `/usr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- The operand index is counted from the command elements before the cursor (options and the separate-form value of `-b`/`-f`/`-n` are skipped). Settled words are classified by the value csplit receives, so a quoted `'--'` or `"-f"` counts like the bare word. The first `--` that is not such a value ends option parsing: every later word, including a dash-prefixed one, is an operand, so `csplit -- -f ` offers patterns after the FILE `-f`, and a bare `-` in the FILE slot is still offered as the stdin operand.
- The value slot is found from the word just before the cursor, so editing a value in the middle of a line (`csplit --suffix-format %0| FILE`) still offers its formats. Index 0 is FILE and uses filesystem path completion, with wildcard characters in the typed text escaped; index 1 and later are PATTERN slots and offer the pattern placeholders, so typing `/` narrows to `/REGEXP/` instead of listing the drive root. A bare `{` is a PowerShell parse error, so the engine never invokes the completer for `csplit FILE {`.
- The help-parse lookahead accepts an option name terminated by `]` or `)`, so uutils' `[aliases: -s, --silent]` fragment contributes `--silent`.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-b`, `--suffix-format`: `%02d`, `%03d`, `%d`
- `-f`, `--prefix`: `<prefix>` (inserts the default `xx`)
- `-n`, `--digits`: `<digits>` (inserts the default `2`)

## Representative validation scenarios

```powershell
csplit -
csplit --
csplit --suffix-format 
csplit --suffix-format=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--suffix-format` shows its documented values in both the separate and the attached form
- the FILE slot offers filesystem completion; `csplit FILE ` and `csplit FILE /` offer the pattern placeholders
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the csplit workflow and the option set surfaced in this repository's import-safe pattern.
- The implementation stays aligned with the repository's import-safe completer pattern.
