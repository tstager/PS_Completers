# false completer

## What it completes / overview

false_completer.ps1 registers a standalone native PowerShell completer for false and false.exe.

It is a help-driven completer with a static fallback for the no-op shell command. The script exposes the common help flags and otherwise stays quiet so it does not add unrelated fallback suggestions.

The completer covers:

- option-name suggestions for `--help` and `--version`
- a simple import-safe registration shape that can be loaded directly in PowerShell

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'false', 'false.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-False -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\false_completer\false_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is read only from a resolved `false` application, never from a function, alias or script of the same name.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Operand slots return nothing, so PowerShell's default filename completion applies.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- The word is matched by the value `false` receives: a quoted (`'--he`, `"--he`, typographic quotes included) or backtick-escaped prefix (a backtick anywhere in the word: `` `--he ``, `` -`-he ``, `` --he`l ``) is decoded without evaluation by parsing it as an argument of `false`, so it completes like the bare spelling, and a typed quote is kept on the candidate (`"--help"`).
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
false -
false --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots fall back to PowerShell's default filename completion
- the completer remains importable through `Import-CompleterScript`
