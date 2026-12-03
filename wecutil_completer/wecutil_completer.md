# wecutil completer

## What it completes / overview

`wecutil_completer.ps1` registers a standalone native PowerShell completer for `wecutil` and `wecutil.exe`.

It is a **help-driven** completer because `wecutil.exe` exposes its command-specific option surface through `wecutil COMMAND -?` help output.

The completer covers:

- top-level command aliases and long names such as `gs`, `get-subscription`, `ss`, `set-subscription`, and `qc`, `quick-config`
- command-specific `/option:value` tokens parsed from command help
- selected enum values for common high-value options like `/format:`, `/unicode:`, `/configurationmode:`, `/contentformat:`, `/transportname:`, `/credentialstype:` and `/transportport:`
- config-file path completion for `/c:` and `/config:`, which lists directories first so the tree can be navigated and prefers `.xml` files over the rest
- local subscription-name completion when `wecutil es` succeeds
- placeholder-only completion for risky or free-form values such as credentials, queries, event-source names, host names, certificate thumbprints, DNS subject lists, SDDL and descriptions

## Registration and command names

```powershell
Register-ArgumentCompleter -Native -CommandName @('wecutil', 'wecutil.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Wecutil -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\wecutil_completer\wecutil_completer.ps1
```

## Import-CompleterScript compatibility

The file keeps its top level compatible with `CompleterActions`:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

## Runtime quirks

- `wecutil.exe` uses command aliases plus long command names; the completer supports both.
- Option discovery is command-specific and is parsed lazily from `wecutil <command> -?` help text. Only a bare `/spec (LongName)` line is treated as an option header; wecutil's prose wraps onto lines that also start with a slash (`/hi (HeartbeatInterval) or /dmlt ... may only be specified`), and those would otherwise manufacture bare options the tool rejects.
- Value models are keyed by command first and by option token second, because the same token can mean different things per command: `/q:` is `Quiet` (true/false) under `qc` and a free-form `QUERY` string under `ss`.
- Local subscription enumeration may fail if the Event Collector service or RPC path is unavailable; when that happens the completer falls back to placeholders. Only an enumeration that exits with code 0 supplies names (wecutil exits with the Win32 error code on failure), and every non-empty line of it is a name in whatever script it is written, so a subscription named in Japanese or Cyrillic is offered too.
- Free-form query, credential, and event-source slots intentionally avoid remote probing.
- Subscription IDs and paths are quoted when they contain whitespace, a PowerShell metacharacter (`{ } ( ) ; , | & < > ' " `` ` `` $ @ #`) or a typographic quote. The completer keeps the quote the user opened the word with (straight or typographic) and defaults to single quotes, doubling single quotes inside them and backtick-escaping `` ` ``, `"` and `$` inside double quotes.
- PowerShell replaces the whole word under the cursor, so the completer matches and echoes the whole word, including any text after the cursor: Tab inside `sub1`, `a.xml` or `/f:XML` never offers a candidate that drops the typed tail. Whitespace inside an open quote stays part of the word, so `"C:\some dir ` still completes paths.
- Words are read the way PowerShell reads them: a backtick-escaped space keeps a bare word whole (``Sub` O`` matches `Sub One`), also when it is the last character before the cursor (``Sub` `` still offers `'Sub One'`), and settled words route by their value, so a quoted `"gs"` or `'gs'` selects the `gs` command like the bare spelling.

## Validation examples

```powershell
wecutil 
wecutil gs 
wecutil gs sub1 /f:
wecutil ss /c:
wecutil cs .\
wecutil qc /q:
wecutil.exe gr sub1 
```
