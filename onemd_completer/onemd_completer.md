# onemd completer

`onemd_completer.ps1` registers a standalone native PowerShell argument completer for the `onemd` CLI.

It uses `Register-ArgumentCompleter -Native` and loads the installed `onemd` CLI help lazily. The completer parses the root help from `onemd --help` and subcommand help from `onemd help <subcommand>` so it can offer:

- root-level subcommands such as `login`, `logout`, `whoami`, `notebooks`, `sections`, `import`, `update`, `export`, `sync`, `status`, `ui`, and `help` (`onemd help <TAB>` lists them until one target is typed; `onemd help import <TAB>` offers no second target);
- subcommand-specific options and inherited global options, including the negated `--no-*` forms that only appear in usage lines and option descriptions (every one on a usage line, and in a description those whose positive form is an option, such as `--no-render` beside `--render`; notes and other prose are not read), in both the separate (`--fidelity full`) and attached (`--fidelity=full`) forms; a recognized global option before the subcommand, with its value (`onemd --verbose import --fi<TAB>`), does not stop subcommand detection, and a quoted subcommand or option (`onemd 'import' --fi<TAB>`) routes like the bare word;
- value completions for `(a|b|c)` enums and for values stated in prose: word lists after a colon (`--tenant` -> `common`, `organizations`, `consumers`), small numeric ranges, defaults, minimums and ceilings (`--concurrency` -> `1`..`5`, `--max-depth` -> `5`, `10`), and the literal `-` for `-o/--output` and `export <page-id>`; other values fall back to the metavariable (`<seconds>`, `<id|name>`) instead of a generic placeholder; it is shown as is and inserted single-quoted (`'<seconds>'`), one literal argument to replace, never redirection or pipeline syntax. A value opened with a quote matches on its content and keeps that quote (`--fidelity='f` -> `--fidelity='full'`). A typed value that matches nothing (`--fidelity re`, `--title re`) is offered back unchanged, so Tab does not fall through to PowerShell's file name completion. A lone `-` counts as the operand it stands for, so `onemd export - <TAB>` offers no second `<page-id>`;
- path-aware completion driven by the metavariable in the help row: `<folder>` is directory-only, `<file>` and `<path>` accept files and directories, and `<file.md>` operands are filtered to `.md` files plus directories to descend into. The filter always applies: a prefix that matches no entry the slot takes is offered back unchanged, so Tab does not fall through to PowerShell's file name completion. Only local directories are enumerated: a UNC path in either slash spelling (`\\host\share`, `//host/share`) or a path on a network drive is offered back unchanged and never looked up.

Only the `Options:`/`Global options:` rows themselves are parsed; the prose blocks that follow them in `onemd help sync` are not mistaken for options. Tokens to the right of the cursor are ignored, and the word under the cursor is taken from the AST, so a partially typed value or operand (`onemd import REA<TAB>`) completes normally. After a subcommand, operand candidates are listed first and the option names after them.

The completer is intentionally help-driven so it stays aligned with the installed `onemd` version instead of relying on a stale hand-maintained list.

Example usage:

```powershell
. .\onemd_completer.ps1
onemd <TAB>
onemd import <TAB>
onemd sync <TAB>
onemd import --report .\
```
