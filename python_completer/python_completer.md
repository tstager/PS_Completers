# python completer

## Overview

`python_completer.ps1` registers a standalone native PowerShell completer for:

- `python`
- `python.exe`

The completer is static-first and uses the locally derived `python --help` / `python --help-xoptions` surface as its source of truth. It does not shell out to Python during completion; the `-m` module list is read passively from the resolved interpreter's directories on disk.

## Covered surface

Root command-line forms modeled from help include:

- `-b`, `-bb`, `-B`
- `-c`, `-d`, `-E`
- `-h`, `-?`, `--help`
- `-i`, `-I`, `-m`
- `-O`, `-OO`, `-P`
- `-q`, `-s`, `-S`
- `-u`, `-v`, `-V`, `--version`
- `-W`, `-x`, `-X`
- `--check-hash-based-pycs`
- `--help-env`, `--help-xoptions`, `--help-all`
- first positional `-` for stdin

Modeled `-X` values include:

- `context_aware_warnings=0|1`
- `cpu_count=default|<N>`
- `dev`
- `disable-remote-debug`
- `faulthandler`
- `frozen_modules=on|off`
- `importtime[=2]`
- `int_max_str_digits=<N>`
- `no_debug_ranges`
- `perf`
- `perf_jit`
- `pycache_prefix=<PATH>`
- `showrefcount`
- `thread_inherit_context=0|1`
- `tracemalloc[=1|<N>]`
- `utf8[=0|1]`
- `warn_default_encoding`

## Completion behavior

- Root switches are emitted as `CompletionResultType = ParameterName`.
- Switch matching is case-sensitive, as python's own option parser is: `-B`, `-I`, `-S`, `-V`, and `-X` are distinct from `-b`, `-i`, `-s`, `-v`, and `-x`, and `-x` takes no value.
- `--check-hash-based-pycs` completes `always`, `default`, and `never`.
- `-X` completes static xoption names and helpful `name=value` forms without invoking Python.
- `-X tracemalloc=` and similar `=` partials stay in xoption mode instead of falling back to filesystem completion.
- `-W` completes the action keywords (`default`, `error`, `always`, `all`, `module`, `once`, `ignore`), completes the standard warning category names after the second colon (`ignore::Dep` -> `ignore::DeprecationWarning`), and otherwise falls back to the placeholder `<action:message:category:module:lineno>`.
- `-c` returns `<command-string>`.
- Placeholders such as `<command-string>`, `<module-arg>` or `<value>` are menu text only (`<` is a redirection to PowerShell): accepting one keeps the typed word, so the accepted line never gains a redirection.
- `-m` completes module and package names from the places `python -m` imports from: the current directory (packages need `__init__.py`), the interpreter's `DLLs` and `Lib`, the user site-packages (`%APPDATA%\Python\PythonXY\site-packages`, skipped for venvs and when `PYTHONNOUSERSITE` is set), `Lib\site-packages` (a venv's own when `python` resolves to a venv, read from `pyvenv.cfg`), and the directories listed in their `.pth` files. The interpreter is the first `python` application on `PATH`; Python install manager shims are followed through their `.__target__` file. Dotted names complete submodules (`http.se` -> `http.server`). Names starting with `_` appear only once the word starts with `_`. A word typed with an opening quote keeps that quote. When nothing matches, the word (or `<module>`) is echoed back.
- The `-m` sources are cached per session: the interpreter layout keyed by `PATH`, each directory listing keyed by the directory's last-write time, so newly installed packages show up on the next Tab.
- The first positional script operand uses filesystem completion (also from an empty word, alongside the switches) and is not limited to `.py`.
- The first positional operand also exposes `-` as the stdin sentinel.
- After `-c`, `-m`, or a script/stdin program operand takes over, the completer stops offering root switches and falls back to placeholders or path-like argument completion only. Short-option clusters are read as python reads them: in `-mhttp.server` or `-cprint(1)` the rest of the word is the module or command, and in `-Bm` the next word is the module.
- Arguments are read from after the command-name element, so `& python ...` completes the same as `python ...`.

## Import compatibility

The script top level is limited to:

- `Set-StrictMode`
- function definitions
- one `Get-Variable`-guarded `$script:PythonModuleCache` hashtable initializer
- one literal `Register-ArgumentCompleter -Native` call

There are no other top-level assignments, loops, `try` blocks, or external command invocations, so the script stays `Import-CompleterScript`-safe and can be dot-sourced twice.

## Representative validation commands

```powershell
pwsh -NoProfile -Command '
$file = ".\python_completer\python_completer.ps1"
$null = $tokens = $errors = $null
[System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $file), [ref]$tokens, [ref]$errors) | Out-Null
"PARSE_ERRORS=$($errors.Count)"
. $file
"LOADED=ok"
'
```

```powershell
pwsh -NoProfile -Command '
$modulePath = Get-ChildItem "..\Modules\CompleterActions\*\CompleterActions.psd1" |
    Sort-Object { [version] $_.Directory.Name } -Descending |
    Select-Object -First 1 -ExpandProperty FullName
Import-Module $modulePath -Force
$file = Resolve-Path ".\python_completer\python_completer.ps1"
$imported = @(Import-CompleterScript -LiteralPath $file)
"IMPORTED=$($imported.Count)"
$imported | Select-Object CommandName, ParameterName, CompleterType
'
```

```powershell
pwsh -NoProfile -Command '
. .\python_completer\python_completer.ps1
foreach ($s in @(
    "python -",
    "python.exe -",
    "python --check-hash-based-pycs ",
    "python -X ",
    "python -X tracemalloc=",
    "python -W ",
    "python -m ",
    "python -c ",
    "python .\",
    "python script.py "
)) {
    "INPUT=$s"
    (TabExpansion2 $s $s.Length).CompletionMatches |
        Select-Object -First 12 CompletionText, ResultType |
        Format-Table -AutoSize
    "---"
}
'
```
