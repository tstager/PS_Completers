# test completer

## What it completes / overview

test_completer.ps1 registers a standalone native PowerShell completer for test and test.exe.

It is a **static** completer. `test(1)` has no help output by design: POSIX requires it to
treat `--help` and `--version` as ordinary nonempty STRINGs, and both installed builds answer
them with an empty stdout and exit 0. The operator catalog is therefore transcribed from the
GNU coreutils `test` help that the sibling `[` binary prints, and verified against the
`test.exe` that `Get-Command` resolves (`C:\Program Files\coreutils\bin\test.exe`, the uutils
coreutils build). No process is spawned during completion.

The completer covers:

- operator-name suggestions for every documented operator, each with its real GNU description
- typed operand values for the operators whose argument is not a path
- filesystem path completion for the FILE operand slots
- a simple import-safe registration shape that can be loaded directly in PowerShell

## Operator catalog

- file tests: `-b`, `-c`, `-d`, `-e`, `-f`, `-g`, `-G`, `-h`, `-k`, `-L`, `-N`, `-O`, `-p`,
  `-r`, `-s`, `-S`, `-u`, `-w`, `-x`
- terminal test: `-t`
- string tests: `-n`, `-z`, `=`, `!=`
- integer comparisons: `-eq`, `-ne`, `-ge`, `-gt`, `-le`, `-lt`
- binary file comparisons: `-ef`, `-nt`, `-ot`
- logic and grouping: `!`, `-a`, `-o`, `(`, `)`

`-l STRING` (the GNU "length of STRING" integer form) is deliberately **not** offered: the
resolved uutils build rejects it (`test -l abc` exits 2 with `extra argument 'abc'`).

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'test', 'test.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Test -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\test_completer\test_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Operator names come from one static catalog cached in script scope; each entry carries the
  GNU one-line description as its tooltip and the operand kind its value slot expects.
- Operator matching is case-sensitive, so case-distinct short options such as `-g`/`-G`,
  `-s`/`-S`, `-n`/`-N` and `-o`/`-O` are all offered.
- The operator that is waiting for its operand owns the slot: `-t` offers `0`, `1` and `2`;
  `-eq`, `-ne`, `-ge`, `-gt`, `-le` and `-lt` insert `0` as an editable example (listed as
  `<integer>`); `-n`, `-z`, `=` and `!=` take any STRING, so an empty slot gets nothing. A typed
  value that matches no listed one is kept as it is, so PowerShell's filename fallback cannot
  put a file in the slot. A FILE operand goes straight to path completion, so `test -e -`
  completes `.\-flag` instead of operators. Settled words are read by their role and value: a
  quoted `'-t'` is the `-t` operator, and in `test -n -t ` the `-t` is the STRING of `-n`, so no
  descriptors are offered after it. Where only an operator may follow (after a primary such as
  `test x `, after a complete unary test such as `test -n -t ` or `test -n abc `, or after a
  leading `-eq`, which test reads as a STRING) no file is offered either: a typed word that
  matches no operator is kept as it is and an empty position gets nothing. "Nothing" is a null
  result, which PowerShell 7.7 and later read as "no completions"; older versions still list
  files there.
- The word under the cursor is read by its value, so an open quote (`test '-`) still lists the
  hyphen operators, in the typed quote. The non-hyphen operators `!`, `=`, `!=`, `(` and `)`
  are matched as operators before the word is treated as a path. PowerShell parses a bare `(`
  or `)` as a sub-expression and never calls a native completer for it, so those two are
  reachable in their quoted form (`test '('`), and the completer echoes the quoted spelling back.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped.
- Path candidates are returned as one constant PowerShell argument. A name is left bare only when
  no quote was typed and it holds no whitespace or PowerShell metacharacter (`{ } ( ) ; , | & < >`,
  quotes, backtick, `$`, `@`, `#`); otherwise it is quoted in the quote the user typed (single by
  default), doubling single quotes or backtick-escaping backtick, `"` and `$` inside double quotes.
  Typographic quotes count as the quotes PowerShell reads them as. The list entry stays the plain name.
- The current word is the command element under the cursor as the PowerShell parser read it, so a
  quoted path with spaces (even an unterminated one) is one word, and a word opened with a quote is
  read by the tokenizer. Completion works when the command is not the first statement on the line.
- An unquoted path containing a space is several arguments to PowerShell and a completer can only
  replace the last one, so it gets no completions; quote it (`test -e 'C:\Program Files\`).
- The catalog probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Representative validation scenarios

```powershell
test -
test -t
test -e 'C:\Program Files\
test '('
```

Expected behavior:

- `-` shows every hyphen operator with its GNU description
- `test -t ` offers the file descriptors `0`, `1` and `2` instead of filenames
- `test -e 'C:\Program Files\` offers `'C:\Program Files\<child>'` completions
- `test '('` offers the quoted grouping operators
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the file and string test workflow.
- The implementation stays aligned with the repository's import-safe completer pattern.
