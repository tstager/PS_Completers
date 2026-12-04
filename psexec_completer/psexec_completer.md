# psexec completer

## What it completes / overview

`psexec_completer.ps1` registers a standalone native PowerShell completer for `psexec` and `psexec.exe`.

The implementation is intentionally static-first and side-effect free:

- it completes the documented remote-target preamble with `\\computer` and `@file` placeholders
- it offers placeholder values for remote-auth, timeout, service-name, session, processor-group, and affinity slots
- it keeps command-tail completion conservative so remote execution is never probed during completion
- when `-c` is present, it allows local executable and path completion for the command slot because that value names the local file PsExec copies before execution
- when no `\\computer` target is given PsExec runs the application on the local system, so that command slot gets the same local executable and path completion

## Registration and command names

The script registers:

```powershell
Register-ArgumentCompleter -Native -CommandName @('psexec', 'psexec.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-PsExec -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
```

Load it into the session with:

```powershell
. .\psexec_completer.ps1
```

## How completion works

### Remote preamble

Before the command slot is chosen, the completer suggests safe remote-target forms:

- `\\<computer>`
- `\\<this computer>`, taken from `$env:COMPUTERNAME`
- `\\localhost`
- `\\*`
- `@file`

A partially typed `\\host` that matches none of these is echoed back, so the slot
never proposes a `<command>` placeholder where only a host name is legal.

`@file` is only the menu label: a bare `@file` would be read by PowerShell as a splat, so accepting it inserts `'@.\'`, the quoted start of a local `@file` path that a second Tab completes. Likewise `\\<computer>` inserts only `\\`, to type the host name after, because `<` is a PowerShell redirection.

When the current token starts with `@`, completion switches to local path completion for the file portion while preserving the `@` prefix. Path completion handles a trailing separator and the `.` / `..` leaves, so `@.\` and `-c .\` enumerate the current directory. Only a directory on a local FileSystem drive is listed: a UNC path in either spelling (`\\server\share\...` or `//server/share/...`), a mapped network drive, an unknown drive or a non-FileSystem drive is never tested or enumerated, for `@file` and for the `-c` copy source alike, because resolving a share can block the prompt for seconds on an unknown host. The typed path is echoed back unchanged instead, also with the cursor mid-word (`@//pro|be.invalid/share` is not read as the local root `\` plus `pro`).

The word being completed is the parser's element under the cursor, cut at the cursor, so an open quote that contains a space (`-c "C:\Program Fi`, `'@C:\Program Fi`) stays one path. The word is read from the command line itself rather than from `$wordToComplete`, which a registered completer receives with `$name` already expanded (`cost$1.txt` would arrive as `cost.txt`). With the cursor mid-word, Tab replaces the whole word, and a typed value that matches nothing is echoed back whole, so text after the cursor is never lost.

Path results keep the quote the user typed, including the typographic quotes PowerShell accepts (`‘ ’ ‚ ‛` as single quotes, `“ ” „` as double quotes). Single-quoted results double every single-quote character (`it''s.txt`, `smart’’quote.txt`); double-quoted results escape `` ` ``, `"`, `$` and `“ ” „` with a backtick. An unquoted result is single-quoted when it contains whitespace, any of `` { } ( ) ; , | & < > ' " ` $ @ # ``, or a typographic quote, so every `@file` result is written as `'@hosts.txt'` (the `@` inside the quotes; `@'...'` would open a here-string). A bare `@` followed by `.` or `..` (`@.\`, `@..`) is an unrecognized token in PowerShell, and Tab replaces only the path after it, so those results are written as `('@.\hosts.txt')`: the line becomes `@('@.\hosts.txt')`, which passes `@.\hosts.txt` to psexec as one argument. Typing `` `@ ``, `'@` or `"@` avoids that form. With the cursor between that bare `@` and the path after it, Tab replaces only the `@`, so the line is left unchanged.

### Switches and value slots

The completer covers the locally validated help surface, including:

- `-u`, `-p`, `-n`, `-r`
- `-h`, `-l`, `-s`, `-e`, `-x`, `-i`
- `-c`, `-f`, `-v`, `-w`, `-d`
- `-g`, `-a`, `-arm`, `-verbose`
- `-accepteula`, `-nobanner`
- priority switches: `-low`, `-belownormal`, `-abovenormal`, `-high`, `-realtime`, `-background`
- help aliases: `-?`, `/?`

Value-aware slots return placeholders or sample values instead of falling back to filesystem completion:

- `-u` -> `<username>`, `$env:USERDOMAIN\$env:USERNAME`
- `-p` -> nothing: the password slot never offers, inserts or echoes anything, typed or not, and returns `$null`, which PowerShell reads as a handled answer with no completions, so the typed secret never appears in the menu and filesystem fallback does not run
- `-n` -> timeout samples
- `-r` -> `PSEXESVC`
- `-i` -> session samples
- `-w` -> `<remote-directory>`
- `-g` -> processor-group samples
- `-a` -> `1`..`n` for up to eight CPUs and the documented `2,4` example; help numbers CPUs from 1, so `0` is not offered. The example is inserted as `'2,4'`: a bare `2,4` is a PowerShell array, which psexec would receive as two arguments

A `<name>` placeholder is only the menu label: `<` is a PowerShell redirection, so accepting one inserts an empty quoted value (`''`) to fill in.

Every hint list is filtered by the text already typed, and when nothing matches
that text is echoed back, so Tab never rewrites a partially typed value into an
unrelated hint.

`-i` takes an *optional* session id (`-i [session]`), so the token after it is
consumed as its value only when it is a number; a program name after a bare `-i`
stays a program name. The same holds while that word is being typed: an empty
word or a number right after `-i` gets the session samples, while a switch
(`-i -`), a `\\computer`/`@file` target or a program (`-i cmd`) completes as it
would anywhere else.

### Command slot handling

With a `\\computer` target and no `-c`, the command and later arguments are treated conservatively:

- a typed first command word is echoed back
- later arguments get the `<argument>` label (inserting `''`) or an echo

That suppresses generic filesystem fallback without pretending the local machine knows the remote command environment.

With `-c`, or with no remote target at all, the first command slot uses local executable/path completion because the argument names a local program or script.

PsExec's own switches end at the command: every later word is an argument of the child program, so `psexec cmd.exe -n ` or `psexec -c tool.exe ` gets the `<argument>` placeholder or an echo, never PsExec timeouts or more executables.

After `-?` or `/?` nothing more is offered, because PsExec prints its usage and ignores the rest of the line: the completer returns `$null`, a handled answer with no completions, so Tab does not fall back to file names either. A quoted `'-?'` or `"/?"` counts too, because PowerShell drops the quotes before psexec sees the word.

Tokens to the right of the cursor never classify the current slot: the element list is truncated at the cursor, so a mid-line completion sees only what was typed to its left.

## Dependencies or external command expectations

The completer is non-enumerating and does not call `psexec` at completion time.

It only uses:

- local filesystem access for `@file` and `-c` path completion
- `Get-Command` to suggest local applications when `-c` is active

## Limitations / notes

- Remote targets are placeholders only; there is no host discovery.
- Remote directories, commands, and argument tails are intentionally not enumerated.
- `-f` and `-v` are only suggested after `-c`, matching their documented relationship to copy mode.

