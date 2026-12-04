# claude_completer

PowerShell argument completer for the **Claude Code CLI** (`claude` / `claude.exe`).

## Installation

Dot-source the script from your PowerShell profile:

```powershell
. 'C:\path\to\Completers\claude_completer\claude_completer.ps1'
```

Or load it for the current session only:

```powershell
. .\claude_completer\claude_completer.ps1
```

## Registration

The completer registers a **native** `Register-ArgumentCompleter` for both
invocation forms that Claude Code resolves to on Windows:

| Registered name | Rationale |
| --- | --- |
| `claude`     | Bare command; resolves through the Windows app-execution alias |
| `claude.exe` | Explicit executable name used by some launchers and shells |

Both names share the same completer scriptblock.

## Coverage

### Top-level commands

`agents` · `attach` · `auth` · `auto-mode` · `doctor` · `gateway` · `import` · `install` · `logs` · `mcp` · `plugin` · `purge` · `respawn` · `rm` · `setup-token` · `stop` · `ultrareview` · `update`

Command aliases are normalised when routing context:

| Alias | Canonical |
| --- | --- |
| `plugins`    | `plugin` |
| `upgrade`    | `update` |
| `kill`       | `stop` |
| `plugin i`   | `plugin install` |
| `plugin new` | `plugin init` |
| `plugin remove` | `plugin uninstall` |
| `plugin autoremove` | `plugin prune` |
| `plugin marketplace rm` | `plugin marketplace remove` |

### Level-2 subcommands

| Command | Subcommands |
| --- | --- |
| `auth`      | `login` · `logout` · `status` · `help` |
| `auto-mode` | `config` · `critique` · `defaults` · `reset` · `help` |
| `mcp`       | `add` · `add-json` · `add-from-claude-desktop` · `get` · `list` · `login` · `logout` · `remove` · `reset-project-choices` · `serve` · `help` |
| `plugin`    | `configure` · `details` · `disable` · `enable` · `eval` · `init` · `install` · `list` · `marketplace` · `prune` · `tag` · `test` · `uninstall` · `update` · `validate` · `help` |
| `agents` / `attach` / `doctor` / `gateway` / `import` / `install` / `logs` / `purge` / `respawn` / `rm` / `setup-token` / `stop` / `ultrareview` / `update` | *(no L2 subcommands; own options/positionals)* |

### Level-3 subcommands

| Path | Subcommands |
| --- | --- |
| `plugin marketplace` | `add` · `list` · `remove` · `update` · `help` |

### Global flags

All global flags from the CLI surface are offered at the root command only. Commander subcommands do not inherit them, so inside `claude <command> ...` the completer offers just that command's context flags (next section) plus `--help`/`-h`:

| Type | Flags |
| --- | --- |
| Enum | `--effort` (low\|medium\|high\|xhigh\|max) · `--permission-mode` (acceptEdits\|auto\|bypassPermissions\|manual\|dontAsk\|plan) · `--output-format` (text\|json\|stream-json) · `--input-format` (text\|stream-json) · `--prompt-suggestions` (true\|false\|1\|0\|yes\|no\|on\|off) · `--autocompact` (auto, or a token count) · `--permission-prompts` (host\|none) · `--system-prompt-snapshot` (on\|off) |
| Boolean | `--allow-dangerously-skip-permissions` · `--ax-screen-reader` · `--background` / `--bg` · `--bare` · `--brief` · `--chrome` · `--continue` (`-c`) · `--dangerously-skip-permissions` · `--disable-slash-commands` · `--exclude-dynamic-system-prompt-sections` · `--fork-session` · `--forward-subagent-text` · `--help` (`-h`) · `--ide` · `--include-hook-events` · `--include-partial-messages` · `--no-chrome` · `--no-session-persistence` · `--print` (`-p`) · `--replay-user-messages` · `--restricted` · `--safe-mode` · `--strict-mcp-config` · `--tmux` · `--verbose` · `--version` (`-v`) |
| Optional-value | `--cloud` · `--debug` (`-d`) · `--resume` (`-r`) · `--teleport` · `--worktree` (`-w`) · `--remote-control` · `--from-pr` · `--prompt-suggestions` |
| String | `--agent` · `--agents` · `--append-system-prompt` · `--environment` · `--json-schema` · `--name` (`-n`) · `--remote-control-session-name-prefix` · `--session-id` · `--system-prompt` · `--model` · `--fallback-model` |
| Number | `--max-budget-usd` |
| Array | `--add-dir` · `--allowedTools` / `--allowed-tools` · `--betas` · `--disallowedTools` / `--disallowed-tools` · `--file` · `--mcp-config` · `--plugin-dir` · `--plugin-url` · `--setting-sources` · `--settings` · `--tools` |
| Path/dir | `--add-dir` (dir) · `--plugin-dir` (dir) · `--debug-file` (file) · `--mcp-config` (file) · `--settings` (file) |

### Global short aliases

