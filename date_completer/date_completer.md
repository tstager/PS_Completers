# date completer

## What it completes / overview

date_completer.ps1 registers a standalone native PowerShell completer for date and date.exe.

It is a help-driven completer with a static fallback for the date/time formatter workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-d`
- `--date`
- `--debug`
- `-f`
- `--file`
- `-I`
- `--iso-8601`
- `-R`
- `--rfc-email`
- `--rfc-3339`
- `-r`
- `--reference`
- `-s`
- `--set`
- `-u`
- `--utc`
- `--universal`
- `--help`
- `--version`
- `--resolution`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'date', 'date.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Date -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\date_completer\date_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is read only from a resolved `date` application, never from a function, alias or script of the same name.
- Only a local file system directory is enumerated. On Windows a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share`, `/\server` or the backtick-escaped `` `\\server\share ``), a mapped network drive or another provider is echoed back whole, the text right of the cursor included, so neither the completer nor PowerShell's own file completion touches it and accepting the echo leaves the line unchanged. On Linux and macOS two leading slashes are not read as UNC, so `//usr` is treated as the path `/usr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Only the option column at the head of a help line is harvested, and candidates matching `^-\d` are rejected, so the timezone offsets that `date --help` prints inside its examples (`-04`, `-0400`, `-0600`) are never mistaken for options.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion, and each result keeps its own `ProviderContainer`/`ProviderItem` type. See the table below.
- `-I` / `--iso-8601` declare an *optional* argument, which getopt only accepts attached, so only `-Iseconds` and `--iso-8601=seconds` are offered; GNU date refuses the separate form `date -I seconds`, which is therefore never suggested.
- The value slot and the end of options are read only from the words left of the cursor, so `date --date to| --utc` still offers `today` and `tomorrow`. A `--` that is not an option's value ends the options: later words get no option names or values (`date -- --he` offers matching file names such as `.\--heap.txt`, not `--help`). Earlier words are read by the value date receives, so a quoted `'--'` or `"--date"` acts like the bare word. The `=` form is recognised only for long options, so `-I=s` is not completed (the valid spelling is `-Is`).
- A `+FORMAT` operand completes the interpreted sequences (`+%Y`, `+%Y-%m-%d`, ...), preserving whatever has already been typed. The specifier list and its tooltips are parsed from the same cached help text (GNU's two-space `%X  description` lines and uutils' markdown table), with a static 46-entry table as the fallback.
- Padding flags (`-`, `_`, `0`, `+`, `^`, `#`), a field width and an `E`/`O` modifier typed after `%` are kept in front of the specifier, so `date +%-` offers `+%-d`, `+%-H`, ... rather than appending a second `%`.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. `.` and `..` list that directory. The typed directory part (`.\`, `./`, `..\`, `sub/`) is kept exactly as typed, and a relative name starting with a dash gets the current-directory prefix (`.\-dash.txt`) so it is not parsed as a parameter; attached forms (`--file=-dash.txt`) are left as is.
- The current word is the command element under the cursor, so an in-progress quoted path (unterminated, with spaces or doubled quotes) stays one word, and completion works when the command is not the first statement on the line. A word opened with a quote (ASCII or typographic) is read by the PowerShell tokenizer.
- Path candidates stay bare only when they hold no whitespace or PowerShell metacharacter (`{ } ( ) ; , | & < > ' " $ @ #`, a backtick or a typographic quote); otherwise they are quoted in the quote the user typed (single by default), with that quote style's escapes, so `a$b.txt`, `it's.txt` or `comma,x.txt` each insert as one literal argument. Attached forms quote only the value (`--file='sp ace.txt'`), and the list text stays the plain name.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-d`, `--date`: `now`, `today`, `yesterday`, `tomorrow`
- `-f`, `--file`, `-r`, `--reference`: filesystem paths
- `-I`, `--iso-8601`: `date`, `hours`, `minutes`, `seconds`, `ns` (attached form only: `-Idate`, `--iso-8601=date`)
- `--rfc-3339`: `date`, `seconds`, `ns`
- `-s`, `--set`: `<string>` as the menu label; accepting it inserts the quoted example `'12:00'`, never the placeholder
- `+FORMAT`: the 46 interpreted sequences from `%%` through `%Z`, including `%:z`, `%::z` and `%:::z`

## Representative validation scenarios

```powershell
date -
date --
date --date 
date --date=
date +%
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--date` shows its documented values in both the separate and the attached form
- `date +%` offers every interpreted sequence as a `+%<spec>` token
- `date +%-` offers the same sequences with the flag kept (`+%-d`, `+%-H`, ...)
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the date/time formatter workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
