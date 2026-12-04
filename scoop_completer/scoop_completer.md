# scoop completer

## What it completes / overview

`scoop_completer.ps1` registers a standalone native PowerShell completer for `scoop`, `scoop.ps1`, and `scoop.cmd`.

It uses a hybrid, static-first model:

- static command-family routing for Scoop's stable command surface
- cached local discovery for installed apps, buckets, aliases, shims, cache entries, and config keys
- local bucket-manifest name completion when the user has typed a prefix
- path-aware completion for import, manifest, and shim target paths
- placeholder-oriented suggestions for free-form query, URL, repo, command, and passthrough slots

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName @('scoop', 'scoop.ps1', 'scoop.cmd') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-ScoopNative -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\scoop_completer\scoop_completer.ps1
```

## Import and runtime behavior

The top level stays compatible with `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter` call

All runtime probing is lazy and happens from helper functions during completion.

## How completion works

### Static command routing

The completer hard-codes Scoop's stable top-level commands and nested verb families such as:

- `alias add|rm|list`
- `bucket add|list|known|rm`
- `cache show|rm`
- `shim add|rm|list|info|alter`
- `config rm`

Commands that take several apps or shims (`install`, `download`, `uninstall`, `update`, `cleanup`, `hold`, `unhold`, `reset`, `virustotal`, `cache show|rm`, `shim rm|list`, and the pass-through arguments of `shim add`) keep offering values after the first one; every other command stops offering operands once its slots are filled (`scoop help list <TAB>` offers no second topic). An empty answer hands the slot to PowerShell's own file-name completion, so `scoop help list <TAB>` lists the current directory.

### Cached local value sources

When a slot benefits from real local state, the completer reads the same files Scoop's own list verbs read, without starting a `scoop` process (cached for 60 seconds):

- installed apps (`scoop list`): the directories under `<root>\apps` and `<global>\apps`, excluding `scoop`
- bucket names: `<install>\apps\scoop\current\buckets.json` (`scoop bucket known`) and the directories under `<root>\buckets` (`scoop bucket list`)
- shim names (`scoop shim list`): `*.shim` and `*.ps1` base names under `<root>\shims` and `<global>\shims`
- alias names (`scoop alias list`): the sorted names under `alias` in Scoop's `config.json` (the portable `<install>\config.json`, else `$XDG_CONFIG_HOME` or `~\.config\scoop\config.json`); an `alias` value that is not a JSON object yields no names, and no config values are ever offered
- cache entries (`scoop cache show`): `<app>#<version>#...` files in `$SCOOP_CACHE`, `cache_path`, or `<root>\cache`
- the active Scoop root's `buckets\*\bucket\*.json` tree for locally available manifest names

A name read from disk is inserted as one literal argument: when it contains whitespace or a PowerShell metacharacter (for example a shim named `demo tool`, or `demo@3.0 beta` from a version directory) it is quoted, in the quote you typed or single quotes by default, while the menu shows the raw name.

The directories follow Scoop's `lib\core.ps1`: `<install>` is the root Scoop itself runs from (the parent of the `shims` directory holding the `scoop` shim on `PATH`); `<root>` is `$SCOOP`, the `root_path` config value, `<install>`, or `~\scoop`; `<global>` is `$SCOOP_GLOBAL`, the `global_path` config value, or `%ProgramData%\scoop`.

### Enum and config value hints

The completer suggests documented enums such as:

- `--arch` -> `32bit`, `64bit`, `arm64`
- config booleans -> `$true`, `$false`, inserted unquoted so that PowerShell passes a boolean (a quoted `'$false'` would be stored as a non-empty string)
- `scoop_branch` -> `master`, `develop`
- `default_architecture` -> `64bit`, `32bit`, `arm64`
- `shim` -> `kiennq`, `scoopcs`, `71`

### Path and placeholder handling

Real path completion is used only when the current slot is path-bearing and the user is entering a path-like token, for example:

- `scoop import .\`
- `scoop install .\`
- `scoop shim add myshim .\`

Free-form slots intentionally use placeholders to suppress noisy filesystem fallback, for example:

- `scoop search `
- `scoop create `
- `scoop bucket add <name> `
- `scoop shim add myshim target.exe -- `

A placeholder is menu text: accepting one inserts it single-quoted (`'<app-or-manifest>'`), one literal argument to replace, never redirection syntax.

Path completion enumerates local directories only. A UNC path in either slash spelling (`\\host\share`, `//host/share`, the bare host `//host` included) or a path on a network drive is echoed unchanged and never looked up; a `//` word is a path, not a `/?` switch prefix. A UNC word in a slot with no completion of its own (an operand past the last positional) is echoed too, so PowerShell's own file completion never looks the host up.

The secret config values `gh_token` and `virustotal_api_key` complete to nothing at all: a typed value is never echoed into the menu, and PowerShell's file completion does not run in its place.

## Usage examples

```powershell
scoop
scoop install -
scoop install --arch 
scoop install 7zip@
scoop info main/
scoop uninstall
scoop bucket add
scoop config default_architecture
scoop import .\
scoop shim add myshim .\
```

## Dependencies or external command expectations

- Expects Scoop to be installed and resolvable as `scoop`, `scoop.ps1`, or `scoop.cmd` for dynamic local discovery
- Falls back to placeholder-oriented suggestions when runtime discovery returns nothing
- Uses only local filesystem and local Scoop metadata sources

## Limitations / notes

- The completer does not call `scoop search` during completion, so remote or very broad app discovery is not attempted on every keypress.
- The full set of local bucket manifest names is only offered after the user has started typing a prefix, to avoid dumping a very large list on empty input; on an empty word `install` and `download` offer the `<app-or-manifest>` placeholder plus the first 200 local manifest names (not the installed apps, which `scoop install` skips as already installed).
- `app@version` completes the versions found under `<root>\apps\<app>\` (excluding `current`) plus the manifest's `version`; with none found it offers the `app@<version>` placeholder, inserted as one quoted literal (`'app@<version>'`). `bucket/app` scopes the manifest scan to that bucket.
- `--option=value` is deliberately not completed because scoop's `getopt` rejects that form (`Option --arch=64bit not recognized`); only the space-separated `--arch <value>` form is offered.
- Every subcommand offers `-h`/`--help`/`/?`, and the root offers `-v`/`--version` too, mirroring `bin\scoop.ps1`'s dispatch.
- `download` exposes exactly its own getopt surface (`-f`/`--force`, `-s`, `-u`, `-a`), `depends` takes `-a`/`--arch` and `reset` takes `-a`/`--all`.
- `info`, `cat`, `home` and `depends` list the installed apps on an empty word and the full manifest set once a prefix is typed.
