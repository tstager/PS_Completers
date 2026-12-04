# dircolors completer

## What it completes / overview

dircolors_completer.ps1 registers a standalone native PowerShell completer for dircolors and dircolors.exe.

It is a help-driven completer with a static fallback for the dircolors color-definition workflow. The script exposes a compact option catalog for common dircolors flags and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for common short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-b`
- `--sh`
- `--bourne-shell`
- `-c`
- `--csh`
- `--c-shell`
- `-p`
- `--print-database`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'dircolors', 'dircolors.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Dircolors -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\dircolors_completer\dircolors_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is read only from a resolved `dircolors` application, never from a function, alias or script of the same name.
- Only a local file system directory is enumerated. On Windows a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share`, `/\server` or the backtick-escaped `` `\\server\share ``), a mapped network drive or another provider is echoed back whole, the text right of the cursor included, so neither the completer nor PowerShell's own file completion touches it and accepting the echo leaves the line unchanged. On Linux and macOS two leading slashes are not read as UNC, so `//usr` is treated as the path `/usr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- The static fallback holds the options listed above, each once.
- A `--` left of the cursor ends the options, so later dash-leading words complete as file names (`dircolors -- --he` offers `.\--heap.txt`-style names, not `--help`). A quoted `'--'` or `"--"` ends them too, since dircolors receives `--` either way.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is the whole PowerShell parser token under the cursor, the same span PowerShell replaces (rebased to the command's start offset, so completion works when the command is not the first statement on the line). Text typed after the cursor stays part of the word, so accepting a completion never deletes it; a mid-word cursor only gets candidates that extend the whole word. An unterminated quote is one word running to the end, spaces included, and its quotes and escapes are removed before matching (`'it''s` matches `it's.txt`). A single quote that opens mid-word and never closes is read literally when the rest of the word has no break in it, so the bareword `it's` matches `it's.txt` rather than `its*`; `it's b` stays one quoted word (`its b`). A mid-word double quote cannot be part of a file name, so `it"s` keeps PowerShell's reading and matches `its*`.
- Path completions keep the quote the user opened. With a double quote, `` ` ``, `"` and `$` are backtick-escaped. Otherwise a name containing whitespace, a quote, a backtick, or any of `{ } ( ) ; , | & < > $`, or starting with `@` or `#`, is single-quoted with embedded `'` doubled, so accepting `a;b.txt`, `c$d.txt` or `e(f).txt` cannot split the command or expand a variable.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the tool lookup, cache probe and folder listing use `-ErrorAction Ignore` so a cold load adds nothing to `$Error`, even when dircolors is not installed.

## Representative validation scenarios

```powershell
dircolors -
dircolors --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the dircolors workflow and the option set surfaced in this repository's import-safe pattern.
- The implementation stays aligned with the repository's import-safe completer pattern.
