# realpath completer

## What it completes / overview

realpath_completer.ps1 registers a standalone native PowerShell completer for realpath and realpath.exe.

It is a help-driven completer with a static fallback for the canonical path resolver workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-e`
- `--canonicalize-existing`
- `-m`
- `--canonicalize-missing`
- `-L`
- `--logical`
- `-P`
- `--physical`
- `-q`
- `--quiet`
- `--relative-to`
- `--relative-base`
- `-s`
- `--strip`
- `--no-symlinks`
- `-z`
- `--zero`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'realpath', 'realpath.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Realpath -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\realpath_completer\realpath_completer.ps1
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
- After a committed `--` (bare or quoted) every word is an operand: `realpath -- --q` completes a file named `--q...` (offered as `.\--q...`) instead of the `--quiet` option, and `--relative-to=` is no longer a value slot. A `--` written as the value of `--relative-to` or `--relative-base` does not end the options.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. Directories are returned as `ProviderContainer` in operand and option-value slots alike.
- Typed text is read as PowerShell reads it, without evaluating it: quotes are dropped and backtick escapes resolved, so a bare `` my` d `` looks up `my d...`, and a quoted `'--relative-to'` still selects that option's value slot.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it. The echo is the whole word, text right of the cursor included, because PowerShell replaces all of it.
- Help is read only from an installed `realpath` application, so a `realpath.ps1` script, function or alias of that name is never run on Tab. The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `--relative-to`, `--relative-base`: filesystem paths

## Representative validation scenarios

```powershell
realpath -
realpath --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the canonical path resolver workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
