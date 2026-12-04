# pslist completer

## What it completes / overview

`pslist_completer.ps1` registers a native PowerShell completer for `pslist` and `pslist.exe`.

The implementation is intentionally hybrid and static-first:

- it seeds the known local switch surface from researched help output
- it safely probes `pslist /?` to refine descriptions without treating exit code `1` as fatal
- it adds placeholder completions for remote-login and remote-target slots
- it adds live local process-name and PID suggestions for the final `name|pid` slot

The goal is to replace PowerShell's default filesystem fallback with command-relevant suggestions.

## Registration and command names

- Registers with `Register-ArgumentCompleter -Native`
- Command names: `pslist`, `pslist.exe`
- The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName @('pslist', 'pslist.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $results = @(Complete-Pslist -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition)
    # An empty answer hands the word to PowerShell's file completion, which enumerates a UNC word
    # (\\host\share or //host/share, bare or FileSystem::-qualified) on the network; $null is a
    # handled answer that stops it.
    if ($results.Count -eq 0 -and [string]$wordToComplete -match '^[''"]?@?((Microsoft\.PowerShell\.Core\\)?FileSystem::)?[\\/]{2}') {
        return $null
    }

    $results
}
```

Load it into the current session with:

```powershell
. .\pslist_completer.ps1
```

The file also enables `Set-StrictMode -Version 2.0`.

## How completion works

### Static-first catalog initialization

The script-scoped `$script:PslistCompletionCatalog` stores:

- `SwitchOrder`
- `SwitchInfo`
- `PositionalInfo`
- numeric hint sets for `-s` and `-r`
- a short-lived local process cache

`Initialize-PslistCompletionCatalog` first seeds built-in metadata for the known local help surface:

- `-d`
- `-m`
- `-x`
- `-t`
- `-s`
- `-r`
- `-u`
- `-p`
- `-e`
- `-nobanner`
- `-?`
- `/?`

It then runs `pslist /?` when available and parses the parameter lines to refine the stored descriptions. `pslist /?` is expected to exit with code `1`, so the probe is treated as informational rather than as a success/failure check. Only a native `pslist.exe` (or another `pslist` application) on `PATH` is started, with stdin closed and a 2-second deadline; a child that hangs or keeps writing is killed, output still held open by a process the child started is abandoned at the same deadline, the static descriptions are kept, and help is not requested again in the session.

### Token-state parsing

The completer:

- reads command elements from `$commandAst`
- takes the current word from the parser element under the cursor, so an unterminated quote (`pslist "Docker D`) is one word running to the cursor
- distinguishes trailing-space completion from in-token completion
- reads earlier tokens by the value pslist receives, so a quoted `'\\host'` or `"-u"` counts like the bare word
- scans previously entered tokens to determine:
  - which singleton switches are already present
  - whether the current position is the value for `-s`, `-r`, `-u`, or `-p`
  - whether a remote target has already been supplied
  - whether the positional `name|pid` target has already been supplied
  - whether the positional target is a process name or a PID

That state drives the switch list, value hints, and the special `-e` behavior.

## Key completion behaviors / supported values

### Root switch completion

At the root, the completer suggests the known switches instead of falling back to files and directories.

Behavior highlights:

- `-u` and `-p` are only suggested after a `\\computer` target is present
- `-r` is only suggested after `-s` is already present
- `-e` is only suggested when the positional target is a process name
- `-?` and `/?` are treated as terminal help aliases and are only suggested before any other arguments
- after a help alias is already present, the completer returns `$null`: PowerShell reads that as a handled answer with no completions, so nothing is offered and filesystem fallback does not run

### `\\computer` placeholder completion

When no remote target or positional process target has been supplied yet, the completer offers:

- `\\computer`

This is a placeholder hint only; it does not attempt host discovery.

### `-u` and `-p` placeholder completion

For remote-login parameters, the completer offers:

- `-u` -> `<username>`
- `-p` -> nothing

A `<name>` placeholder is only the menu label: `<` is a PowerShell redirection, so accepting one inserts an empty quoted value (`''`) to fill in.

The password slot never offers, inserts or echoes anything, whether or not a password has been typed: it returns `$null`, which PowerShell reads as a handled answer with no completions, so the typed secret never appears in the menu and filesystem fallback does not run. That includes a word starting with `-`: pslist reads the word after `-p` as the password, so it is never completed as a switch. The completer does not attempt any prompting or live probing because that can block interactively. A typed user name is echoed whole, so Tab with the cursor mid-word (`-u SAM|PLE`) leaves the value unchanged.

A typed UNC word (`\\server\share` or `//server/share`, bare or `FileSystem::`-qualified) that no slot answers gets `$null` as well, so PowerShell's own file completion never enumerates the share.

### `-s [n]` and `-r n` numeric hints

The completer provides small numeric hint sets for the sampling and refresh slots:

- `1`
- `2`
- `5`
- `10`

For `-s`, the numeric value is optional, so after `-s` with trailing space the completer returns both numeric hints and other valid switches, and a word that cannot be a number is completed as the operand instead: `pslist -s Alp` offers the matching process names.

### Positional `name|pid` completion

When completing the final target slot with no remote computer specified, the completer uses `Get-Process` to build a short-lived cache of:

- unique local process names
- unique local PIDs

Both are returned as `ParameterValue` results.

Names that contain whitespace or an argument-mode metacharacter (`Docker Desktop`, `ollama app`) are inserted quoted so pslist receives them as one operand: single quotes by default, or the quote style the user already typed (`pslist "Docker D<TAB>` gives `"Docker Desktop"`). The menu shows the bare name.

### Remote target behavior

When a remote `\\computer` target is already present, the completer does **not** pretend to enumerate remote process names or PIDs.

Instead it returns a placeholder-style suggestion for the final slot, `<process-name-or-pid>`, which inserts `''`.

If the user has already started typing a remote target value, the completer echoes that token back as a value completion so PowerShell does not fall back to filesystem suggestions.

### `-e` exact-match behavior

`-e` exact-matches a process name, so it is offered before the operand (`pslist -e notepad`) and after a name operand alike.

If the positional target is numeric, `-e` is suppressed because it is not meaningful for a PID target.

Switch entries offered in the operand and value slots are filtered on the typed word, so `pslist pw` lists only matching process names and `pslist 1` only matching PIDs. `-accepteula` is offered even though `pslist /?` does not document it; every Sysinternals tool accepts it.

## Dependencies or external command expectations

- `Get-Process` is used for local process-name and PID suggestions
- `pslist /?` is optionally used to refine tooltips when `pslist` is available on `PATH`
- no remote probing is attempted

## Usage / loading example

```powershell
. "$PSScriptRoot\pslist_completer.ps1"

# Example completions
# pslist <TAB>
# pslist -<TAB>
# pslist \\<TAB>
# pslist -s <TAB>
# pslist -s -r <TAB>
# pslist \\server -u <TAB>
# pslist notepad <TAB>
```

## Limitations / notes

- The completer is focused on the documented local help surface and does not attempt deep command validation.
- Remote process names and remote PIDs are intentionally **not** enumerated.
- Local process suggestions are dynamic and can change between invocations.
- The local process cache is intentionally short-lived to keep suggestions fresh during repeated `TabExpansion2` usage.
