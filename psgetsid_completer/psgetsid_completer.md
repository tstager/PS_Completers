# psgetsid completer

## What it completes / overview
`psgetsid_completer.ps1` registers a standalone native PowerShell completer for `psgetsid` and `PsGetsid.exe`.

The implementation is intentionally small and static, based on locally validated PsGetsid runtime behavior:
- first positional completion models the real ambiguity between remote-target syntax and local `account | SID`
- `-u` and `-p` are only offered in remote context, not before a remote target
- `@file` uses filesystem-aware completion
- free-form identity, username, and password slots return placeholder hints or echo the current token to suppress irrelevant filesystem fallback
- `-?` and `/?` are treated as terminal help triggers

The script also enables `Set-StrictMode -Version 2.0` and emits `System.Management.Automation.CompletionResult` objects throughout.

## Registration and command names
- Registers with `Register-ArgumentCompleter -Native`
- Command names: `psgetsid`, `PsGetsid.exe`
- The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'psgetsid', 'PsGetsid.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-PsGetsid -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it into the current session with:

```powershell
. .\psgetsid_completer\psgetsid_completer.ps1
```

## How completion works
### Static command model
The completer uses a small script-scoped catalog for the locally confirmed surface:
- `-u`
- `-p`
- `-nobanner`
- `-accepteula` (accepted by the binary, never printed by its help)
- `-?`
- `/?`

Every dash switch also has a slash twin (`/nobanner`, `/accepteula`, `/u`, `/p`): typing `/` offers the slash forms, and a slash form already on the line counts as the same switch.

It does not attempt remote discovery or remote enumeration.

### Token-state parsing
`Complete-PsGetsid` tokenizes the raw command text up to the cursor (rebased by the command's start offset), so only the tokens to the left of the caret count as prior state. The engine's `wordToComplete` is the current word; when the parser hands an empty word for an array-literal shape such as a trailing `\\server1,`, the raw token is used instead so comma-separated remote lists still complete. It scans the prior tokens to determine:
- whether the command is in local or remote mode
- whether the current position is the value slot for `-u` or `-p`
- whether a remote target has already been supplied
- whether an identity argument is already present
- whether help mode is terminal

That state is what keeps the completer aligned with normal registered runtime use and `TabExpansion2`, including a cursor placed inside an earlier token.

### First positional ambiguity
The first non-switch slot is intentionally modeled as ambiguous:
- remote target forms:
  - `\\<computer>`
  - `\\localhost`
  - `\\<current-computer>`
  - `\\*`
  - `@<file>`
- local identity hints:
  - `<account>`
  - `<domain\user>`
  - `<SID>`

If the user starts with `\\...` or `@...`, the completer stays in remote-target handling.
If the user starts with any other free-form token, the completer treats that position as the local `account | SID` slot.

### Remote-target handling
The completer supports the documented remote token shapes without trying to enumerate actual machines:
- `\\computer`
- `\\*`
- comma-separated lists as one token, for example `\\server1,\\server2`
- `@file`

For `@file`, the completer uses local filesystem completion and preserves directory navigation by returning container results with a trailing path separator. Only a directory on a local FileSystem drive is listed: a UNC path in either spelling (`\\server\share\` or `//server/share/`), a mapped network drive, an unknown drive or a non-FileSystem drive is never tested or enumerated, and the typed word is kept as it is.

A bare `@` before a path (`@.\ho`, `@..\list`) is an unrecognized token in PowerShell, so the parser splits it from the path and Tab replaces only the path. Those results are written as `('@.\hosts.txt')`: the line becomes `@('@.\hosts.txt')`, which passes `@.\hosts.txt` to PsGetsid as one argument. With the cursor between that bare `@` and the path after it, Tab leaves the line unchanged. Typing `'@`, `"@` or `` `@ `` avoids that form.

### Remote credential handling
One switch model serves every position:
- `-u` becomes available once a remote target is present
- `-p` becomes available only after a `-u` value has been supplied (even if `-u` was typed without a remote target)
- `-nobanner` and `-accepteula` remain available as singleton switches until used
- `-?` and `/?` are offered only while nothing else has been typed

The value slots provide placeholder hints:
- `-u`:
  - `<username>`
  - `<domain\user>`
- `-p`:
  - `<password>`

If the current token is already a free-form value, the completer echoes it back as a value completion so PowerShell does not fall back to file paths. Hints are matched on the text left of the cursor, but the echo is the whole word, so Tab with the cursor mid-word (`Sample|Identity`) leaves the word unchanged.

### Help handling
`-?` and `/?` are treated as terminal help triggers.

Before substantive arguments are present, they are suggested alongside `-nobanner`.
After either help token is already on the command line, the completer returns a terminal no-more-arguments completion to suppress unrelated fallback suggestions.

## Key completion behaviors / supported values
### Root / first-slot completion
At the start of the command, completion can suggest:
- remote-target placeholders
- local identity placeholders
- `-nobanner`
- `-accepteula`
- `-?`
- `/?`

### Remote target examples
```powershell
psgetsid \\<TAB>
psgetsid \\localhost,<TAB>
psgetsid @<TAB>
```

### Remote credential examples
```powershell
psgetsid \\localhost -<TAB>
psgetsid \\localhost -u <TAB>
psgetsid \\localhost -u domain\user -<TAB>
```

### Identity examples
```powershell
psgetsid <TAB>
psgetsid S-1-5-<TAB>
psgetsid \\localhost Administrator<TAB>
```

## Dependencies or external command expectations
- No remote enumeration is performed
- No network probing is performed
- The completer does not need to execute `PsGetsid.exe` to produce completions
- `@file` completion depends on local filesystem access

## Usage / loading example
```powershell
. "$PSScriptRoot\psgetsid_completer.ps1"

# Example completions
# psgetsid <TAB>
# psgetsid \\localhost -<TAB>
# psgetsid @<TAB>
# psgetsid \\localhost -u <TAB>
# psgetsid \\localhost Administrator<TAB>
```

## Limitations / notes
- The completer intentionally uses placeholders and current-token echoing for free-form values rather than attempting account or SID discovery.
- It does not validate whether a typed SID or account is real.
- It does not try to discover remote computers or parse computer-name files.
- `-u` and `-p` are intentionally withheld before a remote target because local runtime probing showed they are remote-context switches.
- `-?` and `/?` are modeled as terminal help paths even though `-nobanner` may still appear separately in the syntax surface.
- A bare `@name` without a directory (`@R<TAB>`) is a PowerShell splat, so native completion never runs for it; quote the token (`"@R<TAB>"`) or start it with a directory (`@.\R<TAB>`).
