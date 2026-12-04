# just completer

## What it completes / overview

`just_completer.ps1` registers a native PowerShell argument completer for `just`.

This completer is intentionally thin. It does not maintain a repository-local command tree or parse `just --help`. Instead, it forwards the current command line to `just`'s built-in completion entrypoint and converts the returned rows into PowerShell completion results.

## Registration and command names

- Registers with: `Register-ArgumentCompleter -Native`
- Command names:
  - `just`
  - `just.exe`

The script registers a single native completer script block for `just`.

## How completion works

The completer script block:

1. Receives the standard native completer parameters: `$wordToComplete`, `$commandAst`, and `$cursorPosition`.
2. Lazily resolves the installed `just` executable with `Get-Command -Name just.exe, just -CommandType Application, ExternalScript` and reuses that resolved command name for later completions.
3. Projects `$commandAst.CommandElements` up to the cursor to literal argument text: string constants contribute their unquoted value, every other element contributes its raw extent text, and the element under the cursor is cut at the cursor and decoded by the PowerShell tokenizer, so `just "red^ blue"` sends `red`, not `"red`. Nothing the user typed is evaluated.
4. If the current word is empty, appends an empty argument so the upstream completer still sees an empty trailing argument position.
5. Starts the resolved `just` executable directly through `System.Diagnostics.ProcessStartInfo` with `--` followed by those arguments, `JUST_COMPLETE=powershell` set on the child process only, the child's working directory set to the session's current filesystem location (a child would otherwise inherit the process start directory, which `Set-Location` never updates, and search for the wrong justfile), stdin closed, and a 5-second timeout after which the child is killed and no results are returned.
6. Strips ANSI escape sequences from the captured output and splits it into lines.
7. Splits each returned line on a tab character:
   - column 1 becomes the completion text
   - column 2, when present, becomes the tooltip text
   - if no tab is present, the completion text is also used as the tooltip
8. Emits each row as a `System.Management.Automation.CompletionResult` with `ParameterValue` result type.

## Key completion behaviors / supported values

- Completion behavior is delegated to the installed `just` executable rather than defined statically in this repository.
- The script forwards the literal arguments up to the cursor, so upstream `just` completion can inspect subcommands, recipe names, flags, and value positions.
- When the cursor is after a space and there is no current word yet, the script intentionally preserves that empty argument slot before invoking `just`.
- Tooltip text comes from the second tab-separated field returned by `just`, when present.

## Dependencies or external command expectations

- Expects `Get-Command -Name just.exe, just -CommandType Application, ExternalScript` to resolve an installed `just` command from the current session.
- Expects the resolved command to support `JUST_COMPLETE=powershell`.
- Uses the local executable only; it does not make network calls.

The script now resolves `just` lazily through PowerShell command discovery instead of assuming a specific user profile or WinGet package directory. In practice this keeps the completer portable across machines and installation layouts while still invoking the locally installed `just` binary.

## Usage / loading example

```powershell
. .\just_completer.ps1
```

Example scenarios after loading:

```powershell
just <Tab>
just --<Tab>
just build <Tab>
```

## Limitations / notes

- The completer is a wrapper around `just`'s own completion output; coverage changes with the installed `just` version.
- If `Get-Command` cannot resolve `just`, the completer returns no results.
- Arguments are passed to `just` as an argument vector built from the AST; the completer never re-parses or evaluates the typed text, and the parent session's `JUST_COMPLETE` variable is never touched.
- There is no repository-local fallback if the upstream executable errors or returns no completions.
