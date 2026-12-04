# paste completer

## What it completes / overview

paste_completer.ps1 registers a standalone native PowerShell completer for paste and paste.exe.

It is a help-driven completer with a static fallback for column pasting workflows. The script exposes the common option catalog and offers delimiter values for `-d/--delimiters` while also supporting filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- delimiter suggestions for `-d/--delimiters`
- filesystem path completion for operand slots
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-d`
- `--delimiters`
- `-s`
- `--serial`
- `-z`
- `--zero-terminated`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'paste', 'paste.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Paste -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\paste_completer\paste_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Path-valued options use the script's own path completion. See the table below.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. A path started with a quote keeps that quote style (the typographic quotes count as the single or double quote PowerShell reads them as), and the typed quote's escapes are undone before matching. Otherwise a path holding whitespace, any of ``{ } ( ) ; , | & < > ' " ` $ @ #`` or a typographic quote is single-quoted, with every single-quote character doubled. The typed directory part (a leading `.\` or `./` included) is kept exactly as typed, and a name starting with a dash (`-`, or U+2013 to U+2015) with no directory typed gets a `.\` prefix so PowerShell does not read it as a parameter.
- The current word is the command element that contains the cursor, as the PowerShell parser split the line, so completion works when the command is not the first statement on the line and an unterminated quoted path with a space (`paste "C:\Program F`) stays one word.
- Which option a value belongs to is read only from the words before the cursor, so `paste -d ^ file.txt` still offers delimiters. Settled words are read by their value, so a quoted `'-d'` or `"--"` counts like the bare word. A `--` that is not the value of `-d` ends option parsing: after it no option names or delimiters are offered, and `-` or `.\-s` completes as a path (`.\-sample`). PowerShell does not call a native completer for a longer dash word after a bare `--` (`paste -- -s<TAB>`), so that word gets no completion.
- Only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it. The echo is the whole word, text right of the cursor included, because PowerShell replaces all of it.
- A `<placeholder>` value is inserted as a quoted literal to edit (`'<list>'`, or in the quote you typed), never as bare `<` redirection; the menu still shows it unquoted.
- Help is read only from an installed `paste` application, so a `paste.ps1` script, function or alias of that name is never run on Tab. The help invocation pipes `$null` into the tool so it cannot wait on standard input, and the cache probe uses `-ErrorAction Ignore` so a cold load adds nothing to `$Error`.

## Option values

- `-d`, `--delimiters`: `\t`, `\n`, `\0` (empty delimiter), `\\`, `,`, `|`, `;`, `:`, `<list>`

A partially typed value (`\`, `'`, `"`) filters this list and never falls through to the completer's option-name or path completion; a value that matches nothing gets PowerShell's own fallback. `,`, `|` and `;` are single-quoted because PowerShell would otherwise read them as operators, and so is `:` after `-d=` (`-d=':'`), since a bare `-d=:` is a PowerShell parameter waiting for an argument; a value started with a quote keeps that quote character. An unquoted `,` after `--delimiters=` is split off the word by PowerShell itself, so the completer offers nothing there.

## Representative validation scenarios

```powershell
paste -
paste --
paste --delimiters 
paste --delimiters=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--delimiters` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`
