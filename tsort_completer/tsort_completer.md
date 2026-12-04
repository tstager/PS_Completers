# tsort completer

## What it completes / overview

tsort_completer.ps1 registers a standalone native PowerShell completer for tsort and tsort.exe.

It is a help-driven completer with a static fallback for topological sort. The script exposes the command's option catalog and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'tsort', 'tsort.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tsort -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\tsort_completer\tsort_completer.ps1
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
- Option names are read only from declaration rows of the help (an indented line starting with the option spellings), so prose or a note that mentions another option does not add it.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. After a `--` (quoted or not) every word is an operand, so `tsort -- -` completes `.\-flag` instead of options.
- Only local folders are listed. A UNC path in any spelling, a bare host included (`\\server`, `//server`, `\\server\share\`, `//server/share/`, or the backtick-escaped `` `/`/server ``), is recognised from the word's value before the word is split. It, a mapped network drive or a non-filesystem provider path (`HKLM:\`) is never tested or enumerated: the whole typed word (also with the cursor inside it) is offered back unchanged, so neither the completer nor PowerShell's filename fallback reaches the share.
- A bare word with backtick escapes (``tsort Fixture` W``) is decoded by the tokenizer like a quoted one, so it completes `'Fixture Worker'`.
- The current word is the text of the parser's command element that contains the cursor, cut at the cursor, so completion works when the command is not the first statement on the line. An unterminated quote is one element running to the cursor, so `tsort "some fi` completes `"some file.txt"` instead of matching the fragment after the space.
- Path completions keep the quote character the user typed, including the typographic quotes PowerShell accepts (U+2018-U+201B as single quotes, U+201C-U+201E as double quotes). A word opened with a quote is read by the PowerShell tokenizer. Inside a double quote they escape `` ` ``, `"`, `$` and U+201C-U+201E with a backtick; inside a single quote they double every single-quote character. Unquoted names that contain whitespace, an argument-mode metacharacter (`{ } ( ) ; , | & < > ' " ` $ @ #`) or a typographic quote are single-quoted.
- Path completions keep the directory part exactly as typed, so `.\`, `./`, `..\` and `../` prefixes survive with their separator. A name with no typed directory that starts with `-` or U+2013-U+2015 gets the current-directory prefix (`.\-dash.txt`) so PowerShell does not read it as a parameter.
- Help is read only from a resolved `tsort` application, never from a function, alias or script of the same name.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
tsort -
tsort --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the topological sort workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
