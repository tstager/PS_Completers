# uptime completer

## What it completes / overview

uptime_completer.ps1 registers a standalone native PowerShell completer for uptime and uptime.exe.

It is a help-driven completer with a static fallback for the uptime command surface. The script exposes the supported option catalog and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-s`
- `--since`
- `-p`
- `--pretty`
- `-h`
- `--help`
- `-V`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'uptime', 'uptime.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Uptime -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\uptime_completer\uptime_completer.ps1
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
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- A settled `--` ends option parsing: after it a dash-leading word is a file name, so `uptime -- --h` completes files (as `.\--h...`) instead of `--help`. A quoted `'--'` counts like a bare one.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Help is read only from the resolved Application, with standard input closed, a 3-second deadline and a 256 KB output cap. Only the first tool found on `PATH` is asked, once per attempt. A tool that hangs or floods is killed with its process tree; when the capture fails in any way (hang, flood, launch error, or output with no option in it, such as a non-zero exit with empty stdout), the static fallback is used for one minute before help is asked again. The cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
uptime -
uptime --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the core uptime option surface and the standard operand fallback.
- The implementation stays aligned with the repository's import-safe completer pattern.
