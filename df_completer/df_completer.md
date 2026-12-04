# df completer

## What it completes / overview

df_completer.ps1 registers a standalone native PowerShell completer for df and df.exe.

It is a help-driven completer with a static fallback for the disk space report workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-a`
- `--all`
- `-B`
- `--block-size`
- `-h`
- `--human-readable`
- `-H`
- `--si`
- `-i`
- `--inodes`
- `-k`
- `-l`
- `--local`
- `--no-sync`
- `--output`
- `-P`
- `--portability`
- `--sync`
- `--total`
- `-t`
- `--type`
- `-T`
- `--print-type`
- `-x`
- `--exclude-type`
- `-v`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'df', 'df.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Df -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\df_completer\df_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Help is read only from a resolved `df` application, never from a function, alias or script of the same name.
- Only a local file system directory is enumerated. On Windows a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share`, `/\server` or the backtick-escaped `` `\\server\share ``), a mapped network drive or another provider is echoed back whole, the text right of the cursor included, so neither the completer nor PowerShell's own file completion touches it and accepting the echo leaves the line unchanged. On Linux and macOS two leading slashes are not read as UNC, so `//usr` is treated as the path `/usr`.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. `-B`, `-t` and `-x` also complete the attached short spelling the help documents (`-BM`, `-tntfs`). Path-valued options use the script's own path completion. See the table below.
- `--output[=FIELD_LIST]` takes its argument only attached, so its fields are offered after `--output=` and never in the separate-word slot (`df --output source` would make `source` a file operand). FIELD_LIST is comma-separated: after a comma the next field is completed, the earlier fields are kept and fields already listed are skipped, since df rejects a repeated field.
- The value slot and the end of options are read only from the words left of the cursor, so `df --type nt| --total` still offers `ntfs`. A `--` that is not an option's value ends the options: later words get no option names or values (`df -- --he` offers matching file names, not `--help`). Earlier words are read by the value df receives, so a quoted `'--'` or `"--type"` acts like the bare word. The `=` form is recognised only for long options, so `-B=M` is not completed (the valid spelling is `-BM`).
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-B`, `--block-size`: `K`, `M`, `G`, `T`, `KB`, `MB`, `GB`, `1K`, `1M`
- `-t`, `--type`, `-x`, `--exclude-type`: `ntfs`, `fat32`, `exfat`, `refs`, `udf`, `vfat`
- `--output`: `source`, `fstype`, `itotal`, `iused`, `iavail`, `ipcent`, `size`, `used`, `avail`, `pcent`, `file`, `target`

## Representative validation scenarios

```powershell
df -
df --
df --block-size 
df --block-size=
df -BM
df --output=source,
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--block-size` shows its documented values in both the separate and the attached form
- `-BM` offers `-BM` and `-BMB`; `--output=source,` offers the remaining fields (`fstype`, `itotal`, ...)
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the disk space report workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
