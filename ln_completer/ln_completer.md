# ln completer

## What it completes / overview

ln_completer.ps1 registers a standalone native PowerShell completer for ln and ln.exe.

It is a help-driven completer with a static fallback for the link creator workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-t`
- `--backup`
- `-b`
- `-d`
- `-F`
- `--directory`
- `-f`
- `--force`
- `-i`
- `--interactive`
- `-L`
- `--logical`
- `-n`
- `--no-dereference`
- `-P`
- `--physical`
- `-r`
- `--relative`
- `-s`
- `--symbolic`
- `-S`
- `--suffix`
- `--target-directory`
- `-T`
- `--no-target-directory`
- `-v`
- `--verbose`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'ln', 'ln.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Ln -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\ln_completer\ln_completer.ps1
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
- The option waiting for a value is read from the arguments that end before the cursor, so `ln -S ^ target` still offers the suffixes. A value slot keeps a typed word that matches nothing (echoed unchanged, text right of the cursor included) rather than letting PowerShell's filename fallback offer a regular file.
- A settled `--` that is not itself an option's value ends option parsing: later words complete only as files, and a dash-leading file is offered as `.\-name`.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it. The echo is the whole word, text right of the cursor included, because PowerShell replaces all of it.
- Help is read only from an installed `ln` application, so a `ln.ps1` script, function or alias of that name is never run on Tab. The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `--backup=`: `none`, `off`, `numbered`, `t`, `existing`, `nil`, `simple`, `never` (attached form only; `--backup[=CONTROL]` takes an optional argument, so `ln --backup none` would read `none` as TARGET)
- `-S`, `--suffix`: `~`, `<suffix>`. Both are inserted quoted in the separate form (`-S '~'`, `-S '<suffix>'`, or in the quote you typed): a bare `<suffix>` is redirection, and a bare `~` reaches ln as your home directory. The attached `--suffix=~` stays bare, since PowerShell expands only a word that starts with `~`.
- `-t`, `--target-directory`: directories only, typed `ProviderContainer` (ln rejects a file there with "target is not a directory"); with no matching directory the typed word is echoed, so no regular file is offered

## Representative validation scenarios

```powershell
ln -
ln --
ln --backup 
ln --backup=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--backup=` shows its documented values; `--backup ` (space-separated) falls through to path completion like `-b `, because ln does not accept a CONTROL word there
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the link creator workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
