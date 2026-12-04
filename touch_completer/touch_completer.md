# touch completer

## What it completes / overview

touch_completer.ps1 registers a standalone native PowerShell completer for touch and touch.exe.

It is a help-driven completer with a static fallback for the file timestamp updater workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-c`
- `-h`
- `-a`
- `--no-create`
- `-d`
- `--date`
- `-f`
- `--no-dereference`
- `-m`
- `-r`
- `--reference`
- `-t`
- `--time`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'touch', 'touch.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Touch -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\touch_completer\touch_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is asked only of the first `touch` application on the PATH (functions and aliases are never run), with standard input closed, one 3-second deadline over output and exit, and a 256 KB output cap; a child that hangs or floods is killed with its process tree. Standard error is discarded and a non-zero exit is a failure, so a diagnostic such as `error: cannot interpret --x` never replaces the fallback. Only option declaration rows (an indented line starting with the option spellings) are read, so prose or a note that mentions another option does not add it.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- The option that owns a separate value is read from the words before the cursor, so `touch --date to<TAB> file` completes the value, not a file. A value slot that matches no listed value keeps the whole typed word, so PowerShell's filename fallback cannot put a file in it.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. After a `--` (quoted or not) every word is an operand, so `touch -- -` completes `.\-flag` instead of options.
- The current word is the parser's command element that contains the cursor, cut at the cursor, so completion works when the command is not the first statement on the line. An unterminated quote is one element, so `touch "C:\Program F` completes `C:\Program Files\` instead of splitting at the space.
- The typed word is read through the PowerShell parser (an open quote is closed first), so its quotes and that quote style's escapes are undone before the path is matched: `'it’’` matches `it’s smart.txt`.
- A path typed with an opening quote, typographic quotes (U+2018 to U+201E) included, is completed in that same quote character. A single-quoted completion doubles every single-quote character (`'` and U+2018 to U+201B); a double-quoted completion backtick-escapes `` ` ``, `"`, `$` and U+201C to U+201E. An unquoted path is single-quoted when it contains whitespace, any of `{ } ( ) ; , | & < > ' " `` ` `` $` or a typographic quote, or starts with `@` or `#`.
- The cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-d`, `--date`: `now`, `today`, `yesterday`, `tomorrow`
- `-r`, `--reference`: filesystem paths
- `-t`: an empty slot inserts the current time as an editable `CCYYMMDDhhmm` example (listed as `<stamp>`); a typed stamp is kept as it is
- `--time`: `access`, `atime`, `use`, `modify`, `mtime`

## Representative validation scenarios

```powershell
touch -
touch --
touch --date 
touch --date=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--date` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the file timestamp updater workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
