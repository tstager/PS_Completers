# psloglist completer

## What it completes / overview

`psloglist_completer.ps1` registers a standalone native completer for `psloglist` and `psloglist.exe`.

The implementation is hybrid:

- the syntax surface is static and help-driven
- local-only runtime hints are used for event log names and event source/publisher names
- runtime hints are cached, cheap, and explicitly disabled when a remote target is present

## Key completion behaviors

### Remote and auth preamble

- `\\<computer>`, which inserts `\\` to type the name after; a comma-separated list such as `\\a,b` is typed by hand
- `\\localhost`
- `\\*`
- `@file`, which inserts `'@.\'`: a bare `@file` would be PowerShell splatting, so the quoted start of a local `@file` path is inserted and a second Tab completes it
- `-u` -> `<username>`, `<domain\user>` for an empty word; a typed user name is echoed whole
- `-p` -> nothing: the password slot never offers, inserts or echoes anything, typed or not, and returns `$null`, which PowerShell reads as a handled answer with no completions, so the typed secret never appears in the menu and filesystem fallback does not run
- a `<name>` placeholder (`<username>`, `<mm/dd/yy>`, `<event-id>`, `<source>*`, `<path>`) is only the menu label: `<` is a PowerShell redirection, so accepting one inserts an empty quoted value (`''`) to fill in; inside a comma list such placeholders are not offered
- earlier words are read by the value PsLogList receives, so a quoted `'@hosts.txt'` or `'\\host'` is a remote target like the bare word
- `-w` (wait for new events) is local only and is not offered once a remote target is on the line
- after `-?` or `/?` nothing more is offered, because PsLogList prints its usage and ignores the rest of the line; the completer returns `$null`, so Tab does not fall back to file names either
- a typed UNC word (`\\server\share` or `//server/share`, bare or `FileSystem::`-qualified) that no slot answers also gets `$null`, so PowerShell's own file completion never enumerates the share

### Value-aware switches

- numeric slots (`-m`, `-n`, `-d`, `-h`) return sample numbers, filtered by the typed prefix
- date slots (`-a`, `-b`) return `mm/dd/yy`-style hints
- `-f` returns filter-letter samples such as `we`
- `-i` and `-e` return comma-separated event ID hints; the last comma-separated segment is what gets filtered, and once one of the pair is on the line the other is no longer offered
- `-t` returns delimiter hints and is only suggested after `-s`
- `-l` and `-g` use local path completion for saved/exported event log files (`.evt`/`.evtx` plus directories); an empty slot lists the current directory, and a name containing whitespace or a PowerShell-special character is double-quoted with `` ` ``, `"` and `$` escaped. Only a directory on a local FileSystem drive is listed (for `@file` too): a UNC path in either spelling (`\\server\share\` or `//server/share/`), a mapped network drive, an unknown drive or a non-FileSystem drive is never tested or enumerated, and the typed word is kept so PowerShell's own file fallback does not reach the network either
- `-o` and `-q` complete comma-separated source names and always offer a `<source>*` hint for the documented substring form; a list containing a spaced name such as `Service Control Manager` is single-quoted, and a typed opening `'` or `"` is kept. After an unquoted comma (`-o 3ware,Serv`) PowerShell replaces only the last segment and passes the list's raw text to the tool, so that segment completes bare and names that need quoting are not offered there; quote the whole list instead (`-o '3ware,Serv`)

Tokens to the right of the cursor are ignored, so editing an earlier value mid-line completes that slot, and a quoted multi-word log name such as `"Windows Pow` completes to `"Windows PowerShell"`.

### Event log and source hints

When no remote target is present, the completer harvests local hints lazily, only for the slot being completed (a word starting with `-` or `/` completes switches only and never reads the log-name catalog):

- event log names come from the tool's own `psloglist -nobanner -z` listing (stdin closed, one 1.5 s deadline for the exit and both output reads, only when the Sysinternals EULA is already accepted), falling back to `Get-WinEvent -ListLog *`; the result is cached for two minutes whether or not the harvest succeeded
- provider names for `-o` and `-q` come from `(Get-WinEvent -ListLog <log>).ProviderNames` for the log named on the line (default `System`), cached per log

When a remote target is present, those runtime hints are disabled and the completer falls back to placeholders and a few static common names.

## Registration

```powershell
Register-ArgumentCompleter -Native -CommandName @('psloglist', 'psloglist.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $results = @(Complete-PsLogList -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition)
    # An empty answer hands the word to PowerShell's file completion, which enumerates a UNC word
    # (\\host\share or //host/share, bare or FileSystem::-qualified) on the network; $null is a
    # handled answer that stops it.
    if ($results.Count -eq 0 -and [string]$wordToComplete -match '^[''"]?@?((Microsoft\.PowerShell\.Core\\)?FileSystem::)?[\\/]{2}') {
        return $null
    }

    $results
}
```

## Notes

- The completer does not query remote event logs.
- Cached local hints are advisory only and do not imply the command will succeed.
- Destructive switches such as `-c` are only surfaced as syntax; completion never executes them.

