# systeminfo completer

## What it completes / overview
`systeminfo_completer.ps1` registers a native PowerShell completer for `systeminfo` and `systeminfo.exe`.

The implementation is intentionally small and mostly static because `systeminfo` has a very small command surface:
- it seeds the known singleton switches `/S`, `/U`, `/P`, `/FO`, `/NH`, and `/?`
- it provides value completions for `/S` and keeps the `/U` and `/P` value slots free of filesystem fallback
- it provides fixed value completion for `/FO`
- it follows real runtime ordering flexibility for `/S`, `/U`, and `/P` instead of over-constraining to the printed syntax nesting

The completer is designed for real `TabExpansion2` use and to suppress unhelpful filesystem fallback for the value-taking switches.

## Registration and command names
- Registers with `Register-ArgumentCompleter -Native`
- Command names: `systeminfo`, `systeminfo.exe`
- The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'systeminfo', 'systeminfo.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-Systeminfo -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

The file also enables `Set-StrictMode -Version 2.0`.

## How completion works
### Catalog initialization
The script-scoped `$script:SysteminfoCompletionCatalog` holds:
- `Initialized`
- `SwitchOrder`
- `SwitchInfo`
- `FormatValues`

`Initialize-SysteminfoCompletionCatalog` initializes a built-in static catalog for the known switch set.

### Token-state parsing
The completer:
- reads command elements from `$commandAst`
- takes the current token from the element under the cursor, cut at the cursor, so words right of the cursor never feed the state (`/FO C<Tab> /NH` still offers `CSV`)
- reads each earlier token by the value `systeminfo` receives, so a quoted `"LIST"` or `'LIST'` counts as `LIST`
- matches the current token by its value too: an open quote of either kind, ASCII or typographic, is dropped before matching, so `/FO 'C<Tab>` and `/FO "C<Tab>` both offer `CSV` and `/S 'l<Tab>` offers `localhost`
- scans those earlier tokens to determine:
  - which singleton switches are already present
  - whether the current position is the value for `/S`, `/U`, `/P`, or `/FO`
  - the currently chosen `/FO` value, if any

That state is what keeps the completer reliable under normal registration and `TabExpansion2` usage.

## Key completion behaviors / supported values
### Root switch completion
At the root, the completer suggests the known switches and suppresses duplicates.

Behavior highlights:
- `/?` is treated as terminal and is only suggested before any other switch is present
- `/U` is only suggested once `/S` is present, and `/P` only once `/U` is present, because runtime rejects them otherwise (`/U can be specified only when /S is specified.`, `/P can be specified only when /U is specified.`); within that dependency the order is free, because runtime checks presence rather than position
- `/NH` is not suggested after `/FO LIST`
- singleton switches are suppressed once already used
- once `/?` is already present, the completer returns `$null`, a handled answer with no completions, so filesystem fallback does not run either

### `/S` value completion
For `/S`, the completer offers:
- `localhost`
- `\\localhost`

The tooltip names the expected value (a remote computer name or IP address); metasyntax such as `<computer-name>` is not inserted, because it is not a valid argument. If the user is already typing a value that does not match, the completer echoes the current token back as a value completion so PowerShell does not fall back to filesystem suggestions.

### `/U` value completion
For `/U`, there is no value to suggest. An empty slot returns `$null`, which PowerShell treats as handled with no completions, so no filenames are offered; a typed user name is echoed back as a value completion.

### `/P` value completion
For `/P`, the completer offers nothing and never echoes a typed password into the menu or the completion text. It returns `$null`, so PowerShell's filesystem fallback does not run either. If the user starts another switch after `/P`, the completer allows switch completion so the optional password can be omitted and prompted interactively.

### `/FO` value completion
`/FO` completes:
- `TABLE`
- `LIST`
- `CSV`

If `/NH` is already present earlier on the command line, `/FO` is restricted to:
- `TABLE`
- `CSV`

That keeps the value suggestions aligned with the known `/NH` compatibility rule. A typed prefix that matches no format returns `$null`, so PowerShell does not offer file names in the `/FO` slot.

## Dependencies or external command expectations
- No dynamic discovery is required
- The completer is fully self-contained and uses a static command model for the known `systeminfo` switch surface

## Usage / loading example
```powershell
. "$PSScriptRoot\systeminfo_completer.ps1"

# Example completions
# systeminfo <TAB>
# systeminfo /S <TAB>
# systeminfo /S localhost /U <TAB>
# systeminfo /FO <TAB>
# systeminfo /NH /FO <TAB>
```

## Limitations / notes
- The completer is intentionally permissive rather than fully modeling every invalid combination.
- It does not attempt network discovery, account discovery, or password prompting.
- `/NH` is suggested before `/FO` because runtime accepts `/NH /FO TABLE` and `/NH /FO CSV`.
- `/S`, `/U`, and `/P` are suggested in a more flexible order than the printed help because local runtime probing showed that `systeminfo.exe` accepts them out of the canonical sequence; only the parent dependency (`/U` needs `/S`, `/P` needs `/U`) is enforced, and only against switches typed before the cursor.
- Value suggestions are there to improve the native completion experience; they are hints, not validation.
