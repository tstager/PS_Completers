# sha384sum completer

## What it completes / overview

sha384sum_completer.ps1 registers a standalone native PowerShell completer for sha384sum and sha384sum.exe.

It is a help-driven completer with a static fallback for the sha384sum workflow. The script exposes the command's option catalog from the installed build, then falls back to filesystem path completion for operand slots.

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
Register-ArgumentCompleter -Native -CommandName 'sha384sum', 'sha384sum.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Sha384sum -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\sha384sum_completer\sha384sum_completer.ps1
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
- Verify mode is on when another word on the line (before any `--`) is `-c`, a short cluster containing `c`, or `--check` or an unambiguous abbreviation of it. The tool rejects the hash-output options there, so `-c`/`--check`, `--tag`, `-z`/`--zero`, `-b`/`--binary` and `-t`/`--text` are not offered (`sha384sum --check --ta` offers nothing).
- A settled `--` (quoted or not) ends option parsing: later words complete only as files, so `sha384sum -- --ch` offers `.\--check.txt` rather than `--check`. A bare name that starts with a dash (`-`, U+2013-U+2015) is offered as `.\-name`, so it is never read as a parameter.
- A typed opening quote is read the way PowerShell reads it: the typographic quotes U+2018-U+201B open a single-quoted word and U+201C-U+201E a double-quoted one, so `READ` typed after a U+2018 quote completes `'README.txt'`.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. A word of `.`, `..` or `~` (or one ending in a `..` segment) lists that directory's entries with the typed prefix kept, such as `..\name`; a trailing `.` after a separator is a name prefix, so `.\.` lists the dotfiles. Completions keep the quote the user typed (single quotes by default, with `'` doubled; double quotes escape `` ` ``, `"` and `$` with a backtick), and a bare word is quoted only when it holds whitespace or a PowerShell metacharacter such as `$`, `'` or `;`. A `~` path that has to be quoted is emitted with the home directory spelled out, because PowerShell expands `~` only in an unquoted argument.
- The current word is the command element under the cursor, so an unterminated quoted word holding spaces (`'sp a`) stays one word, and completion works when the command is not the first statement on the line.
- Only a local file system directory is enumerated. A word whose value starts with two slashes in any mix is a UNC path, a bare host included (`\\server`, `//server`, `\\server\share`, `/\server\share`, or the backtick-escaped `` `/`/server ``), and is recognised before the word is split; it, a mapped network drive and another provider are never tested or enumerated. The whole word under the cursor (also with the cursor inside it) is offered back unchanged, so neither the completer nor PowerShell's own file completion reaches the share. A bare word's backtick escapes are undone the same way before the path is matched, so ``.`\al`` completes the same names as `.\al`.
- Help is read only from a resolved `sha384sum` application, never from a function, alias or script of the same name.
- The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
sha384sum -
sha384sum --
sha384sum ..
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- operand slots offer filesystem completion, and `..` lists the parent directory as `..\name`
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the sha384sum workflow and the option set surfaced by the installed build.
- The implementation stays aligned with the repository's import-safe completer pattern.
