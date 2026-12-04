# codex completer

## What it completes / overview

`codex_completer.ps1` is a tool-backed wrapper around the local `codex` CLI's
own PowerShell completion generator.

Instead of re-implementing the `codex` command tree in this repository, the
script runs `codex completion powershell`, rewrites the generated
self-registration into an invokable script block, and caches that script block
for later completion requests.

## Registration and command names

The repository script registers a native completer for:

```powershell
'codex', 'codex.cmd', 'codex.ps1'
```

That broader registration is intentional on Windows:

- `codex` is the normal command users type
- `codex.cmd` is the preferred native launcher path for generating completions
- `codex.ps1` can also be resolved by `Get-Command` in PowerShell sessions; it is
  completed, but never started on Tab

The generated upstream script currently self-registers only for `codex`, so the
wrapper removes that registration line and invokes the generated script block
directly for all three command names.

## How completion works

Execution flow:

1. `Set-StrictMode -Version Latest` is enabled.
2. On first completion request, the script resolves a launcher path, preferring
   `codex.cmd`, then `codex`, each as an application only. A `codex.ps1`
   launcher, function or alias is never started on Tab; without an application
   launcher only the value overlay below is offered.
3. It runs `completion powershell` against that resolved launcher with stdin
   closed, and captures stdout only, within a 5 s deadline and a 4 MB output cap. A launcher
   that fails, hangs or floods is killed with its child processes, and the load
   is not retried for 60 s.
4. It rewrites the generated `Register-ArgumentCompleter` line into a named
   script block assignment.
5. It compiles the rewritten source with `[scriptblock]::Create(...)` and caches
   the invoker in script scope.
6. Later completions reuse the cached invoker without re-running `codex`.

## Runtime quirks

- On this machine, `codex.cmd` emits a PATH update warning
  on stderr before printing the completion script. The wrapper suppresses stderr
  so only the generated PowerShell source is cached.
- The generated script is authoritative for command, subcommand, and option
  coverage, so completion behavior tracks the installed `codex` version.
- The upstream script only emits option and subcommand names, never option
  values, so the wrapper adds a small value overlay before delegating to it:
  `--sandbox`/`-s`, `--ask-for-approval`/`-a`, `--local-provider` and
  `exec --color` complete their documented closed sets (also in the
  `--opt=value` form), `-C`/`--cd`/`--add-dir` complete local directories (a
  UNC path in either slash spelling, or a path on a network drive, is echoed
  unchanged and never enumerated), and
  `codex completion <TAB>` offers `bash`, `elvish`, `fish`, `powershell`, `zsh`.
- The overlay also completes values from local codex state under `$CODEX_HOME`
  (default `~/.codex`), all read passively and re-parsed only when the file's
  size or write time changes:
  - session ids for `resume`, `fork`, `archive`, `delete`, `unarchive`,
    `exec resume`, `exec fork` and `queue --thread`, from
    `session_index.jsonl` (newest first; the list entry shows the thread name,
    and typing a thread-name prefix also matches)
  - model slugs for `-m`/`--model`, from `models_cache.json`
  - profile names for `-p`/`--profile`, from the `<name>.config.toml` files
  - plugin selectors for `plugin remove` and MCP server names for
    `mcp get|remove|login|logout`, from the `[plugins."..."]` and
    `[mcp_servers.*]` table headers in `config.toml` (names only, never values)
  - feature keys for `--enable`/`--disable` and `features enable|disable`,
    from the read-only `codex features list` (run once per session under the
    same deadline and output cap; removed features are skipped)
  These slots never fall back to the generated option list; an empty source
  leaves PowerShell's default completion. Every other slot still goes to the
  generated script.
- The overlay finds the subcommand by skipping options and the values of
  value-taking options (every one listed by `codex <cmd> --help`), so
  `codex --model=foo resume <TAB>`, `codex -m foo resume <TAB>` and
  `codex mcp login --scopes read <TAB>` still reach their state slots. Quoted
  words are read as the argument codex receives.
- After a standalone `--`, quoted or not, every word is an operand: the overlay
  offers no option names or `--opt=value` values and does not hand the word to
  the generated script. Positional state slots still complete (`codex resume --
  <TAB>` offers sessions); elsewhere PowerShell's default completion applies.
- A UNC word in any slot (`\\host\share`, `//host/share`, quoted, after
  `--opt=`, or `FileSystem::\\host\share`) that nothing else answers is echoed
  unchanged, so PowerShell's own file completion never looks the host up. This
  covers file-valued options such as `-i`/`--image` and `--ws-token-file`.
- Import time stays cheap because the script does not call `codex` until a real
  completion request occurs.

## Usage / loading example

```powershell
. "$PSScriptRoot\codex_completer.ps1"

# codex <TAB>
# codex exec <TAB>
# codex resume <TAB>
# codex --model <TAB>
# codex.cmd completion <TAB>
# codex.ps1 review <TAB>
```

## Limitations / notes

- If `codex` is not installed or `codex completion powershell` fails, the
  wrapper returns no completions.
- The wrapper depends on the current generated script shape continuing to expose
  a single inline `Register-ArgumentCompleter -Native -CommandName 'codex'`
  block.
- This implementation intentionally avoids top-level cache initialization,
  registration loops, and external command calls so it remains importer-safe.
