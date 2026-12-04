# sum completer

## What it completes / overview

sum_completer.ps1 registers a standalone native PowerShell completer for sum and sum.exe.

It is a help-driven completer with a static fallback for checksum-style file summing. The script exposes the command's option catalog and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-r`
- `-s`
- `--sysv`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'sum', 'sum.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Sum -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\sum_completer\sum_completer.ps1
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
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it.
- After a standalone `--`, every word is an operand: `sum -- --h` completes the file `.\--help.txt`, not the `--help` option.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Help is read only from the resolved `sum` application, with standard input closed, a 3-second deadline and a 256 KB output cap; a tool that hangs, floods or fails leaves the static fallback in place for 60 seconds, after which help is asked again; a successful parse is kept for the session. The cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
sum -
sum --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the checksum summary workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
