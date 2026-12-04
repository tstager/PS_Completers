# psmux completer

## What it completes / overview

`psmux_completer.ps1` registers a native PowerShell completer for `psmux` and `psmux.exe`.

The completer is static-first, authored from the local `psmux.exe --help` output. It covers the documented command families, common aliases, global options, and the most prominent value-bearing flags.

## Registration and command names

The script registers:

- `psmux`
- `psmux.exe`

with:

```powershell
Register-ArgumentCompleter -Native -CommandName @('psmux', 'psmux.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Psmux -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
```

## Supported completion behavior

- Root completion suggests the documented session, window, pane, copy-buffer, key-binding, configuration, layout, and display commands, including aliases like `new`, `attach`, `ls`, `splitw`, and `selectl`, plus `kill-server` and `detach-client`/`detach`.
- Global options such as `-f`, `-L`, `-S`, and `-t` are available from the root and from subcommands. A documented command without its own option table (for example `ls` or `kill-window`) offers only the root switches after the command word.
- Option tokens match case-sensitively, so `new-session -s` (session name) never binds to the root `-S` (socket path).
- `new-session -s` / `new -s` and the session-targeted flags `attach-session -t`, `kill-session -t`, `switch-client -t` and `detach-client -s` offer local session names when `psmux ls` succeeds (stdin closed), plus a `<session-name>` placeholder.
- `detach-client` offers `-t <client>`, `-s <session>`, `-a` and `-P`; `bind-key -T` offers the key tables `prefix`, `root`, `copy-mode` and `copy-mode-vi`.
- `split-window -c`, `new-window -c`, and `source-file` complete local filesystem paths. A UNC path (`\\host\share` or `//host/share`), a mapped network drive or a non-filesystem location is never enumerated. The whole word is checked, wherever the cursor sits in it, and the whole typed word is echoed unchanged; with no typed text left of the cursor (an empty word in a non-filesystem current location, or the cursor before `\\host`) nothing is offered, so PowerShell's own file completion does not list that location either.
- In every other slot (command tails after `--` or in `run-shell`, `if-shell`, `pipe-pane`, `bind-key` and `set-hook`, names, values and targets) a typed word that names a share (`\\host\share` or `//host/share`), a folder on a mapped network drive or another provider's location and matches no candidate gets a handled no-result, so PowerShell's own file completion does not retry it on Tab. A typed local path with no candidate still falls back to PowerShell's file completion.
- `select-layout` suggests the built-in presets: `even-horizontal`, `even-vertical`, `main-horizontal`, `main-vertical`, and `tiled`.
- `set-option` suggests documented option names and value hints for common booleans and enums such as `mode-keys`, `status-position`, `cursor-style`, and `bell-action`; every `*-style` option (and `status-bg`/`status-fg`) completes the documented style grammar (`fg=`/`bg=` followed by a colour, `bold`, `dim`, `underscore`, `italics`, `reverse`, named colours, `colour0`-`colour255`, `#RRGGBB`) one comma-separated segment at a time. A value with a segment starting with `#` is inserted quoted (`'#RRGGBB'`, `'bold,#RRGGBB'`), because a bare `#` at the start of a word or after a comma starts a PowerShell comment.
- The `<session-name>`, `<client>`, `<window-name>`, `<value>`, `<query>`, `<command>` and `<path>` placeholders show as written in the menu but are inserted as one quoted literal (`'<session-name>'`) to edit, never as `<` redirection; the `@1`/`@2` window ids of `-t` are inserted quoted too (`'@1'`), because a bare `@1` splats `$1`.
- `send-keys` offers key names including `Enter`, `Escape`, arrow and navigation keys, `C-`/`M-` chords and `F1`-`F12`; a value consumed by `-t` is not counted as the key operand.
- `display-message` offers every documented format variable (`#S`, `#W`, `#I`, `#F`, `#P`, `#T`, `#D`, `#H`, `#h`) and the conditional, comparison, substitution, truncation, basename, dirname and literal forms. They are inserted quoted (`'#S'`), because a bare `#` starts a PowerShell comment; an open quote is matched by its text and kept.
- After the documented `--` pass-through (`new-session -- <cmd>`, `new-window -- <cmd>`) the completer offers executable names. An empty word offers only the common shells (`pwsh`, `powershell`, `cmd`, `python`, `git`); once a prefix is typed it also matches up to 20 executables from `PATH`, scanned once per session and rescanned when `PATH` changes. Network-backed `PATH` entries (UNC or mapped network drives) are skipped before any existence check. A name with spaces or PowerShell metacharacters (`Alpha App.exe`) is inserted as one quoted argument, as is the `cmd /K` value of `default-command`.
- Matching uses the text left of the cursor: with the cursor after `sele` in `psmux seleZZZZ`, Tab offers the `select-*` commands and replaces the whole word. Switches match case-sensitively (`new -s` offers `-s`, not `-S`) and each is listed once.

## Dependencies or external command expectations

The completer was authored from the local `psmux.exe --help` output. During completion it may safely call `psmux ls` to offer local session-name hints; only a native `psmux` application is started, never a `psmux.ps1`, function or alias of that name. It does not enumerate remote systems or network paths, or perform network operations.

## Usage / loading example

```powershell
. .\psmux_completer\psmux_completer.ps1
```

Example scenarios:

```powershell
psmux <TAB>
psmux new -s <TAB>
psmux attach -t <TAB>
psmux split-window -c <TAB>
psmux select-layout <TAB>
psmux set -g <TAB>
```

## Limitations / notes

- The command grammar is static rather than recursively queried from the runtime, so new upstream subcommands will require script updates.
- Several free-form command tails such as `run-shell`, `pipe-pane`, and `if-shell` use executable-name hints and placeholders instead of shell parsing.
- Target suggestions are intentionally conservative examples plus local session names when available.
