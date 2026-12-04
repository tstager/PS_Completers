# psinfo completer

## What it completes / overview

`psinfo_completer.ps1` registers a standalone native completer for `psinfo` and `psinfo.exe`.

The implementation is static-first and side-effect free. It does not query remote systems or inspect live PsInfo output during completion. Instead it focuses on the high-value syntax surface:

- remote computer placeholders
- `@file` path completion
- remote-auth placeholders
- delimiter hints for `-t`
- sample field-filter hints for the optional `filter` positional argument

## Covered syntax

The completer covers the validated help surface:

- `-u`, `-p`
- `-h`, `-s`, `-d`
- `-c`, `-t`
- `-nobanner`, `-accepteula`
- `-?`, `/?`

`-t` is only suggested after `-c` because the delimiter only applies to CSV mode.

## Key behaviors

- Remote targets:
  - `\\<computer>`, which inserts `\\` to type the name after
  - `\\localhost`
  - `\\*`
  - `@file`, which inserts `'@.\'`: a bare `@file` would be PowerShell splatting, so the quoted start of a local `@file` path is inserted and a second Tab completes it
- `@file` completion is local-only and path-aware, and keeps a typed directory such as `.\` or `./` in every candidate; a UNC directory (`\\server\share\` or `//server/share/`), a mapped network drive or a non-FileSystem drive is never tested or listed, and the typed word is kept as it is
- a typed UNC word (`\\server\share` or `//server/share`, bare or `FileSystem::`-qualified) that no slot answers gets `$null`, a handled answer with no completions, so PowerShell's own file completion never enumerates the share
- after `-?` or `/?` nothing more is offered, because PsInfo prints its usage and ignores the rest of the line; the completer returns `$null`, so Tab does not fall back to file names either. A quoted `'-?'` or `"/?"` counts too, because PowerShell drops the quotes before psinfo sees the word
- `-u` returns `<username>` and `<domain\user>` for an empty word and echoes a partially typed value otherwise, rather than falling back to the filesystem; a `<name>` placeholder is only the menu label (`<` is a PowerShell redirection), so accepting one inserts an empty quoted value (`''`) to fill in
- `-p` never offers, inserts or echoes anything, whether or not a password has been typed: it returns `$null`, so the typed secret never appears in the menu and filesystem fallback does not run
- `-t` suggests the delimiters `,`, `;`, `|`, `:` and `\t`; all but `\t` are emitted double-quoted because they are PowerShell syntax when bare; a typed quote is kept (and then wraps `\t` too), and a typed delimiter that no hint extends is left as typed
- the optional `filter` slot suggests the field-label prefixes PsInfo v1.79 actually prints (`uptime`, `kernel version`, `product type`, `product version`, `service pack`, `kernel build number`, `registered organization`, `registered owner`, `ie version`, `system root`, `processors`, `processor speed`, `processor type`, `physical memory`, `video driver`); multi-word labels are quoted
- only tokens that end before the cursor count as consumed, so editing an earlier token on the line completes that token

## Registration

```powershell
Register-ArgumentCompleter -Native -CommandName @('psinfo', 'psinfo.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $results = @(Complete-PsInfo -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition)
    # An empty answer hands the word to PowerShell's file completion, which enumerates a UNC word
    # (\\host\share or //host/share, bare or FileSystem::-qualified) on the network; $null is a
    # handled answer that stops it.
    if ($results.Count -eq 0 -and [string]$wordToComplete -match '^[''"]?@?((Microsoft\.PowerShell\.Core\\)?FileSystem::)?[\\/]{2}') {
        return $null
    }

    $results
}
```

## Limitations / notes

- Filter hints are a static list of the labels PsInfo prints; they are not discovered live.
- Remote computer discovery is intentionally not attempted.

