# pspasswd completer

## What it completes / overview

`pspasswd_completer.ps1` registers a standalone native PowerShell completer for `pspasswd` and `pspasswd.exe`.

The completer is intentionally pure static and explicitly non-enumerating:

- it never probes remote systems
- it never inspects local accounts or domain accounts
- it never tries to reveal or complete passwords from stored values

Instead, it focuses on the documented syntax shapes for both local-account and domain-account usage.

## Key completion behaviors

- Remote preamble for local-account mode:
  - `\\<computer>`, which inserts `\\` to type the name after
  - `\\localhost`
  - `\\*`
  - `@file`, which inserts `'@.\'`: a bare `@file` would be PowerShell splatting, so the quoted start of a local `@file` path is inserted and a second Tab completes it
- Remote auth (offered only after a remote target and before the account):
  - `-u` -> `<username>`, `<domain\user>`, filtered by the typed prefix; a typed user name that matches neither is echoed back so Tab never overwrites it
  - `-p` -> nothing (see the password slots below)
- Singleton switches: `-nobanner`, `-accepteula` (accepted by the binary, never printed by its help), `-?`, `/?`
- Account slot:
  - `<account>`
  - `<domain\account>`
  - representative examples such as `Administrator`
  - hints are filtered by the typed prefix, so `Adm<Tab>` narrows to `Administrator`
- A `<name>` placeholder is only the menu label: `<` is a PowerShell redirection, so accepting one inserts an empty quoted value (`''`) to fill in.
- Password slots (`-p` and the new password):
  - never offer, insert or echo anything, whether or not a password has been typed: they return `$null`, which PowerShell reads as a handled answer with no completions, so the typed secret never appears in the menu and filesystem fallback does not run
  - are handled before any `@file` lookup, so a new password that starts with `@` is never replaced by a filename
- A typed UNC word (`\\server\share` or `//server/share`, bare or `FileSystem::`-qualified) that no slot answers gets `$null` as well, so PowerShell's own file completion never enumerates the share
- Once both `<Account>` and `[NewPassword]` are present nothing else is offered, matching the usage line: a typed word is echoed unchanged and an empty position returns no completions, so no filenames are listed
- Only tokens that end at or before the cursor count as prior state, so editing an earlier switch mid-line still offers the switch list

## Registration

```powershell
Register-ArgumentCompleter -Native -CommandName @('pspasswd', 'pspasswd.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $results = @(Complete-PsPasswd -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition)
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

- `@file` completion is offered only in the target slot, before the account, and is local-only and path-aware: a UNC parent in either spelling (`@\\host\share\`, `@//host/share/`), a mapped network drive or a non-filesystem location is never tested or enumerated, and the typed word is echoed unchanged. A name with spaces or PowerShell metacharacters is quoted as one argument (`'@sp ace.txt'`), keeping the quote style already typed, including typographic quotes. After a bare `@` that the parser split from its path (`@.\`), candidates are `('@.\path')` so the `@` stays valid.
- Domain-account syntax is represented as placeholders only; no directory lookups are attempted. An example offered after a typed opening quote stays inside that quote (`'Administrator'`).