`-c`=`--continue` · `-d`=`--debug` · `-h`=`--help` · `-n`=`--name` · `-p`=`--print` · `-r`=`--resume` · `-v`=`--version` · `-w`=`--worktree`

### Context-specific flags

| Context | Extra flags |
| --- | --- |
| `agents` | `--add-dir` · `--agent` · `--all` · `--allow-dangerously-skip-permissions` · `--cwd` · `--dangerously-skip-permissions` · `--effort` · `--json` · `--mcp-config` · `--model` · `--permission-mode` · `--plugin-dir` · `--restricted` · `--setting-sources` · `--settings` · `--strict-mcp-config` |
| `auth login` | `--claudeai` · `--console` · `--email` · `--sso` |
| `auth status` | `--json` · `--text` |
| `auto-mode critique` | `--model` |
| `gateway` | `--check` · `--config` |
| `import` | `--dry-run` · `--yes` |
| `mcp add` | `--callback-port` · `--client-id` · `--client-secret` · `--env` (`-e`) · `--header` (`-H`) · `--scope` (`-s`, local\|user\|project) · `--transport` (`-t`, stdio\|sse\|http) |
| `mcp add-json` | `--client-secret` · `--scope` (`-s`) |
| `mcp add-from-claude-desktop` | `--scope` (`-s`) |
| `mcp login` | `--no-browser` |
| `mcp remove` | `--scope` (`-s`) |
| `mcp serve` | `--debug` (`-d`) · `--verbose` |
| `install` | `--force` |
| `plugin configure` | `--json` · `--values-stdin` |
| `plugin disable` | `--all` (`-a`) · `--json` · `--scope` (`-s`, user\|project\|local) |
| `plugin enable` | `--json` · `--scope` (`-s`) |
| `plugin eval` | `--ablation` (none\|with-without) · `--allow-real-servers` · `--allow-tools` · `--case` · `--concurrency` (`-j`) · `--disallow-tools` · `--eval-dir` · `--json [path]` · `--judge-model` · `--keep-temp` · `--max-cost-usd` · `--mocks` (record\|off) · `--model` · `--no-publish` · `--no-scaffold` · `--output-dir` · `--publish-report` · `--report` · `--runs` · `--scaffold` · `--tag` · `--threshold` · `--trust-plugin` · `--verbose` |
| `plugin init` | `--author` · `--author-email` · `--description` · `--force` (`-f`) · `--with` |
| `plugin install` | `--accept-command` · `--config` · `--json` · `--marketplace` · `--registry` · `--scope` (`-s`) · `--yes` (`-y`) |
| `plugin list` | `--available` · `--data-size` (optional value, never consumes the next word) · `--json` |
| `plugin prune` | `--dry-run` · `--scope` (`-s`) · `--yes` (`-y`) |
| `plugin tag` | `--dry-run` · `--force` (`-f`) · `--message` (`-m`) · `--push` · `--remote` |
| `plugin uninstall` | `--json` · `--keep-data` · `--prune` · `--scope` (`-s`, user\|project\|local) · `--yes` (`-y`) |
| `plugin update` | `--accept-command` · `--json` · `--scope` (`-s`, user\|project\|local\|managed) · `--yes` (`-y`) |
| `plugin validate` | `--json` · `--profile` · `--strict` |
| `plugin marketplace add` | `--claudeai` · `--json` · `--scope` (user\|project\|local) · `--sparse` |
| `plugin marketplace list` | `--json` |
| `plugin marketplace remove` | `--json` · `--scope` (user\|project\|local) |
| `plugin marketplace update` | `--json` |
| `purge` | `--all` · `--dry-run` · `--interactive` (`-i`) · `--yes` (`-y`) |
| `respawn` | `--all` |
| `rm` | `--discard-unpushed` · `--force-remove-worktree` |
| `ultrareview` | `--json` · `--no-post` · `--post` · `--timeout` |

### Value slot completion

| Slot type | Behaviour |
| --- | --- |
| Enum flags | Offers the known choices |
| `--model` / `--fallback-model` | Offers the aliases and full-name example from `claude --help` (`fable`, `opus`, `sonnet`, `haiku`, `claude-fable-5`); free-form otherwise |
| `--setting-sources` | Offers `user`, `project`, `local`; comma-separated, free-form |
| Path flags (`--debug-file` · `--mcp-config` · `--settings`) | `CompleteFilename` |
| Dir flags (`--add-dir` · `--plugin-dir`) | `CompleteFilename` filtered to directories (`--plugin-dir` also accepts `.zip` files) |
| Number flags (`--max-budget-usd` · `--callback-port` · `--timeout`) | `<n>` menu label that inserts `''` (or keeps an inline `--flag=`), which also suppresses filesystem fallback |
| String / array flags | `<value>` menu label that inserts `''` (or keeps an inline `--flag=`), which also suppresses filesystem fallback |

### Positional completion

