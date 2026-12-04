# shred completer

## What it completes / overview

shred_completer.ps1 registers a standalone native PowerShell completer for shred and shred.exe.

It is a help-driven completer with a static fallback for the secure file overwrite workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-f`
- `--force`
- `-n`
- `--iterations`
- `--random-source`
- `-s`
- `--size`
- `-u`
- `--remove`
- `-v`
- `--verbose`
- `-x`
- `--exact`
- `-z`
- `--zero`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'shred', 'shred.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Shred -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\shred_completer\shred_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. Only a run that exits with status 0 is trusted, and only its option declaration column is read (an indented line that starts with the option spellings, each of which may carry a value placeholder after one space, as in `-n, --iterations <NUMBER>`), so a diagnostic or a prose line that mentions an option never becomes a candidate. The static fallback list is used when the tool is not installed or its help yields no declaration. The description text of each declaration line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below. The value slot is read from the words left of the cursor, so `shred -n 3| tail` still completes the pass count. A typed value that matches no example (`shred -n 5`) is kept as typed rather than replaced by file names; an attached one keeps its quote (`shred --size='x y` keeps `--size='x y'` as one argument). The word after `-n`, `-s` or `--random-source` is that option's value even when it starts with a dash (`shred -n -` offers no option names).
- `--remove[=HOW]` takes its mode only in the attached form: `--remove=` completes the modes, and a separate word after `--remove` is a file.
- A settled `--` (quoted or not) ends option parsing: later words complete only as files (`shred -- -` offers `.\-name` files), and `-n` after `--` is a file name, not an option waiting for a value.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is the command element under the cursor, taken from the parser and cut at the cursor, so completion works when the command is not the first statement on the line. An unclosed quoted word (`shred "with s`) is one element running to the cursor, so a path with a space is matched whole and emitted quoted.
- PowerShell replaces an unclosed quoted word up to the end of the line, and the words typed after the cursor inside it (`shred "fi| rest`) belong to that same file name. No candidate can keep them inside the name, and closing the quote before them would turn them into another file to overwrite, so the completer offers nothing there. The rest of the current word after the cursor with no whitespace in between (`shred "it's|.txt`) is replaced, as for any other word.
- The typed word is unquoted by the PowerShell parser (`'it''s` matches `it's.txt`, `` with` s `` matches `with space`); a bare word that does not parse, such as `it's`, is taken as typed, so it matches `it's.txt` too. A candidate keeps the kind of quote the user typed; a bare word that needs quoting (whitespace, `{ } ( ) ; , | & < > ' " `` ` `` $ @ #` or a typographic quote) is single-quoted. Single-quote characters (`'` and U+2018-U+201B) are doubled inside single quotes; `` ` ``, `"`, `$` and U+201C-U+201E are backtick-escaped inside double quotes.
- Only a local file system directory is enumerated. A word whose value starts with two slashes in any mix is a UNC path, a bare host included (`\\server`, `//server`, `\\server\share`, `/\server\share`, or the backtick-escaped `` `/`/server ``), and is recognised before the word is split; it, a mapped network drive and another provider are never tested or enumerated. The whole word under the cursor (also with the cursor inside it) is offered back unchanged, so neither the completer nor PowerShell's own file completion reaches the share. A bare word's backtick escapes are undone the same way before the path is matched, so ``.`\al`` completes the same names as `.\al`.
- Help is read only from a resolved `shred` application, never from a function, alias or script of the same name.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe, the tool lookup and the folder listing use `-ErrorAction Ignore` so a missing tool or folder adds nothing to `$Error`.

## Option values

- `-n`, `--iterations`: `3` (the tooltip names the N slot)
- `--random-source`: filesystem paths
- `-s`, `--size`: `1K`, `1M`, `1G` (the tooltip names the SIZE slot and its suffixes)
- `--remove=`: `unlink`, `wipe`, `wipesync` (attached form only)

## Representative validation scenarios

```powershell
shred -
shred --
shred --iterations 
shred --iterations=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--iterations` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the secure file overwrite workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
