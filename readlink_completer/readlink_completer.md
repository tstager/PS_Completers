# readlink completer

## What it completes / overview

readlink_completer.ps1 registers a standalone native PowerShell completer for readlink and readlink.exe.

It is a help-driven completer with a static fallback for the resolver for symbolic links workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-f`
- `--canonicalize`
- `-e`
- `--canonicalize-existing`
- `-m`
- `--canonicalize-missing`
- `-n`
- `--no-newline`
- `-q`
- `--quiet`
- `-s`
- `--silent`
- `-v`
- `--verbose`
- `-z`
- `--zero`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'readlink', 'readlink.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Readlink -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\readlink_completer\readlink_completer.ps1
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
- After a committed `--` (bare or quoted) every word is an operand: `readlink -- --q` completes a file named `--q...` (offered as `.\--q...`) instead of the `--quiet` option.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. Hidden and system entries are included, so dot-directories such as `.git` and the Windows compatibility junctions readlink is meant to resolve (for example `C:\Users\<name>\Cookies`) are offered alongside ordinary entries.
- The current word is the command element whose extent contains the cursor, taken from the PowerShell parser rather than a whitespace split, so completion works when the command is not the first statement on the line. An unterminated quote (`readlink "C:\Users\<name>\My Doc`) is one element running to the cursor, so the whole typed path is completed rather than its last space-separated fragment.
- The typed word is read through the PowerShell parser, so doubled quotes and backtick escapes in it resolve to the real name before the directory is listed (`'apos''` finds `apos's`).
- Path completions keep the quote style the user typed, with the typographic quotes counted as PowerShell counts them (U+2018-U+201B single, U+201C-U+201E double). A single-quoted path doubles every single-quote character, typographic ones included; a double-quoted path backtick-escapes `` ` ``, `"`, `$` and U+201C-U+201E. An unquoted path stays bare unless it contains whitespace, a typographic quote or any of `` { } ( ) ; , | & < > ' " ` $ @ # ``, in which case it is single-quoted (`'semi;x\'`, `` 'tick`x\' ``, `'C:\$Recycle.Bin\'`).
- Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it. The echo is the whole word, text right of the cursor included, because PowerShell replaces all of it.
- Help is read only from an installed `readlink` application, so a `readlink.ps1` script, function or alias of that name is never run on Tab. The help invocation pipes `$null` into the tool so it cannot wait on standard input. The cache probe, the tool lookup and the directory listing all use `-ErrorAction Ignore`, so a cold load, a missing tool or an unreadable directory (such as the `My Documents` junction) adds nothing to `$Error`.

## Representative validation scenarios

```powershell
readlink -
readlink --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the resolver for symbolic links workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
