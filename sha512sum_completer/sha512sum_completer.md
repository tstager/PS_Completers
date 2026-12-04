# sha512sum completer

## What it completes / overview

sha512sum_completer.ps1 registers a standalone native PowerShell completer for sha512sum and sha512sum.exe.

It is a help-driven completer with a static fallback for the sha512sum workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-b`
- `--binary`
- `-c`
- `--check`
- `--tag`
- `-t`
- `--text`
- `-z`
- `--zero`
- `--ignore-missing`
- `--quiet`
- `--status`
- `--strict`
- `-w`
- `--warn`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'sha512sum', 'sha512sum.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Sha512sum -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\sha512sum_completer\sha512sum_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. Only a run that exits with status 0 is trusted, and only its option declaration column is read (an indented line that starts with the option spellings, such as `  -b, --binary   read in binary mode`, each of which may carry a value placeholder after one space), so a diagnostic or a prose line that mentions an option never becomes a candidate. The static fallback list is used when the tool is not installed or its help yields no declaration. The description text of each declaration line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped; hidden and system entries are included (`Get-ChildItem -Force`) so a typed prefix never drops candidates the empty slot offered.
- An unquoted path with spaces (`sha512sum C:\Program Files\cor`) is already two arguments, and PowerShell replaces only the last one, so that word is completed on its own and never re-joined with the words before it. Quote the path (`'C:\Program Files\cor`) to complete it as one argument.
- A settled `--` (quoted or not) ends option parsing: later words complete only as files, so `sha512sum -- -` offers `.\-name` files rather than flags, and a `-c` after `--` is a file name, not verify mode.
- Path candidates stay bare only when no quote was typed and the name has no PowerShell metacharacter (whitespace, `{ } ( ) ; , | & < > ' " $ @ #`, the backtick or a typographic quote). Otherwise they are quoted in the quote the user typed (ASCII or typographic, single by default), with embedded single quotes doubled inside single quotes and the backtick, `"` and `$` backtick-escaped inside double quotes. A typed quoted word is read with the PowerShell tokenizer, so `'it''s` matches `it's.txt`. A name starting with a dash (`-` or U+2013 to U+2015) also needs quoting, since a bare word starting with a dash parses as a parameter.
- Path candidates keep the directory part exactly as typed, including a leading `.\` or `./` and its separator. A dash-leading name typed without a directory is emitted as `.\-name`, as PowerShell's own file completion does.
- After `-c`/`--check` (or a cluster containing `c`) the operand is a checksum manifest, so files named `SHA512SUMS`, `*.sha512`, `*.sum`, `*.txt` and similar are listed first with a manifest tooltip.
- A single-dash word made only of known short flags (`-cw`) is treated as a getopt cluster and completed by appending each remaining short flag (`-cwz`, `-cwh`, ...).
- The current word is cut from the command element at the cursor (the parser keeps an unterminated quoted word as one element), so completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated. A word whose value starts with two slashes in any mix is a UNC path, a bare host included (`\\server`, `//server`, `\\server\share`, `/\server\share`, or the backtick-escaped `` `/`/server ``), and is recognised before the word is split; it, a mapped network drive and another provider are never tested or enumerated. The whole word under the cursor (also with the cursor inside it) is offered back unchanged, so neither the completer nor PowerShell's own file completion reaches the share. A bare word's backtick escapes are undone the same way before the path is matched, so ``.`\al`` completes the same names as `.\al`.
- Help is read only from a resolved `sha512sum` application, never from a function, alias or script of the same name.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
sha512sum -
sha512sum --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the sha512sum workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
