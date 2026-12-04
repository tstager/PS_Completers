# dirname completer

## What it completes / overview

dirname_completer.ps1 registers a standalone native PowerShell completer for dirname and dirname.exe.

It is a help-driven completer with a static fallback for the dirname path-splitting workflow. The script exposes a compact option catalog for common dirname flags and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for common short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-z`
- `--zero`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'dirname', 'dirname.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Dirname -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\dirname_completer\dirname_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is read only from a resolved `dirname` application, never from a function, alias or script of the same name.
- Only a local file system directory is enumerated. On Windows a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share`, `/\server` or the backtick-escaped `` `\\server\share ``), a mapped network drive or another provider is echoed back whole, the text right of the cursor included, so neither the completer nor PowerShell's own file completion touches it and accepting the echo leaves the line unchanged. On Linux and macOS two leading slashes are not read as UNC, so `//usr` is treated as the path `/usr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- A `--` left of the cursor ends the options, so later dash-leading words complete as file names (`dirname -- --he` offers `.\--heap.txt`-style names, not `--help`). A quoted `'--'` or `"--"` ends them too, since dirname receives `--` either way.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- Path candidates keep the directory part exactly as typed, including a leading `.\`, `./`, `..\` or `../` and its separator. A name typed with no directory that starts with a dash (`-` or U+2013-U+2015) is emitted as `.\-name` so PowerShell does not read it as a parameter.
- The current word is the command element whose extent contains the cursor, cut at the cursor, so completion works when the command is not the first statement on the line and an unterminated quoted operand such as `"my docs\c` stays one word instead of splitting at its space.
- Path completions keep the quote character the user typed, including the typographic quotes PowerShell accepts; a typed quoted word is read with the PowerShell tokenizer. An unquoted path stays bare unless it contains whitespace or a PowerShell metacharacter (`` { } ( ) ; , | & < > ' " ` $ @ # ``), in which case it is single-quoted. Single-quoted paths double every embedded single quote; double-quoted paths escape `` ` ``, `"`, `$` and the typographic double quotes with a backtick.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe and the tool lookup use `-ErrorAction Ignore` so a cold load adds nothing to `$Error`, even when dirname is not installed.

## Representative validation scenarios

```powershell
dirname -
dirname --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the dirname workflow and the option set surfaced in this repository's import-safe pattern.
- The implementation stays aligned with the repository's import-safe completer pattern.
