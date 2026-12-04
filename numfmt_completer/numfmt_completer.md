# numfmt completer

## What it completes / overview

numfmt_completer.ps1 registers a standalone native PowerShell completer for numfmt and numfmt.exe.

It is a help-driven completer with a static fallback for number-formatting workflows. The script exposes the common option catalog and offers placeholder values for the main option-bearing slots.

The completer covers:

- option-name suggestions for the supported flags
- value suggestions for `--field`, `--format`, `--from`, `--to`, `--invalid`, `--round`, `--padding`, `--suffix`, `-d`/`--delimiter`, `--from-unit`, `--to-unit`, `--unit-separator` and the attached-only `--header=N`, in the separate form (`--to si`), the attached form (`--to=si`) and for a partially typed value (`--from a` -> `auto`)
- number-shaped placeholders (`1000`, `1K`, `1Ki`, `1M`, `<number>`) for the NUMBER operand slot; numfmt never takes a file, so no filesystem paths are offered
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `--debug`
- `-d`
- `--delimiter`
- `--field`
- `--format`
- `--from`
- `--from-unit`
- `--grouping`
- `--header`
- `--invalid`
- `--padding`
- `--round`
- `--suffix`
- `--to`
- `--to-unit`
- `-z`
- `--zero-terminated`
- `--unit-separator` (uutils)
- `-h`, `--help`
- `-V`, `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'numfmt', 'numfmt.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Numfmt -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\numfmt_completer\numfmt_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. Parsing stops at the first unindented line after the option table (`UNIT options:` in both the GNU and uutils help), so the field-range prose (`-M`) and GNU's examples (`-B1`, `-lh`) are not offered as options. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value sets are the full enumerations from the GNU 8.32 and uutils 0.11.0 help: `--round` up/down/from-zero/towards-zero/nearest, `--invalid` abort/fail/warn/ignore, `--from` none/auto/si/iec/iec-i, `--to` none/si/iec/iec-i (both builds reject `--to=auto`), `--format` `%f`, `%'f`, `%10f`, `%010f`, `%-10f`, `%.1f`, and `--field` in the N, N-, N-M, -M and - shapes. `-d` is mapped to `--delimiter`, and `--header[=N]` only takes its value attached, so `--header ` is followed by the operand placeholders.
- Tokens are taken from the raw command text up to the cursor because the PowerShell parser drops a bare `,` (`numfmt -d , `) from `CommandElements`; quoted values are matched on their bare text and re-quoted.
- Each value is inserted as one PowerShell literal: a value holding whitespace or an argument-mode metacharacter is single-quoted (`-d ';'`, `-d '|'`, `-d ','`, `--delimiter=';'`), or put in the quote the user typed, so a delimiter never ends the statement or starts a pipeline.
- `numfmt [OPTION]... [NUMBER]...` reads numbers or standard input, so the operand slot offers number placeholders filtered by the typed prefix instead of paths. A typed number that matches no placeholder (`numfmt 42`) is returned unchanged, so PowerShell does not fall back to file names. The same holds for every value slot: a value that matches no sample (`--padding 42`, `--suffix KB`, `--padding=4x`) is returned as typed. Placeholders such as `<number>` and `<N>` are single-quoted so accepting one never inserts a redirection operator.
- A `--` that is not the separate value of an option (`-d --` keeps it as the delimiter) ends option parsing: later words get only the operand placeholders, never option names or values. A quoted `'--'` or `"--"` reaches numfmt as `--` and ends option parsing the same way.
- The static fallback catalog, used when no `numfmt` is installed, lists the options above (`-d`/`--delimiter`, `--from-unit`, `--to-unit` and `--unit-separator` included).
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Help is read only from an installed `numfmt` application, so a `numfmt.ps1` script, function or alias of that name is never run on Tab. The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
numfmt -
numfmt --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `numfmt --to=` and `numfmt --to ` list none/si/iec/iec-i; `numfmt --round n` narrows to `nearest`
- `numfmt ` offers the number placeholders
- the completer remains importable through `Import-CompleterScript`
