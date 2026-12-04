# xcopy completer

## What it completes / overview

`xcopy_completer.ps1` registers a native argument completer for `xcopy` and `xcopy.exe`.

The completer builds a cached switch catalog from local `xcopy.exe /?` output, then layers value-aware handling on top for the two inline-value switches that benefit most from it:

- `/D[:date]`
- `/EXCLUDE:file1[+file2][+file3]...`

It also completes positional source and destination paths with trailing backslashes for directories. A name with spaces or PowerShell metacharacters is quoted (single quotes by default, or the quote you typed, including typographic quotes) so it reaches `xcopy.exe` as one literal argument. A name starting with a dash is completed as `.\-name` so PowerShell does not read it as a parameter, and a typed `.\` or `./` prefix is kept.

## Registration and command names

The script ends by calling:

```powershell
Register-ArgumentCompleter -Native -CommandName 'xcopy', 'xcopy.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Xcopy -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it into the current session with:

```powershell
. .\xcopy_completer.ps1
```

## How completion works

### Initialization

On first use, the script creates `$script:XcopyCompletionCatalog` and:

- resolves `xcopy.exe` as an application (a function or alias of that name is never run) and starts that resolved path with `/?`, stdin closed and a 5-second limit after which the process is killed and the static entries are used
- parses option tokens and their descriptions from the local help text, including a token printed alone on its line (`/EXCLUDE:file1[+file2][+file3]...`) whose description starts on the following lines
- expands the documented `/[-]SPARSE` syntax into separate `/SPARSE` and `/-SPARSE` entries
- merges help-derived options with small static metadata for `/D`, `/EXCLUDE` and `/?` (help never lists `/?` as an option line)

The resulting cache is reused on later completions in the same session.

### Positional argument handling

The completer treats the first two non-switch arguments as:

1. `source`
2. `destination`

While fewer than two positional arguments have been supplied:

- non-switch completion returns filesystem path suggestions, filtered during enumeration on the typed leaf and capped at 500 entries so very large directories such as `%TEMP%` stay responsive
- a blank token also includes option suggestions, because `xcopy` switches remain valid anywhere on the command line
- only a local file system directory is enumerated, here and for `/EXCLUDE:` values: a UNC parent (`\\server\share\` or `//server/share/`), a mapped network drive or another provider's path gets the typed word back unchanged, so PowerShell's own file completion does not retry it on Tab
- a word starting with two separators in any spelling (`//`, `/\`) is a UNC path, not a switch, so it takes this path route

After both positional arguments are present, a blank token returns option suggestions only. A typed non-switch word there (usually the rest of an unquoted path with spaces) takes the same path route: a local parent is listed and a nonlocal one is echoed, so PowerShell's own file completion does not retry it.

### Switch and inline value handling

If the current token starts with `/` (but not `//` or `/\`), the completer first checks for inline-value forms and then falls back to switch-name completion.

Supported inline-value completions:

- `/D:` suggests a few reasonable `m-d-yyyy` and `MM-dd-yyyy` samples
- `/EXCLUDE:` completes paths to exclude-list files; directories are offered with a trailing `\` so the file can live outside the current directory
- `/EXCLUDE:file1+...` continues completing the segment after the last `+`
- when a path needs quoting, the whole word is quoted (`'/EXCLUDE:a b.txt'`), whether the quote was typed before the switch or after the colon

Regular switch-name completion comes from the parsed local help surface, so entries such as `/A`, `/M`, `/COMPRESS`, `/NOCLONE`, `/SPARSE`, and `/-SPARSE` track the installed `xcopy.exe`.

## Dependencies or external command expectations

This completer expects:

- `xcopy.exe` to be available as an application on `PATH`
- local filesystem access for path completion (network locations are not enumerated)
- local `xcopy.exe /?` output to remain the authoritative switch source

## Usage / loading example

```powershell
. .\xcopy_completer.ps1

xcopy .\src\ .\out\ <TAB>
xcopy /D:<TAB>
xcopy /EXCLUDE:<TAB>
xcopy .\src\ .\out\ /SP<TAB>
```

## Limitations / notes

- `/D:` suggestions are sample date stubs, not validated calendar parsing.
- `/EXCLUDE:` path chaining is based on the last `+` in the token and does not try to parse nested quoting edge cases.
- Destination completion only suggests existing paths; it does not invent new file or directory names.
