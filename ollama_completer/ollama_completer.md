# ollama native argument completer for PowerShell

This standalone completer registers native tab completion for `ollama` and `ollama.exe`.

## Style

- Help-driven with a small lazy static overlay.
- Built-in help is the authoritative source for root commands, root flags, subcommand flags, and `launch` integrations: once a command's help parses, flags that exist only in the overlay are dropped, so a flag the installed build no longer has is never offered.
- Help is read only from a native `ollama` application; an `ollama.ps1`, function or alias of that name is never run on Tab.
- Root help is parsed on the first completion; each subcommand's help is parsed lazily the first time completion needs that command (one `ollama <cmd> --help` per command per session once it parses, stdin closed, 1.5 s timeout). Every root command the help lists is added to the map that routes a command to its help, so a command the static overlay does not know (`ollama audit --e`) still reaches its own flags; a static command the help does not list is no longer offered but still routes when typed. Help that is empty, times out or yields no commands or flags keeps the static overlay and is captured again after 30 s, not on every Tab.
- The pflag type token in help decides the value model: no type means a boolean switch (only the attached `--flag=true` / `--flag=false` takes a value, and `--flag=` offers both), `string[="true"]` means the value is only legal in the attached `--flag=value` form, `int`/`duration`/`string` get a typed placeholder; the overlay only refines the value kind (enum lists, path slots).
- Settled words are read by their constant value, so a quoted `'run'` or `"run"` routes like `run`. Whitespace inside an open quote stays part of the word (`create -f "my ` still completes `"my model.txt"`), and so does a backtick-escaped space outside quotes (``create -f my` m`` completes `'my model.txt'`). A quoted prefix in the command, `help` target, `launch` integration and enum slots (`'au`, `launch 'cl`, `--format='j`) is matched on its text and the candidates keep the typed quote (`'audit'`, `'claude'`, `--format='json'`).

## Coverage

- Root commands and root flags from `ollama --help`, with alias completions for:
  - `start` -> `serve`
  - `ls` -> `list`
- Subcommand flag completion for:
  - `run`
  - `create`
  - `show`
  - `pull`
  - `push`
  - `launch`
- `help` completion for root commands.
- `launch` integration completion from `ollama launch --help`.
- Inline `--flag=value` completion for:
  - `run --think=` and `run --truncate=` (the only legal form for these NoOptDefVal flags; typing the bare flag also offers its `--flag=value` forms, and a following token is treated as the prompt operand, not as the flag's value)
  - `run --format=`
  - `create --file=`
  - `launch --model=`
- Path completion for `create -f` / `create --file` (an unterminated opening quote is handled). `launch --config` is a boolean switch and takes no value. A typed folder on a share (`\\server\share\` or `//server/share/`), a mapped network drive or a non-filesystem drive is never listed and returns a handled no-result, so PowerShell's own file completion does not list it either.
- Enum completion for `create -q/--quantize`, `create --draft-quantize` (q4_0 ... q6_K) and `run --keepalive` (5m, 10m, 30m, 1h, 0, -1).
- Installed model names for the MODEL operand of `run`, `show`, `stop`, `rm`, `pull`, `push`, `create`, the SOURCE operand of `cp`, and `launch --model` / `--model=`. Names are read passively from the manifest tree (`<root>/manifests/<host>/<namespace>/<name>/<tag>`, root = `$env:OLLAMA_MODELS` or `~/.ollama/models`) and shown the way `ollama list` prints them (`name:tag`, `namespace/name:tag`, `host/namespace/name:tag`); internal `llamacpp:<sha256>` entries are skipped. No process is started and the server is never contacted; the list is cached per models root for 5 s (about 3 ms to rescan 18 manifests). A models root that is not local (a `\\server\share` or `//server/share` path, a mapped network drive or a non-filesystem drive) is never tested or enumerated, so model slots fall back to placeholders. An opening quote is kept on the emitted name.
- Placeholder operand completion (also the model fallback when no installed model matches) to suppress noisy filesystem fallback for:
  - `<model>`
  - `<source-model>`
  - `<destination-model>`
  - `<prompt>`

  A placeholder shows as written in the menu but is inserted as one quoted literal (`'<model>'`, `--model='<model>'`) to edit, never as `<` redirection.
- The models root is classified by its path root, so a local root on Linux or macOS is enumerated too.

## Runtime notes

- Validated against local `ollama` version `0.34.0`.
- Model discovery reads the manifest tree instead of running `ollama list`, which needs the server and can block or time out when it is unavailable.
- `launch --` passthrough is detected before generic switch handling, so completion stops after the bare passthrough marker.
- Command reconstruction uses `CommandAst.Extent.Text` from the command name onward plus `cursorPosition`; it does not rely on `CommandAst.ToString()`. Starting at the command name keeps an invocation operator (`& ollama run `, `. ollama run --format=`) out of the words.

## Import-CompleterScript compatibility

The top level stays importer-safe by limiting the script to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native -CommandName @('ollama', 'ollama.exe')` call

There are no top-level assignments, loops, helper invocations, or external command calls.

## Representative validation

Clean-session validation should cover:

```powershell
pwsh -NoProfile -Command '
. .\ollama_completer\ollama_completer.ps1
foreach ($s in @(
    "ollama ",
    "ollama -",
    "ollama help ",
    "ollama run ",
    "ollama run llama3 ",
    "ollama run --think ",
    "ollama run --think=",
    "ollama run --format=",
    "ollama create -f .\",
    "ollama create --file=",
    "ollama show ",
    "ollama cp ",
    "ollama rm ",
    "ollama launch ",
    "ollama launch c",
    "ollama launch claude --model ",
    "ollama launch claude --model=",
    "ollama launch claude -- ",
    "ollama ls ",
    "ollama start ",
    "ollama.exe "
)) {
    "INPUT=$s"
    (TabExpansion2 $s $s.Length).CompletionMatches |
        Select-Object -First 12 CompletionText, ResultType |
        Format-Table -AutoSize
    "---"
}
'
```

## Deliberate v1 limits

- No integration-specific passthrough parsing after `launch --`.
- Prompt slots intentionally use placeholders; model slots never query server state (running models for `stop` are not distinguished from installed ones).