| Context | Positional behaviour |
| --- | --- |
| `install [target]` | `stable` · `latest` enum plus `<target>` placeholder |
| `import [source]` | `codex` · `gemini` · `cursor` enum, for the single source only |
| `attach` / `logs` / `respawn` / `rm` / `stop <id>` | `<id>` placeholder (background session id) |
| `ultrareview [target]` | `<target>` placeholder (PR number / base branch) |
| `mcp add <name> <commandOrUrl> [args...]` | `<name>` · `<commandOrUrl>` · `<arg>` placeholders |
| `mcp add-json <name> <json>` | `<name>` · `<json>` placeholders |
| `mcp get` / `mcp login` / `mcp logout` / `mcp remove <name>` | `<name>` placeholder |
| `plugin configure/details/disable/enable/install/uninstall/update <plugin>` | `<plugin>` / `<name>` placeholder |
| `plugin eval [target]` / `plugin init <name>` | `<target>` / `<name>` placeholder |
| `plugin tag [path]` / `plugin validate <path>` | First positional → `CompleteFilename` |
| `plugin test [dir]` / `purge [path]` | First positional → `CompleteFilename` filtered to directories |
| `plugin marketplace add <source>` | `<source>` placeholder |
| `plugin marketplace remove/update <name>` | `<name>` placeholder |

A positional placeholder is menu text only: accepting it in an empty slot
inserts `''` to fill in, because `<` would parse as a redirection.

Each positional slot is offered once. Only the variadic `[args...]` of
`mcp add` repeats its placeholder, so `claude install stable ` and
`claude attach abc ` offer options only.

## Inline `--flag=value` syntax

All enum, model, hint, and path/dir flags support the `--flag=value` inline
syntax.  Typing `claude --effort=` followed by Tab offers `low`, `medium`,
`high`, `xhigh`, `max`.  Number and string flags keep the typed prefix on their
placeholder (`--max-budget-usd=<n>`, `--name=<value>`).

An inline value is offered only for an option the current command level
accepts and that takes a value there, required or optional: `claude --version=`
(a boolean) and `claude plugin list --effort=` (a root-only option) offer
nothing.

## Design decisions

### Optional-value flags

`--debug`, `--resume`, `--worktree`, `--remote-control`, `--from-pr`, and
`--prompt-suggestions` accept an *optional* value.  The completer treats them
conservatively: they **never consume the next token** as a value, so a trailing
`claude --debug ` still routes to subcommand/positional completion rather than
swallowing the next word.  Their values are only offered through the explicit
inline form (`--prompt-suggestions=` offers the enum).  This avoids breaking
positional and subcommand routing after an optional-value flag.

### Both `claude` and `claude.exe`

Claude Code on Windows resolves through an app-execution alias, and some shells
or launchers invoke the explicit `claude.exe`.  Both names are registered with
the same scriptblock so completion works regardless of how the command is typed.

## Implementation style

- **Self-contained** single `.ps1` file; no external dependencies.
- **`Set-StrictMode -Version Latest`** throughout.
- **Safe to dot-source multiple times**; the script-scope
  `Register-ArgumentCompleter` call simply replaces any previous registration.
- **Static data** for all flags and subcommands (no runtime help parsing and no
  invocation of `claude` at completion time).  This avoids latency on every
  keystroke and is side-effect free.
- **Three command levels** tracked in the state machine (`$sub`, `$subsub`,
  `$sub3`), with alias normalisation as commands are matched.
- **Native convention detection** preserves compatibility with both the
  ReadLine `CompleteInput` path and the `TabExpansion2` path, so real runtime
  tab completion engages.

## Validation

```powershell
. .\claude_completer\claude_completer.ps1

# Top-level subcommands
(TabExpansion2 'claude ' 7).CompletionMatches.CompletionText

# Global flags
(TabExpansion2 'claude --' 9).CompletionMatches.CompletionText | Select-Object -First 5

# Enum value: --effort
(TabExpansion2 'claude --effort ' 16).CompletionMatches.CompletionText

# Enum value: --permission-mode
(TabExpansion2 'claude --permission-mode ' 25).CompletionMatches.CompletionText

# mcp subcommands and scope/transport enums
(TabExpansion2 'claude mcp ' 11).CompletionMatches.CompletionText
(TabExpansion2 'claude mcp add --scope ' 23).CompletionMatches.CompletionText
(TabExpansion2 'claude mcp add -t ' 18).CompletionMatches.CompletionText

# plugin tree and marketplace L3
(TabExpansion2 'claude plugin ' 14).CompletionMatches.CompletionText
(TabExpansion2 'claude plugin marketplace ' 26).CompletionMatches.CompletionText
(TabExpansion2 'claude plugin marketplace add --' 32).CompletionMatches.CompletionText
(TabExpansion2 'claude plugin update --scope ' 29).CompletionMatches.CompletionText

# purge options
(TabExpansion2 'claude purge --' 15).CompletionMatches.CompletionText

# Path/dir flag value
(TabExpansion2 'claude --add-dir ' 17).CompletionMatches | Select-Object CompletionText, ResultType

# claude.exe registration
(TabExpansion2 'claude.exe ' 11).CompletionMatches.CompletionText
```
