# code-insiders completer

## What it completes / overview

`code_insiders_completer.ps1` registers a standalone native PowerShell completer for `code-insiders` and `code-insiders.cmd`.

It uses a hybrid static-first model:

- static command metadata derived from the local VS Code Insiders CLI help surface
- nested routing for `chat`, `serve-web`, `agent` (`host`, `ps`, `stop`, `kill`, `logs`, `endpoints`), `tunnel`, `tunnel user`, and `tunnel service`
- cached local extension ID discovery from `code-insiders.cmd --list-extensions`
- profile names for `--profile` and `chat --profile`, read from the local `storage.json`
- real file and directory completion for path-bearing switches
- placeholder-oriented suggestions for prompts, locales, JSON, names, and other free-form values

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName @('code-insiders', 'code-insiders.cmd') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-CodeInsidersNative -CommandAst $commandAst -CursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\code_insiders_completer\code_insiders_completer.ps1
```

On this machine, `code-insiders` and `code-insiders.cmd` are the actual invokable wrapper names. The local help text refers to `code-insiders.exe` and `code-tunnel-insiders.exe`, but the completer registers the names that PowerShell users actually invoke here.

## Import and runtime behavior

The top level stays compatible with `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter` call

All runtime probing is lazy and cached inside helper functions.

## How completion works

### Static command routing

The completer hard-codes the stable command tree observed from the local CLI help:

- root options plus subcommands `chat`, `serve-web`, `agent`, `tunnel`
- `agent` subcommands `host`, `ps`, `stop`, `kill`, `logs`, `endpoints`, each with its own option block (`--address`, `--tunnel`, `--json`, `-a/--all`, `--instance-id`) and a `<SESSION>` placeholder for `stop` and `logs`
- `tunnel` subcommands `prune`, `kill`, `restart`, `status`, `rename`, `unregister`, `user`, `service`; the six leaf verbs accept only `-h/--help` plus the clap GLOBAL OPTIONS (`--cli-data-dir`, `--verbose`, `--log`), as their `--help` documents
- `tunnel user` subcommands `login`, `logout`, `show`
- `tunnel service` subcommands `install`, `uninstall`, `log`

### Enum-aware value completion

It suggests documented enum values such as:

- `--log` -> `critical`, `error`, `warn`, `info`, `debug`, `trace`, `off`
- `--sync` -> `on`, `off`
- `--locate-shell-integration-path` -> `bash`, `pwsh`, `zsh`, `fish`
- `chat --mode` -> `ask`, `edit`, `agent`

### Cached local extension IDs

When completing extension-oriented switches, the completer lazily captures and caches:

```powershell
code-insiders.cmd --list-extensions
```

The call runs with standard input closed and one five-second deadline that covers both the end of its output and its exit, so a descendant that keeps the output pipe open after the launcher exits cannot stretch the wait. Output is captured into a fixed 1 MB buffer; a child that writes more, or has not finished by the deadline, is killed with its process tree. The empty result is cached like any other, so the next Tab within the cache lifetime (two minutes) does not wait again.

That local cache is used for:

- `--uninstall-extension`
- `--disable-extension`
- `--enable-proposed-api`
- `--install-extension` when an extension ID prefix is already being typed

### Profile names

`--profile` (root and `chat`, separate or attached `--profile=`) offers `Default` plus every `userDataProfiles` name in `%APPDATA%\Code - Insiders\User\globalStorage\storage.json`, then a trailing `<profile>` placeholder for a new name. The CLI resolves profiles by exact, case-sensitive name (`Profile 'rust' not found.`), so the completer emits the stored spelling; typed prefixes match case-insensitively. The file is read with .NET APIs (no process) and cached until its write time changes; a missing or half-written file yields just `Default`. Names with whitespace or argument-mode metacharacters are quoted (single quotes by default, the user's own quote character when one was typed).

### Path and placeholder handling

Real path completion is used for switches such as:

- `--diff`, `--merge`, `--add`, `--remove`
- `--user-data-dir`, `--extensions-dir`
- `chat --add-file`
- `serve-web --connection-token-file`, `--server-data-dir`, `--default-folder`, `--default-workspace`
- `agent --connection-token-file`, `--server-data-dir`, `--user-data-dir`
- `tunnel --server-data-dir`

Attached `--option=value` completion keeps the `--option=` prefix on every result, including the `--log=`, `--goto=` and `--install-extension=` slots. After the `--` end-of-options marker only paths are offered, also for a word shaped like an attached option (`-- --sync=o`). Where a slot has real values (log levels, chat modes, installed extension IDs) they are listed first and the placeholder last; once text has been typed into a free-form slot the completer returns nothing rather than echoing the typed text.

Free-form slots intentionally use placeholders (for an empty value) to suppress noisy filesystem fallback, including:

- `chat <prompt>`
- `--locale`
- `--category`
- `--add-mcp`
- `tunnel rename <name>`

A placeholder is menu text: accepting one inserts it single-quoted (`'<name>'`), one literal argument to replace, never redirection syntax.

Path completion enumerates local directories only. A UNC path in either slash spelling (`\\host\share`, `//host/share`) or a path on a network drive is echoed unchanged and never looked up. A provider-qualified path (`FileSystem::\\host\share`) is treated like its bare form, and a UNC word in a slot with no path completion of its own (`tunnel \\host\share`) is echoed too, so PowerShell's own file completion never looks the host up.

## Usage examples

```powershell
code-insiders --
code-insiders --log=
code-insiders --locate-shell-integration-path=
code-insiders chat --mode
code-insiders chat -a .\
code-insiders tunnel
code-insiders tunnel user
code-insiders serve-web --server-data-dir .\
code-insiders.cmd --install-extension
```

## Dependencies or external command expectations

- Expects `code-insiders` or `code-insiders.cmd` to be resolvable for dynamic extension ID discovery
- Falls back to placeholder-oriented suggestions when runtime discovery returns nothing
- Uses only local CLI help and local installed extension state

## Limitations / notes

- The completer does not attempt to enumerate extension categories.
- Profile names come from the default user-data directory; a `--user-data-dir` on the same line is not consulted. `Default` is the English display name of the built-in profile; a localized VS Code uses a translated name.
- `--goto` uses a placeholder-oriented `file:line[:character]` value model and only performs direct path completion while the token still looks like a plain path.
- The tunnel subcommand help is surfaced through `code-insiders tunnel ...`, even though the underlying help text references `code-tunnel-insiders.exe`.
