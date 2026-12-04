# printenv completer

## What it completes / overview

printenv_completer.ps1 registers a standalone native PowerShell completer for printenv and printenv.exe.

It is a help-driven completer with a static fallback for environment-variable inspection. The script exposes the common option catalog and offers environment-variable names discovered from the current PowerShell process.

The completer covers:

- option-name suggestions for the supported short and long flags
- environment-variable name completion for operand slots
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-0`
- `--null`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'printenv', 'printenv.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Printenv -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\printenv_completer\printenv_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Operand slots complete environment-variable names from the current PowerShell process, matched by prefix (an empty slot lists them all). A name containing whitespace or PowerShell metacharacters, or starting with a dash (`-`, U+2013-U+2015), is inserted as one quoted literal argument, in the quote the user typed (single quotes by default), so PowerShell does not read it as a parameter. The tooltip is the fixed text `Environment variable.`: variable values never appear in the menu. Filenames are not offered: when no variable matches, the completer returns `$null`, which stops PowerShell's filename fallback.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
printenv -
printenv --
printenv PA
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `PA` offers environment-variable names such as `PATH`, each with the tooltip `Environment variable.` and never its value
- the completer remains importable through `Import-CompleterScript`
