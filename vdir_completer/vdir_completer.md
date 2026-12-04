# vdir completer

## What it completes / overview

vdir_completer.ps1 registers a standalone native PowerShell completer for vdir and vdir.exe.

It is a help-driven completer with a static fallback for the vdir command surface. The script exposes the supported option catalog and falls back to filesystem path completion for operand slots.

The completer covers:

- option-name suggestions for the supported short and long flags
- operand completion for file or path-like arguments
- a simple import-safe registration shape that can be loaded directly in PowerShell

Representative options include (parsed from the installed build's `--help`):

- `-cftuvSUX`
- `--sort`
- `-a`
- `--all`
- `-A`
- `--almost-all`
- `--author`
- `-l`
- `-b`
- `--escape`
- `--block-size`
- `-B`
- `--ignore-backups`
- `-c`
- `-C`
- `--color`
- `-d`
- `--directory`
- `-D`
- `--dired`
- `-f`
- `-aU`
- `-ls`
- `-F`
- `--classify`
- `--file-type`
- `--format`
- `-x`
- `-m`
- `-1`
- `--full-time`
- `--time-style`
- `-g`
- `--group-directories-first`
- `-G`
- `--no-group`
- `-h`
- `--human-readable`
- `-s`
- `--si`
- `-H`
- `--dereference-command-line`
- `--dereference-command-line-symlink-to-dir`
- `--hide`
- `--hyperlink`
- `--indicator-style`
- `-i`
- `--inode`
- `-I`
- `--ignore`
- `-k`
- `--kibibytes`
- `-L`
- `--dereference`
- `-n`
- `--numeric-uid-gid`
- `-N`
- `--literal`
- `-o`
- `-p`
- `-q`
- `--hide-control-chars`
- `--show-control-chars`
- `-Q`
- `--quote-name`
- `--quoting-style`
- `-r`
- `--reverse`
- `-R`
- `--recursive`
- `--size`
- `-S`
- `--time`
- `-t`
- `-T`
- `--tabsize`
- `-u`
- `-U`
- `-v`
- `-w`
- `--width`
- `-X`
- `-Z`
- `--context`
- `--append-exe`
- `--help`
- `--version`

## Registration and command names

The script ends with:

```powershell
Register-ArgumentCompleter -Native -CommandName 'vdir', 'vdir.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Vdir -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it with:

```powershell
. .\vdir_completer\vdir_completer.ps1
```

## Import-CompleterScript compatibility

The top level stays compatible with `CompleterActions` `Import-CompleterScript` by limiting it to:

- `Set-StrictMode`
- function definitions
- one literal `Register-ArgumentCompleter -Native` call

There are no top-level assignments, loops, helper invocations, or runtime setup work that would make the script importer-incompatible.

## How completion works

- Option names come from the installed tool's `--help` output, parsed once per session and cached in script scope. A static fallback list is used when the tool is not installed. The description text of each help line becomes the completion tooltip.
- Option matching is case-sensitive, so case-distinct short options such as `-d` and `-D` are both offered.
- Value-bearing options complete their documented values in the separate form (`--opt value`), the attached form (`--opt=value`) and for a partially typed value. Only long options take the `=` form: vdir reads `-w=80` as the width `=80`, so a short option gets its value as a separate word (`-w 80`) and `-w=` is not completed. Path-valued options use the script's own path completion. See the table below.
- Operand slots use filesystem path completion, with wildcard characters in the typed text escaped. Only a local file system directory is listed: a typed path in a UNC location (`\\server\share\` or `//server/share/`), on a mapped network drive or under another provider is echoed back as typed (the whole word, text after the cursor included), so neither the completer nor PowerShell's own file completion touches it. A bare drive (`vdir C:`) lists that drive's current directory.
- A settled `--` ends option parsing: after it every word is a FILE, so `vdir -- --h` completes dash-leading files (as `.\--h...`) instead of `--help`, and `--sort=s` after it gets no values. A `--` that is the separate value of an option (`vdir --hide -- `) does not end options. Settled words are read by their literal value, so a quoted or escaped `'--'` counts like a bare one.
- The current word is the parser's command element under the cursor, cut at the cursor, so completion works mid-line and when the command is not the first statement on the line. An unterminated quote (`vdir "C:\Program Fi`) is one word running to the cursor. The option a value belongs to is the last element ending before that word, so words right of the cursor do not change it (`vdir --sort si|ze tail` offers `size`).
- The typed word is read the way PowerShell reads it: the tokenizer strips its quotes and undoes doubled quotes and backtick escapes, and the typographic quotes U+2018-U+201B and U+201C-U+201E count as `'` and `"`.
- Path completions keep the quote style the user typed: a single-quoted word completes in single quotes with every single-quote character (`'` and U+2018-U+201B) doubled, a double-quoted word in double quotes with `` ` ``, `"`, `$` and U+201C-U+201E backtick-escaped. An unquoted path that contains whitespace, one of `` { } ( ) ; , | & < > ' " ` $ @ # `` or a typographic quote is single-quoted.
- Path completions keep the typed directory text exactly as typed (`.\`, `./`, `..\`, `C:` and their separators). A name that starts with `-` or U+2013-U+2015 and has no directory typed gets the `.\` prefix, so it is not read as a parameter (`vdir .\-dash.txt`).
- Help is read only from the resolved Application (an `.exe` or extensionless file; a `.cmd`/`.bat` batch file is never started), with standard input closed, a 3-second deadline and a 256 KB output cap. Only the first tool found on `PATH` is asked, once per attempt. A tool that hangs or floods is killed with its process tree; when the capture fails in any way (hang, flood, launch error, or output with no option in it, such as a non-zero exit with empty stdout), the static fallback is used for one minute before help is asked again. The cache probe, the tool lookup and the directory listing use `-ErrorAction Ignore`, so a missing tool or an unreadable folder adds nothing to `$Error`.

## Option values

- `--block-size`: `K`, `M`, `G`, `KB`, `MB`, `GB`
- `--color`, `--hyperlink`: `always`, `auto`, `never` (attached form only: `--color=WHEN`; the value is optional, so `vdir --color <Tab>` completes operands)
- `--format`: `across`, `commas`, `horizontal`, `long`, `single-column`, `verbose`, `vertical`
- `--hide`, `-I`, `--ignore`: `<pattern>` (menu text only; accepting it inserts an empty `''` pattern to edit)
- `--indicator-style`: `none`, `slash`, `file-type`, `classify`
- `--quoting-style`: `literal`, `locale`, `shell`, `shell-always`, `shell-escape`, `shell-escape-always`, `c`, `escape`
- `--sort`: `none`, `size`, `time`, `version`, `extension`, `width`
- `--time`: `atime`, `access`, `use`, `ctime`, `status`, `birth`, `creation`
- `--time-style`: `full-iso`, `long-iso`, `iso`, `locale`
- `-T`, `--tabsize`, `-w`, `--width`: `<cols>` (menu text only; accepting it inserts `8` for the tab size and `80` for the width, ready to edit)

## Representative validation scenarios

```powershell
vdir -
vdir --
vdir --block-size 
vdir --block-size=
```

Expected behavior:

- `-` and `--` prefixes show matching option suggestions with descriptions taken from the tool's help
- `--block-size` shows its documented values in both the separate and the attached form
- operand slots offer filesystem completion
- the completer remains importable through `Import-CompleterScript`

## Notes

- This completer is intentionally focused on the core vdir option surface and the standard operand fallback.
- The implementation stays aligned with the repository's import-safe completer pattern.
