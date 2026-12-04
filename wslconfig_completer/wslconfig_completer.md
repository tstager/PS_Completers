# wslconfig completer

## What it completes / overview

`wslconfig_completer.ps1` registers a standalone native PowerShell completer for `wslconfig` and `wslconfig.exe`.

It is a **static-first** completer because the legacy `wslconfig.exe /?` surface is small and stable.

The completer covers:

- top-level switches such as `/l`, `/list`, `/s`, `/setdefault`, `/t`, `/terminate`, `/u`, and `/unregister`
- `/list` mode options `/all` and `/running`
- local WSL distribution-name completion for the distribution-bearing commands
- both bare and `.exe` command names

## Registration and command names

```powershell
Register-ArgumentCompleter -Native -CommandName @('wslconfig', 'wslconfig.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-WslConfig -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\wslconfig_completer\wslconfig_completer.ps1
```

## Import-CompleterScript compatibility

The file keeps its top level compatible with `CompleterActions`:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

## Runtime quirks

- `wslconfig.exe` writes UTF-16 output by default. Distribution discovery runs the resolved `wslconfig.exe /l` with `WSL_UTF8=1`, stdin closed and a 2 second deadline; output larger than 64K characters counts as a failure. The result, including a failure or timeout, is cached for 15 seconds.
- When no distribution is listed, an empty distribution slot offers `<distribution-name>` as menu text and inserts `''` to fill in, because `<` would parse as a redirection.
- Distribution names are inserted as one literal argument (`'Test Distro'`). A prefix typed in quotes (`"Te`, `"Build `) is decoded for the lookup, a space inside the open quote stays part of the name, and the name is inserted in that quote.
- `/all` and `/running` are offered only after `/l` or `/list`. `/l` takes one option (`wslconfig /l /all /running` prints usage), so after it nothing further is offered.
- The cursor is rebased to the command's own text, so completion is the same when `wslconfig` follows another statement (`0; wslconfig /s Te`).
- `wslconfig.exe` is a legacy CLI with slash switches, so the completer only treats slash-prefixed tokens as switches.
- The command does not have a rich subcommand grammar; completion stays intentionally small and focused.

## Validation examples

```powershell
wslconfig /
wslconfig /l 
wslconfig /s 
wslconfig /t 
wslconfig.exe /u 
```
