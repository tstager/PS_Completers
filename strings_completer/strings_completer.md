# strings completer

## What it completes / overview

`strings_completer.ps1` registers a native PowerShell completer for `strings` and `strings.exe`.

The completer is intentionally small and static:

- it covers the locally validated Strings help switches, including `-?` and `/?`
- it treats `-b`, `-f`, and `-n` as numeric value-taking slots
- it keeps the trailing `<file or directory>` operand path-aware
- it suppresses generic filesystem fallback in non-path value positions

## Registration and command names

- Registers with `Register-ArgumentCompleter -Native`
- Command names: `strings`, `strings.exe`
- The script enables `Set-StrictMode -Version 2.0`

Load it with:

```powershell
. .\strings_completer.ps1
```

## How completion works

### Switch completion

The script completes the locally validated switches:

- `-a`
- `-b`
- `-f`
- `-n`
- `-o`
- `-s`
- `-u`
- `-nobanner`
- `-accepteula` (accepted by the binary, never printed by `/?`)
- `-?`
- `/?`

### Value-aware numeric hints

The completer recognizes the three separate-value switches:

- `-b` -> sample byte counts such as `256`, `512`, `1024`, `4096`, `65536`
- `-f` -> sample offsets such as `512`, `4096`, `65536`, `1048576` (positive decimal only: Strings v2.54 rejects `0` and hex values such as `0x1000` with its usage line)
- `-n` -> sample minimum lengths such as `3`, `4`, `8`, `16`, `32`

These suggestions keep PowerShell from falling back to unrelated file completion while you are entering numeric values.

### Path-aware operand completion

For the final `<file or directory>` operand, the completer uses local filesystem inspection so that:

- blank path positions offer the switches and the current directory's entries; no `<file-or-directory>` placeholder is inserted
- partial and quoted paths continue to complete cleanly
- directory suggestions keep a trailing `\` for continued navigation
- `$env:NAME`, `${env:NAME}` and `~` prefixes are expanded for enumeration while the completion keeps the text you typed (`strings $env:WINDIR\<TAB>` lists `$env:WINDIR\System32\`). PowerShell does not expand a CMD-style `%NAME%` and neither does strings, so a `%NAME%` prefix is enumerated through its value and inserted as the resolved path; the menu still shows the typed spelling
- only a local file system directory is enumerated: a UNC path (two leading slashes in any mix, such as `\\server\share`, `//server/share` or `/\server\share`), a mapped network drive or another provider is echoed back as typed, so neither the completer nor PowerShell's own file completion touches it
- a typed local path that matches nothing returns no results, so PowerShell's own path completion can take over instead of echoing the token back

The cursor offset is rebased to the command, so completion also works mid-token when `strings` is not the first statement on the line.

## Dependencies or external command expectations

This completer is static and does not invoke `strings` during completion.

It only depends on:

- PowerShell native argument completer support
- local filesystem access for operand completion

## Usage / loading example

```powershell
. .\strings_completer.ps1

strings -<TAB>
strings -b <TAB>
strings -f <TAB>
strings -n <TAB>
strings .\<TAB>
```

## Limitations / notes

- The completer follows the validated local `/?` help surface; it does not treat `--help` as a supported switch.
- Numeric hints are examples, not validation rules.
