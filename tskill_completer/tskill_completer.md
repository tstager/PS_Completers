# tskill completer

## What it completes / overview

`tskill_completer.ps1` registers a native argument completer for `tskill` and `tskill.exe`.

It is a lightweight completer that focuses on:

- the documented switch tokens
- the first positional process target
- inline `/ID:` session values
- inline `/SERVER:` host names

## Registration and command names

The script ends by calling:

```powershell
Register-ArgumentCompleter -Native -CommandName @('tskill', 'tskill.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tskill -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it into the current session with:

```powershell
. .\tskill_completer.ps1
```

## How completion works

### Static switch catalog

The script stores a small script-scoped catalog containing these switch tokens:

- `/SERVER:`
- `/ID:`
- `/A`
- `/V`
- `/?`

### Positional target completion

Before any positional target has been completed, the completer suggests process names and process IDs gathered from `Get-Process`.

It builds a cache of unique process names and IDs, sorts them, and stores them for 2 seconds in `$script:TskillCompletionCatalog.ProcessEntries`.

### Session ID completion

For `/ID:`, the script gathers session IDs by running one of these commands:

- `qwinsta.exe`
- `query.exe session` (fallback when `qwinsta.exe` is not available)

It extracts numeric session IDs from the command output and caches them for 20 seconds.

### Current-token handling

The arguments are the command's own parsed elements after the command name, so `& tskill` or an earlier statement (`1; tskill`) is never read as a process target. The current token is the element under the cursor cut at the cursor, so `/I<TAB>junk` completes `/ID:`. This lets it distinguish between:

- completing a partially typed token
- completing after trailing whitespace
- completing inline values such as `/ID:1`

## Key completion behaviors / supported values

### Switch completion

When the current token starts with `/`, the completer filters the static switch catalog by prefix and returns matching switch names.

### Process completion

When no positional target has been completed yet, the completer returns:

- unique process names
- unique process IDs

Both are returned as `ParameterValue` results. Each name is inserted as one literal argument: a name with whitespace or a PowerShell metacharacter is single-quoted (`'Fixture Worker'`, `'pay$day'`), or kept in the quote the user opened, while the list shows the raw name. A typed quoted or escaped prefix is matched by its value.

Process names and IDs and session IDs belong to the computer they were read on. When `/SERVER:` names another computer (anywhere on the line), no local process, process ID or `/ID:` session value is offered and no local inventory is read: a typed word is kept as it is and an empty slot gets nothing (a null result, which PowerShell 7.7 and later read as "no completions"). The remote server is never queried. `/SERVER:` naming this computer, `localhost` or `.` keeps the local values.

### `/ID:` completion

When the current token starts with `/ID:`, the completer suggests session IDs in inline form, for example:

```text
/ID:1
/ID:2
```

### `/SERVER:` completion

When the current token starts with `/SERVER:`, the completer suggests host names in inline form, filtered by the text after the colon and keeping the typed `/SERVER:` prefix:

- `$env:COMPUTERNAME` (this computer)
- the Remote Desktop history hosts stored as subkeys of `HKCU:\Software\Microsoft\Terminal Server Client\Servers`

The list is read locally (no network access) and cached for 20 seconds.

## Dependencies or external command expectations

This completer expects:

- `tskill.exe` or `tskill` to be available, otherwise it returns no completions
- `Get-Process` for process-name and process-ID suggestions
- `qwinsta.exe` or `query.exe` for session ID discovery used by `/ID:`
- the current user's Remote Desktop history in the registry for `/SERVER:` host names (optional; only `$env:COMPUTERNAME` is offered without it)

## Usage / loading example

```powershell
. .\tskill_completer.ps1

tskill <TAB>
tskill /<TAB>
tskill /ID:<TAB>
tskill /SERVER:<TAB>
tskill notepad <TAB>
```

## Limitations / notes

- `/ID:` and `/SERVER:` are handled as inline options with a colon, not as separate option/value tokens.
- `/SERVER:` offers only this computer and hosts from the Remote Desktop history; it does not browse the network.
- After one positional process target has already been supplied, the completer stops offering additional positional suggestions.
- Process and session suggestions are cached briefly to reduce repeated system queries while staying fairly current.

