# join completer

## What it completes / overview

join_completer.ps1 registers a standalone native PowerShell completer for join and join.exe.

It is a help-driven completer with a static fallback for the relational join workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-a`
- `-e`
- `-i`
- `--ignore-case`
- `-j`
- `-2`
- `-o`
- `-t`
- `-v`
- `-1`
- `--check-order`
- `--nocheck-order`
- `--header`
- `-z`
- `--zero-terminated`
- `--help`
- `--version`
- `-k`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'join', 'join.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Join -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\join_completer\join_completer.ps1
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
- Value-bearing options complete their documented values in the separate form (`-a 1`), the attached forms (`--opt=value` and the short `-a1`, `-t,`) and for a partially typed value; the option is the command element before the cursor, so editing mid-line keeps the value slot. A `<placeholder>` entry describes only the empty slot and disappears once a real character is typed, leaving the concrete candidates (`1`, `2`, `3` for fields; `,`, `;`, `:`, `|`, tab for `-t`; `auto`, `0` for `-o`). Quoted values are matched bare and re-quoted, and the separators PowerShell would split on (`,`, `;`, `|`) are offered single-quoted, as is `:` in the attached short form (`-t':'`, `-t=':'`), since a bare `-t:` is a PowerShell parameter waiting for an argument. See the table below.
- A value slot belongs to its option even when the typed prefix matches nothing: `join -a ma` echoes `ma` back (the whole word, text right of the cursor included) instead of letting PowerShell offer `map.txt`, since only `1` or `2` is valid there. The owner is the option still waiting for a value among the words before the cursor, so a word that is itself an option's value never owns a slot: in `join -e -a ma` the `-a` is `-e`'s string and `ma` completes as a file.
- A `<placeholder>` (`<char>`, `<field>`, `<empty>`, `<format>`) is inserted as a quoted literal to edit (`'<field>'`, or in the quote you typed), never as bare `<` redirection.
- A settled `--` that is not itself an option's value (`join -t -- ...` keeps `--` as the separator) ends option parsing: later words complete only as files, so `join -- --he` offers dash-leading files as `.\--he...` rather than `--help`.
- Only option-table rows are harvested from the help, so the GNU trailer `E.g., use "sort -k 1b,1" ...` no longer injects a `-k` option.
- A single-dash word made only of known value-less short flags (`-iz`) is treated as a getopt cluster and completed by appending each remaining boolean flag.
- The current-token regex accepts an unterminated quote (ASCII or typographic, with doubled quotes and backtick escapes inside), so `join "my file` completes `"my file.txt"`. A quoted word is read with the PowerShell tokenizer.
- File names are left bare only when they hold no PowerShell metacharacter (whitespace, `$`, `&`, `;`, `,`, `(`, `{`, quotes, backtick, ...); otherwise they are quoted in the quote the user typed, single quotes by default, with that quote style's escaping. A bare name starting with a dash (`-x.txt`) gets a `.\` prefix so PowerShell does not read it as a parameter, and a typed directory part (`.\`, `../`, `C:`) is kept exactly as typed.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- The current word is located by rebasing the cursor to the command's start offset, so completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it. The echo is the whole word, text right of the cursor included, because PowerShell replaces all of it.
- Help is read only from an installed `join` application, so a `join.ps1` script, function or alias of that name is never run on Tab. The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-a`, `-v`: `1`, `2`
- `-1`, `-2`, `-j`: `1`, `2`, `3`, `<field>`
- `-e`: `<empty>`
- `-o`: `auto`, `0`, `<format>`
- `-t`: `,`, `;`, `:`, `|`, `` "`t" ``, `<char>`

## Representative validation scenarios

```powershell
join -
join --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the relational join workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
