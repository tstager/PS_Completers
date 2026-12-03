# tac completer

## What it completes / overview

tac_completer.ps1 registers a standalone native PowerShell completer for tac and tac.exe.

It is a help-driven completer with a static fallback for file reversal. The script exposes the command's option catalog and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-b`
- `--before`
- `-r`
- `--regex`
- `-s`
- `--separator`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'tac', 'tac.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tac -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\tac_completer\tac_completer.ps1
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
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- Path completions are quoted when the name contains whitespace or an argument-mode metacharacter (`{ } ( ) ; , | & < > ' " `` ` `` $`, typographic quotes, or a leading `@` or `#`). Single quotes are used by default and embedded single quotes are doubled (`'its''s.txt'`); when the word was started with a double quote, double quotes are kept and `` ` ``, `"` and `$` are backtick-escaped (`"cost `$x.txt"`).
- A typed directory part such as `.\`, `./` or `..\` is kept exactly as typed. A name that starts with a dash (`-`, en dash, em dash or horizontal bar) and has no directory typed is offered as `.\-dash.txt`, so PowerShell does not parse it as a parameter.
- The current word is the command element under the cursor as the PowerShell parser sees it, so an unterminated quote is one word running to the cursor (`'sub dir` completes `sub dir\`), doubled quotes are decoded, and completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it.
- The value slot and a committed `--` are read from the words left of the cursor, so `tac -s <Tab> file` still completes the separator. After a standalone `--` (other than the separator's own value) every word is an operand: `tac -- --h` completes the file `.\--help.txt`.
- Help is read only from the resolved `tac` application, with standard input closed, a 3-second deadline and a 256 KB output cap; a tool that hangs, floods or fails leaves the static fallback in place for 60 seconds, after which help is asked again; a successful parse is kept for the session. The cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-s`, `--separator`: free text. The menu shows `<string>` and accepting it inserts the editable example `','`; any other typed separator is echoed back, so a file name is never offered in its place.

## Representative validation scenarios

```powershell
tac -
tac --
tac --separator 
tac --separator=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--separator` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the reverse-line workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
