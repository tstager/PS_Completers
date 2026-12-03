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
  - `\\<computer>`
  - `\\localhost`
  - `\\*`
  - `@file`
- Remote auth (offered only after a remote target and before the account):
  - `-u` -> `<username>`, `<domain\user>`, filtered by the typed prefix; a typed user name that matches neither is echoed back so Tab never overwrites it
  - `-p` -> `<password>`
- Singleton switches: `-nobanner`, `-accepteula` (accepted by the binary, never printed by its help), `-?`, `/?`
- Account slot:
  - `<account>`
  - `<domain\account>`
  - representative examples such as `Administrator`
  - hints are filtered by the typed prefix, so `Adm<Tab>` narrows to `Administrator`
- New password slot:
  - returns `<new-password>` when blank
  - echoes the whole user-typed token when not blank (also with the cursor inside it), to suppress filesystem fallback without exposing secret-specific behavior
  - is handled before any `@file` lookup, so a new password that starts with `@` is never replaced by a filename
- Once both `<Account>` and `[NewPassword]` are present nothing else is offered, matching the usage line: a typed word is echoed unchanged and an empty position returns no completions, so no filenames are listed
- Only tokens that end at or before the cursor count as prior state, so editing an earlier switch mid-line still offers the switch list

## Registration

```powershell
Register-ArgumentCompleter -Native -CommandName @('pspasswd', 'pspasswd.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-PsPasswd -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
```

## Notes

- `@file` completion is offered only in the target slot, before the account, and is local-only and path-aware: a UNC parent in either spelling (`@\\host\share\`, `@//host/share/`), a mapped network drive or a non-filesystem location is never tested or enumerated, and the typed word is echoed unchanged. A name with spaces or PowerShell metacharacters is quoted as one argument (`'@sp ace.txt'`), keeping the quote style already typed, including typographic quotes. After a bare `@` that the parser split from its path (`@.\`), candidates are `('@.\path')` so the `@` stays valid.
- Domain-account syntax is represented as placeholders only; no directory lookups are attempted. A placeholder offered after a typed opening quote stays inside that quote (`'Administrator'`).

