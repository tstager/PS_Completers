# sha256sum completer

## What it completes / overview

sha256sum_completer.ps1 registers a standalone native PowerShell completer for sha256sum and sha256sum.exe.

It is a help-driven completer with a static fallback for the SHA-256 checksum utility workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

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
Register-ArgumentCompleter -Native -CommandName 'sha256sum', 'sha256sum.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Sha256sum -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\sha256sum_completer\sha256sum_completer.ps1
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
- Verify mode is on when another word on the line (before any `--`) is `-c`, a short cluster containing `c`, or `--check` or an unambiguous abbreviation of it. The tool rejects the hash-output options there, so `-c`/`--check`, `--tag`, `-z`/`--zero`, `-b`/`--binary` and `-t`/`--text` are not offered (`sha256sum --check --ta` offers nothing).
- A settled `--` (quoted or not) ends option parsing: later words complete only as files, so `sha256sum -- --ch` offers `.\--check.txt` rather than `--check`, and a dash-leading file is offered as `.\-name`.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- A path is inserted in the quote the user typed. PowerShell reads `'` and the typographic quotes U+2018-U+201B as single quotes and `"` and U+201C-U+201E as double quotes, so a typed word that opens with any of them is read by the PowerShell tokenizer, which drops the quote and undoes its escapes. With no quote typed, a path that contains whitespace, an argument-mode metacharacter (`{ } ( ) ; , | & < > ' " `` ` `` `$ @ #`) or a typographic quote is single-quoted. Inside single quotes every single-quote character, typographic ones included, is doubled, so `sha256sum it` completes to `'it''s.txt'` and a name with U+2019 doubles that character. Inside double quotes `` ` ``, `"`, `$` and U+201C-U+201E are backtick-escaped, so `sha256sum "a` completes to ``"a`$b.txt"``.
- The typed directory text is kept as typed, so a `.\` or `../` prefix and the typed separator survive. A name that starts with a dash (`-` or U+2013-U+2015) would be read by PowerShell as a parameter, so with no directory typed it gets the current-directory prefix: `sha256sum ` completes `-dash.txt` as `.\-dash.txt`.
- Missing or protected folders are probed with `-ErrorAction Ignore`, so path completion adds nothing to `$Error`.
- The current word is cut from the command element under the cursor, so completion works when the command is not the first statement on the line and an unterminated quoted word containing spaces stays one word.
- Only a local file system directory is enumerated. A word whose value starts with two slashes in any mix is a UNC path, a bare host included (`\\server`, `//server`, `\\server\share`, `/\server\share`, or the backtick-escaped `` `/`/server ``), and is recognised before the word is split; it, a mapped network drive and another provider are never tested or enumerated. The whole word under the cursor (also with the cursor inside it) is offered back unchanged, so neither the completer nor PowerShell's own file completion reaches the share. A bare word's backtick escapes are undone the same way before the path is matched, so ``.`\al`` completes the same names as `.\al`.
- Help is read only from a resolved `sha256sum` application, never from a function, alias or script of the same name.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
sha256sum -
sha256sum --
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the SHA-256 checksum utility workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
