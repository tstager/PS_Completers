# cut completer

## What it completes / overview

cut_completer.ps1 registers a standalone native PowerShell completer for cut and cut.exe.

It is a help-driven completer with a static fallback for the byte/character field extractor workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-b`
- `--bytes`
- `-c`
- `--characters`
- `-d`
- `--delimiter`
- `-f`
- `--fields`
- `-s`
- `-n`
- `--complement`
- `--only-delimited`
- `--output-delimiter`
- `-z`
- `--zero-terminated`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'cut', 'cut.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Cut -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\cut_completer\cut_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip. Only indented lines that start with an option are read, and the scan stops at the next section heading, so the LIST legend (`-M`) and the Examples lines (`-f1`) never enter the catalog.
- Help is read only from a resolved `cut` application, never from a function, alias or script of the same name.
- Only a local file system directory is enumerated. On Windows a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share`, `/\server` or the backtick-escaped `` `\\server\share ``), a mapped network drive or another provider is echoed back whole, the text right of the cursor included, so neither the completer nor PowerShell's own file completion touches it and accepting the echo leaves the line unchanged. On Linux and macOS two leading slashes are not read as UNC, so `//usr` is treated as the path `/usr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- The value slot and the end of options are read only from the words left of the cursor, so `cut --bytes | README.md` still offers `<list>`. A `--` that is not an option's value ends the options: later words get no option names or values (`cut -- -f ` completes files, not `<list>`). Earlier words are read by the value cut receives, so a quoted `'--'` or `'-f'` acts like the bare word.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is the CommandAst element that contains the cursor, cut at the cursor, so completion works mid-line and when the command is not the first statement on the line. An unterminated quote is one element running to the cursor, so `cut 'my d` completes `my dir`, not `d`.
- A path is inserted in the quote the user typed. PowerShell reads `'` and the typographic quotes U+2018-U+201B as single quotes and `"` and U+201C-U+201E as double quotes, so a typed word that opens with any of them is read by the PowerShell tokenizer, which drops the quote and undoes its escapes. With no quote typed, a path that contains whitespace, an argument-mode metacharacter (`{ } ( ) ; , | & < > ' " `` ` `` `$ @ #`) or a typographic quote is single-quoted. Inside single quotes every single-quote character, typographic ones included, is doubled, so `cut it` completes to `'it''s.txt'`. Inside double quotes `` ` ``, `"`, `$` and U+201C-U+201E are backtick-escaped, so `cut "a` completes to ``"a`$b.txt"``. An attached path value (`--opt=value`) is quoted as one whole word.
- The directory part of a typed path is kept exactly as typed, so `cut .\s` and `cut ./s` keep their `.\` or `./` prefix and separator. A name that starts with `-` or a Unicode dash (U+2013-U+2015) and has no directory typed gets the `.\` prefix, as PowerShell's own file completion does, so it is not parsed as a parameter.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-b`, `--bytes`, `-c`, `--characters`, `-f`, `--fields`: `<list>` (inserts the example `1-3`)
- `-d`, `--delimiter`: `<delim>` (inserts the quoted example `','`)
- `--output-delimiter`: `<string>` (inserts the quoted example `','`)

Each `<...>` metavariable is only the menu label: a bare `<word>` reparses as a redirection, so accepting it inserts the editable example instead.

## Representative validation scenarios

```powershell
cut -
cut --
cut --bytes 
cut --bytes=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--bytes` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the byte/character field extractor workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
