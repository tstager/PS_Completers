# Completer review ledger by defect class (v1.3.1)

**Purpose:** One cross-batch index of the six v1.3.1 review documents, regrouped by defect class so that each class can be fixed and tested once across every script it affects. It adds no findings: every row cites the review that established it.

**Baseline:** tag `v1.3.1`, commit `04cdd463f999cba23324f6ca18907854fd2f6dc5`, all 176 tracked standalone completer scripts.

**Totals:** 479 rows across 30 classes: 30 High, 339 Medium, 104 Low, 6 not rated. Every one of the 176 scripts has at least one row.

## How to read this ledger

- **Row:** one script and one observation. A grouped finding from batches 1-3 can produce rows in several classes; for example B2 M1 covers both placeholders (C2) and unquoted names (C1).
- **Source:** batch plus the finding ID (batches 1-3) or the script's one-based position heading (batches 4-6, which have no grouped IDs).
- **Sev:** the severity the source review assigned, not re-rated here. `n/r` means the review gave none.
- **Severity scales differ between batches.** Batches 1 and 3 rated nonlocal filesystem access on Tab as Medium (B1 M8, B3 M6); batches 2, 4, 5 and 6 rate the same pattern High. For classes A1-A3, use the class, not the Sev column, as the priority signal.
- **Class assignment and the one-line observations are this ledger's.** Evidence, line ranges, and whether a result was observed or only traced statically remain in the source documents.
- **Wave** is the proposed remediation order: 1 process launch and import, 2 nonlocal access, 3 disclosure, 4 insertions that change the command, 5 dispatch, 6 discovery robustness, 7 fallback, documentation and narrow defects.

| Batch | Positions | Source document |
|---|---|---|
| B1 | 1-32 | [completer-review-first-32-1.3.1.md](completer-review-first-32-1.3.1.md) |
| B2 | 33-64 | [completer-review-33-64-1.3.1.md](completer-review-33-64-1.3.1.md) |
| B3 | 65-96 | [completer-review-65-96-1.3.1.md](completer-review-65-96-1.3.1.md) |
| B4 | 97-128 | [completer-review-97-128-1.3.1.md](completer-review-97-128-1.3.1.md) |
| B5 | 129-160 | [completer-review-129-160-1.3.1.md](completer-review-129-160-1.3.1.md) |
| B6 | 161-176 | [completer-review-161-176-1.3.1.md](completer-review-161-176-1.3.1.md) |

## Summary

| Class | Wave | Defect | Scripts | H | M | L | n/r |
|---|---:|---|---:|---:|---:|---:|---:|
| [A1](#a1) | 1 | Process started on Tab: wrong identity, unvalidated arguments or side effects | 14 | 6 | 6 | 2 | 0 |
| [A2](#a2) | 2 | Nonlocal filesystem access from a typed path | 25 | 10 | 12 | 0 | 3 |
| [A3](#a3) | 2 | Nonlocal access through PATH, drives or a configured root | 8 | 2 | 6 | 0 | 0 |
| [A4](#a4) | 1 | Strict lazy-import contract | 1 | 1 | 0 | 0 | 0 |
| [B1](#b1) | 3 | Secret material in the menu or session cache | 3 | 0 | 3 | 0 | 0 |
| [B2](#b2) | 3 | Sensitive slot text replaced or truncated | 3 | 0 | 3 | 0 | 0 |
| [C1](#c1) | 4 | Dynamic value not inserted as one literal argument | 38 | 8 | 30 | 0 | 0 |
| [C2](#c2) | 4 | Placeholder inserted as command text | 29 | 0 | 21 | 8 | 0 |
| [C3](#c3) | 4 | Replacement does not fit the engine span or alters typed text | 12 | 1 | 10 | 2 | 0 |
| [C4](#c4) | 4 | Local or guessed values offered for another target | 6 | 1 | 5 | 0 | 0 |
| [C5](#c5) | 4 | Candidate is option-shaped or ambiguous to the native tool | 4 | 1 | 3 | 0 | 0 |
| [D1](#d1) | 5 | Committed `--` does not end option dispatch | 73 | 0 | 72 | 1 | 0 |
| [D2](#d2) | 5 | Child-command or pass-through boundary ignored | 8 | 0 | 8 | 0 | 0 |
| [D3](#d3) | 5 | State read from text right of the cursor | 34 | 0 | 34 | 0 | 0 |
| [D4](#d4) | 5 | Mid-word cursor: prefix and whole word conflated | 10 | 0 | 10 | 0 | 0 |
| [D5](#d5) | 5 | Command start and offset base wrong | 5 | 0 | 5 | 0 | 0 |
| [D6](#d6) | 5 | Quoted or escaped text routed by source spelling | 50 | 0 | 35 | 17 | 0 |
| [D7](#d7) | 5 | Owned value slot falls through to filenames or the wrong type | 13 | 0 | 12 | 1 | 0 |
| [D8](#d8) | 5 | Operand arity and option-value consumption | 22 | 0 | 15 | 7 | 0 |
| [D9](#d9) | 5 | Option scope: global, subcommand, verb, mode, terminal switch and case | 24 | 0 | 10 | 15 | 0 |
| [D10](#d10) | 5 | Option grammar details: clusters, short-option `=`, attached-only values, spelling | 11 | 0 | 4 | 8 | 0 |
| [E1](#e1) | 6 | Discovery without a deadline, output bound or need | 19 | 0 | 14 | 4 | 1 |
| [E2](#e2) | 6 | Help text parsed loosely | 18 | 0 | 9 | 9 | 0 |
| [E3](#e3) | 6 | Empty or failed discovery result mishandled or miscached | 9 | 0 | 3 | 6 | 0 |
| [E4](#e4) | 6 | Discovery reads the wrong source or misjudges its result | 9 | 0 | 8 | 1 | 1 |
| [E5](#e5) | 7 | Fallback catalog gaps | 10 | 0 | 0 | 10 | 0 |
| [F1](#f1) | 7 | Typed prefix treated as a wildcard pattern | 3 | 0 | 1 | 2 | 0 |
| [F2](#f2) | 7 | Result type and directory-only filtering | 4 | 0 | 0 | 4 | 0 |
| [F3](#f3) | 7 | Documentation | 5 | 0 | 0 | 4 | 1 |
| [F4](#f4) | 7 | Other narrow matching defects | 3 | 0 | 0 | 3 | 0 |

## Classes

<a id="a1"></a>
### A1. Process started on Tab: wrong identity, unvalidated arguments or side effects

**Wave 1. Fix rule:** Start only the resolved native Application path, with arguments validated against a known catalog, and never a call that accepts terms, activates a session, loads extensions or can install. Otherwise use the static catalog.

**Shared test:** Recording stub for process start: zero launches for unknown names, unvalidated contexts and non-Application commands.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `docker` | H | B2 H1 | endpoint gate checks one host while `__complete` forwards another |
| `Git` | H | B2 H3 | `git <external> -h` run for commands listed by name |
| `listdlls` | H | B2 H4 | `-accepteula` passed during catalog discovery (static) |
| `rustup` | H | B4 #116 | `+nightly` prefix-matches a dated nightly and reaches discovery |
| `wslc` | H | B6 #169 | cached running status reused; list sent to a stopped session |
| `xargs` | H | B6 #173 | `xargs.*` lookup can launch `xargs.preview.exe` for help (static) |
| `cargo` | M | B1 M19 | `cargo +stable --version` probe is unbounded with auto-install not disabled |
| `fd` | M | B2 M6 | function with empty `Source` invoked with `--help` |
| `netsh` | M | B3 M4 | help requested for a context absent from the catalog |
| `pi` | M | B3 M3 | cold root completion runs `pi --help`, which loads extensions (static) |
| `xcopy` | M | B6 #174 | help invoked by name admits a function or alias (static) |
| `zip` | M | B6 #176 | help resolution can select a session function; three unbounded probes (static) |
| `split` | L | B5 #134 | name-only `Get-Command` can resolve a non-application for help (static) |
| `stdbuf` | L | B5 #136 | name-only `Get-Command` can resolve a non-application for help (static) |

<a id="a2"></a>
### A2. Nonlocal filesystem access from a typed path

**Wave 2. Fix rule:** Classify the resolved parent as local (both `\\` and `//` spellings, mapped drives, non-filesystem providers) before any `Test-Path`, `Get-ChildItem` or `Get-Acl`. Echo the typed text so engine fallback does not retry it.

**Shared test:** Provider spy with an inert UNC operand in both spellings: zero provider calls.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `icacls` | H | B2 H2 | UNC operand passed to `Get-Acl` for principal hints |
| `psshutdown` | H | B4 #99 | `@file` parent passed to `Test-Path` and `Get-ChildItem` (static) |
| `robocopy` | H | B4 #112 | `//server/share` spelling bypasses the UNC guard (stubbed) |
| `sigcheck` | H | B5 #133 | UNC parent reaches enumeration (stubbed) |
| `strings` | H | B5 #137 | UNC parent reaches enumeration (stubbed) |
| `takeown` | H | B5 #142 | `//host/share` spelling bypasses the UNC guard (stubbed) |
| `tr` | H | B5 #149 | `//host/share/` set text passed to `Test-Path` (stubbed) |
| `xargs` | H | B6 #173 | typed remote argument-file parent reaches path probing (static) |
| `xcopy` | H | B6 #174 | positional and `/EXCLUDE:` parents passed to `Get-ChildItem` (static) |
| `zip` | H | B6 #176 | archive, input and pattern parents enumerated without a guard (static) |
| `accesschk` | M | B1 M8 | UNC parent reaches `Get-ChildItem` on the default path route |
| `autorunsc` | M | B1 M8 | typed UNC parent reaches `Test-Path` and `Get-ChildItem` |
| `markitdown` | M | B3 M6 | local path route tests and enumerates a user-derived directory |
| `psexec` | M | B3 M6 | host-file parent enumerated without a local guard |
| `psgetsid` | M | B3 M6 | host-file parent used directly in provider calls |
| `psinfo` | M | B3 M6 | host-file parent tested and enumerated |
| `psloglist` | M | B3 M6 | path-slot parent enumerated without a local guard |
| `psmux` | M | B3 M6 | path parent enumerated without a local guard |
| `pspasswd` | M | B3 M6 | host-file parent enumerated without a local guard |
| `sum` | M | B5 #138 | UNC parent reaches existence and enumeration stubs |
| `tac` | M | B5 #140 | UNC parent reaches both path stubs |
| `tsort` | M | B5 #151 | UNC parent passed to `Test-Path` and enumeration (stubbed) |
| `split` | n/r | B5 #134 | UNC parent reaches path lookup (shared finding, stubbed) |
| `stat` | n/r | B5 #135 | UNC parent reaches path lookup (shared finding, stubbed) |
| `stdbuf` | n/r | B5 #136 | UNC parent reaches path lookup (shared finding, stubbed) |

<a id="a3"></a>
### A3. Nonlocal access through PATH, drives or a configured root

**Wave 2. Fix rule:** Apply the A2 guard to locations the user did not type: skip network-backed PATH entries, drives and configured roots before any existence check.

**Shared test:** Fake PATH and drive list containing a network entry: it is never tested or enumerated.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `stdbuf` | H | B5 #136 | every PATH directory tested on cold cache, including network shares (static) |
| `xargs` | H | B6 #173 | UNC PATH entry enumerated during option discovery (static) |
| `autorunsc` | M | B1 M8 | `IsReady` tested on all drives, including mapped network drives |
| `cmd` | M | B1 M8 | UNC PATH component reaches `Directory.Exists` and `EnumerateFiles` |
| `OhMyPosh` | M | B3 M6 | configured theme root trusted without a locality check |
| `ollama` | M | B3 M6 | model root trusted without a locality check |
| `psmux` | M | B3 M6 | PATH executable scan includes network entries |
| `where` | M | B6 #163 | PATH scan includes UNC entries with no deadline (static) |

<a id="a4"></a>
### A4. Strict lazy-import contract

**Wave 1. Fix rule:** Keep the top level to strict mode, function definitions, guarded literal initializers and the registration. Move executable initialization into a getter.

**Shared test:** Import the script through the strict lazy loader, not only a parse check.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `rtk` | H | B4 #113 | top-level executable cache initializer (static; no loader rejection observed) |

<a id="b1"></a>
### B1. Secret material in the menu or session cache

**Wave 3. Fix rule:** Never place environment values, typed passwords or parsed configuration secrets in completion text, list text, tooltips or caches.

**Shared test:** Seed a fixture secret: no result field or cache entry contains it.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `opencode` | M | B3 M5 | whole parsed config, including a literal API key, kept in session cache (static) |
| `printenv` | M | B3 M1 | variable value shown as the tooltip |
| `systeminfo` | M | B5 #139 | typed `/P` password echoed as completion and list text |

<a id="b2"></a>
### B2. Sensitive slot text replaced or truncated

**Wave 3. Fix rule:** Handle password slots before any file or host-file branch, preserve the full typed element, and return a handled no-result so filename fallback cannot run.

**Shared test:** Mid-token caret in a password slot: the accepted line equals the original line.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `pslist` | M | B3 M2 | password echo built from the prefix truncates the token (static + span check) |
| `psloglist` | M | B3 M2 | password echo built from the prefix truncates the token (static + span check) |
| `pspasswd` | M | B3 M2 | quoted new-password prefix offered a fixture filename |

<a id="c1"></a>
### C1. Dynamic value not inserted as one literal argument

**Wave 4. Fix rule:** Render every discovered name through one literal serializer covering whitespace, `$`, backtick, `;`, pipe, `#`, parentheses, braces and typographic quotes. Keep the raw name as list text.

**Shared test:** Fixture names with each metacharacter: reparse the accepted line and assert one constant element with the original value.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `RegDelNull` | H | B4 #108 | key with `$Example` double-quoted with the dollar unescaped |
| `rustfmt` | H | B4 #115 | `draft $notes.rs` rendered in double quotes |
| `sc` | H | B4 #121 | service name `Fixture;Example` inserted bare (static) |
| `tasklist` | H | B5 #144 | window title `Quarterly $draft` double-quoted into a filter |
| `tskill` | H | B5 #150 | `Fixture Worker` inserted bare |
| `wevtutil` | H | B6 #162 | directory `Team;West` inserted bare |
| `where` | H | B6 #163 | `Team;West\` and `Tool Box.exe` inserted bare |
| `xargs` | H | B6 #173 | child executable `tool name` inserted bare |
| `accesschk` | M | B1 M14 | `\RPC Control` inserted bare |
| `cmd` | M | B1 M11 | `Demo Tool.exe` inserted bare |
| `dotnet` | M | B2 M1 | `IIS Express` inserted as two arguments |
| `env` | M | B2 M1 | `TEST NAME` after `-u` inserted as two arguments |
| `fsutil` | M | B2 M1 | log name `$corrupt` becomes a variable (static) |
| `gawk` | M | B2 M1 | pipe separator becomes pipeline syntax (static) |
| `gh_cli` | M | B2 M1 | `repos/{owner}/{repo}` parses as several elements |
| `groff` | M | B2 M1 | `hello world` after `-d` inserted as two arguments |
| `handle` | M | B2 M1 | spaced process names inserted as several arguments |
| `icacls` | M | B2 M1 | synthetic identities not rendered as literals |
| `ipconfig` | M | B2 M1 | adapter `West;Lab` splits the statement; `West $Desk` expands |
| `jq` | M | B2 M1 | `map(` leaves an unmatched parenthesis |
| `listdlls` | M | B2 M1 | spaced process names inserted as several arguments |
| `npm` | M | B3 M10 | script `build docs` inserted bare |
| `numfmt` | M | B3 M10 | `;` and pipe delimiters parse as syntax |
| `playwright_cli` | M | B3 M10 | `() => { }` template not inserted as one literal |
| `printenv` | M | B3 M10 | `FIXTURE NAME` inserted bare |
| `procdump` | M | B3 M10 | spaced process name and counter example inserted bare |
| `pskill` | M | B3 M10 | spaced process name inserted bare |
| `psmux` | M | B3 M10 | `Alpha App.exe` inserted bare; `#S` parses as a comment |
| `psservice` | M | B4 #98 | `Example$Tier` inserted bare |
| `reg` | M | B4 #110 | separator hints `#`, `;` and pipe emitted as raw shell text |
| `scoop` | M | B4 #120 | shim `demo tool` inserted as two operands |
| `seq` | M | B4 #124 | `;` separator suggestion inserted bare |
| `wc` | M | B5 #160 | quoted `'two words'` returned unquoted on an enum miss |
| `wslconfig` | M | B6 #168 | `Test Distro` inserted bare |
| `wslc` | M | B6 #169 | session `Build Lab` inserted as two words |
| `wsl` | M | B6 #170 | distribution `Build Lab` inserted as two words |
| `wtcli` | M | B6 #171 | profile `Lab <dev>` taken for a placeholder and inserted bare |
| `wt` | M | B6 #172 | typographic apostrophe breaks the single-quoted profile |

<a id="c2"></a>
### C2. Placeholder inserted as command text

**Wave 4. Fix rule:** Keep metasyntax such as `<value>` or `@file` in list text and tooltip only. Insert a valid editable example or nothing.

**Shared test:** Reparse every accepted line: no parse errors, no splatting.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `du` | M | B2 M1 | bare hint inserted after `--exclude` |
| `expr` | M | B2 M1 | bare hint inserted after `match abc` |
| `factor` | M | B2 M1 | bare numeric placeholder inserted |
| `groff` | M | B2 M1 | `-F <directory>` inserted bare |
| `grok` | M | B2 M1 | `--model <value>` inserted bare |
| `handle` | M | B2 M1 | `<name-fragment>` inserted bare |
| `head` | M | B2 M1 | `-n <num>` inserted bare |
| `psshutdown` | M | B4 #99 | bare `@file` placeholder parses as splatting |
| `qwen` | M | B4 #105 | `--model <value>` inserted bare |
| `shellrunas` | M | B5 #130 | `<argument>` inserted bare |
| `shred` | M | B5 #131 | `<n>` and `<size>` inserted bare |
| `shuf` | M | B5 #132 | `<count>` and `<lo-hi>` inserted bare |
| `strings` | M | B5 #137 | `<file-or-directory>` inserted bare |
| `systeminfo` | M | B5 #139 | `<password>`, `<computer-name>`, `<user>` inserted bare |
| `unexpand` | M | B5 #154 | `<list>` inserted bare |
| `uniq` | M | B5 #155 | `<number>` inserted bare |
| `uv` | M | B5 #158 | `<mode>` and `<label>` inserted bare |
| `vdir` | M | B5 #159 | `<cols>` and `<pattern>` inserted bare |
| `xargs` | M | B6 #173 | `<max>` inserted bare (static) |
| `yes` | M | B6 #175 | `<string>` inserted bare |
| `zip` | M | B6 #176 | `<password>` inserted bare |
| `markitdown` | L | B3 L1 | angle-bracket analyzer and filename placeholders inserted |
| `mktemp` | L | B3 L1 | bare suffix placeholder inserted |
| `netsh` | L | B3 L1 | unquoted username placeholder; remote-name miss falls to filenames |
| `psexec` | L | B3 L1 | bare `@file` example parses as splatting |
| `testlimit` | L | B5 #145 | `<count>` inserted bare (shared low) |
| `test` | L | B5 #146 | `<string>` inserted bare (shared low) |
| `touch` | L | B5 #147 | `<stamp>` inserted bare (shared low) |
| `truncate` | L | B5 #148 | `<size>` inserted bare (shared low) |

<a id="c3"></a>
### C3. Replacement does not fit the engine span or alters typed text

**Wave 4. Fix rule:** Emit only the text PowerShell will replace. Never drop a typed prefix, suffix or quote. Decline when a whole-argument replacement is impossible.

**Shared test:** Rebuild the accepted line from replacement index and length: it equals the intended argument.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `shred` | H | B5 #131 | `"fi^ rest` closes the quote and makes `rest` a second overwrite operand |
| `accesschk` | M | B1 M14 | `Everyone,Us` returned for a span covering only `Us` |
| `cargo_binstall` | M | B1 M16 | strategy list prefix duplicated on accept |
| `claude` | M | B1 M20 | `--name=` replaces the whole option with `<value>` |
| `md5sum` | M | B3 M9 | comma filename prefix duplicated on accept |
| `printf` | M | B3 M8 | accepting `%d` removes text right of the cursor |
| `psgetsid` | M | B3 M8 | `Sample` offered to replace all of `Sample^Identity` |
| `pssuspend` | M | B4 #100 | typed `\\example.invalid` replaced by `\\computer` |
| `sha512sum` | M | B5 #129 | only the last fragment of a split spaced path is replaced |
| `strings` | M | B5 #137 | `%VAR%\Al` enumerates the expanded path but inserts the unexpanded one |
| `whoami` | M | B6 #164 | `/UPN abc^def` echo returns `abc` for the whole span |
| `psfile` | L | B3 L5 | typed username prefix replaced by placeholders |
| `psgetsid` | L | B3 L5 | bare `@file` prefix echoes only the tail |

<a id="c4"></a>
### C4. Local or guessed values offered for another target

**Wave 4. Fix rule:** When a remote host is selected or the command is destructive, suppress local inventory and guessed operational values. Offer neutral hints without querying the remote host.

**Shared test:** Remote-target fixture: no local dynamic candidates and zero discovery calls.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `tskill` | H | B5 #150 | local process and session IDs offered for `/SERVER:` remote host |
| `netsh` | M | B3 M23 | local interface and profile values offered in remote mode (static) |
| `psservice` | M | B4 #98 | local service names offered after a remote server (static) |
| `schtasks` | M | B4 #119 | `/S host /TN` routes to local task names (static) |
| `sdelete` | M | B4 #122 | real disk indices 0, 1, 2 inserted as examples (static) |
| `tasklist` | M | B5 #144 | local PIDs offered for `/S` remote host |

<a id="c5"></a>
### C5. Candidate is option-shaped or ambiguous to the native tool

**Wave 4. Fix rule:** Preserve or add an explicit path anchor for dash-leading or ambiguous names. Suppress option-shaped data until `--` is committed.

**Shared test:** Fixture items named `-sample` and `--help`: the accepted argument is not parsed as an option.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `tar` | H | B5 #143 | archive member named `--help` offered bare |
| `pathchk` | M | B3 M18 | `.\-s` completes to bare `-sample` |
| `sdelete` | M | B4 #122 | ambiguous one-letter name stays bare instead of `.\A` (static) |
| `shellrunas` | M | B5 #130 | explicit `.\` prefix dropped from the executable |

<a id="d1"></a>
### D1. Committed `--` does not end option dispatch

**Wave 5. Fix rule:** Track a consumed terminator among elements left of the cursor, distinct from a pending option value, and gate both option-name and attached-value dispatch on it.

**Shared test:** `CMD -- --he` and `CMD -- --opt=v` return operands or nothing; a dash-leading fixture file completes.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `apm` | M | B1 M2 | `install -- --ta` offers `--target` |
| `base32` | M | B1 M2 | `-- -` offers decode and wrap flags |
| `base64` | M | B1 M2 | `-- -` offers flags |
| `basename` | M | B1 M2 | `-- --he` offers `--help` |
| `bun` | M | B1 M2 | `build -- --target=b` offers the attached value |
| `cksum` | M | B1 M2 | `-- --he` offers `--help` |
| `codex` | M | B1 M2 | `-- --sandbox=read` offers the attached value |
| `code_insiders` | M | B1 M2 | `-- --sync=o` offers the attached value |
| `comm` | M | B1 M2 | `-- --h` offers `--help` |
| `csplit` | M | B1 M2 | `-- -f ` offers `<prefix>` |
| `curl` | M | B1 M2 | `-- --p` offers `--proxy` |
| `cut` | M | B1 M2 | `-- -f ` offers `<list>` |
| `date` | M | B1 M2 | `-- --he` offers `--help` |
| `df` | M | B1 M2 | `-- --he` offers `--help` |
| `dircolors` | M | B1 M2 | `-- --he` offers `--help` |
| `dirname` | M | B2 M2 | `-- --he` offers `--help` |
| `du` | M | B2 M2 | switches offered after `--` |
| `factor` | M | B2 M2 | `-- --he` offers `--help` |
| `fd` | M | B2 M2 | switches offered after `--` |
| `fmt` | M | B2 M2 | `-- --he` offers `--help` |
| `fold` | M | B2 M2 | `-- --he` offers `--help` |
| `Git` | M | B2 M2 | switches offered after `--` |
| `go` | M | B2 M2 | `-mod=vendor` offered after the flag boundary |
| `grep` | M | B2 M2 | switches offered after `--` |
| `grok` | M | B2 M2 | switches offered after `--` |
| `head` | M | B2 M2 | `-- --he` offers `--help` |
| `join` | M | B2 M2 | `-- --he` offers `--help` |
| `jq` | M | B2 M2 | switches offered after `--` |
| `link` | M | B2 M2 | `-- --he` offers `--help` |
| `ln` | M | B2 M2 | `-- --he` offers `--help` |
| `markitdown` | M | B3 M11 | `--help` offered for filenames after `--` |
| `md5sum` | M | B3 M11 | `--help` offered for filenames after `--` |
| `nl` | M | B3 M11 | switches offered after `--` |
| `npm` | M | B3 M11 | own options offered in forwarded script arguments |
| `nproc` | M | B3 M11 | switches offered after `--` |
| `numfmt` | M | B3 M11 | switches offered after `--` |
| `opencode` | M | B3 M11 | run options offered in the positional tail |
| `paste` | M | B3 M11 | switches offered after `--` |
| `pathchk` | M | B3 M11 | switches offered after `--` |
| `pip` | M | B3 M11 | switches offered after `--` |
| `pi` | M | B3 M11 | message text `--mode=j` rewritten to `--mode=json` |
| `pnpm` | M | B3 M11 | own options offered in forwarded script arguments |
| `printf` | M | B3 M11 | `--help` offered as a format |
| `pr` | M | B3 M11 | switches offered after `--` |
| `readlink` | M | B4 #106 | `-- --q` offers `--quiet` |
| `rg` | M | B4 #111 | `-- --engine=a` handled as an option |
| `sha1sum` | M | B4 #125 | `-- --ch` offers `--check` |
| `sha224sum` | M | B4 #126 | `-- --ch` offers `--check` |
| `sha256sum` | M | B4 #127 | `-- --ch` offers `--check` |
| `sha384sum` | M | B4 #128 | `-- --ch` offers `--check` |
| `sha512sum` | M | B5 #129 | `-- -` offers flags |
| `shred` | M | B5 #131 | `-- -` offers flags |
| `shuf` | M | B5 #132 | `-- -` offers flags |
| `split` | M | B5 #134 | `-- --b` offers `--bytes` |
| `stat` | M | B5 #135 | `-- --format ` offers format sequences |
| `sum` | M | B5 #138 | `-- --h` offers `--help` |
| `tac` | M | B5 #140 | `-- --h` offers `--help` |
| `tail` | M | B5 #141 | `-- --he` offers `--help` |
| `tar` | M | B5 #143 | `-c -- --format=p` offers format values |
| `touch` | M | B5 #147 | `-- -` offers flags |
| `truncate` | M | B5 #148 | `-- -` offers flags |
| `tr` | M | B5 #149 | `-- -d` and `a -d` offer option `-d`; `[x*]` offered in SET1 |
| `tsort` | M | B5 #151 | `-- --h` offers `--help` |
| `tty` | M | B5 #152 | `-- ` offers the whole catalog |
| `uname` | M | B5 #153 | `-- --h` offers `--help` (shared) |
| `unexpand` | M | B5 #154 | `-- --h` offers `--help` (shared) |
| `uniq` | M | B5 #155 | `-- --h` offers `--help` (shared) |
| `unlink` | M | B5 #156 | `-- --h` offers `--help` (shared) |
| `uptime` | M | B5 #157 | `-- --h` offers `--help` |
| `vdir` | M | B5 #159 | `-- --h` offers `--help` |
| `wc` | M | B5 #160 | `-- --h` and `-- --total=a` handled as options |
| `yes` | M | B6 #175 | `-- --he` offers `--help` |
| `comfy_cli` | L | B1 L12 | second literal `--` not counted as an operand |

<a id="d2"></a>
### D2. Child-command or pass-through boundary ignored

**Wave 5. Fix rule:** Freeze the wrapper's option state at the first child command, script, or `-m`/`-c`/`--exec` operand and leave later text alone.

**Shared test:** `WRAPPER child --opt` returns no wrapper options or values.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `psexec` | M | B3 M21 | own switches resume after the child command |
| `pwsh` | M | B4 #102 | `demo.ps1 -OutputFormat X` offers the host enum |
| `python` | M | B4 #103 | `-mhttp.server --he` offers interpreter flags |
| `stdbuf` | M | B5 #136 | wrapper options and MODEs offered after the child command |
| `uv` | M | B5 #158 | `run child --off` offers uv `--offline` |
| `wslc` | M | B6 #169 | `exec demo --us` offers host `--user` |
| `wsl` | M | B6 #170 | `--exec tool --us` offers host `--user` |
| `xargs` | M | B6 #173 | `echo --he` offers xargs `--help`; `-- to` counts `--` as the child |

<a id="d3"></a>
### D3. State read from text right of the cursor

**Wave 5. Fix rule:** Build settled state and the predecessor from element extents strictly before the active word.

**Shared test:** Repeat each value-slot probe with a trailing operand: same candidates as at end of line.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `apm` | M | B1 M15 | `--format j^ --yes` loses `json` |
| `base32` | M | B1 M1 | `-w ^ file.txt` returns paths, not widths |
| `comm` | M | B1 M4 | `--output-delimiter ^ README.md` returns paths |
| `csplit` | M | B1 M1 | `--suffix-format %0^ FILE` loses the formats |
| `cut` | M | B1 M1 | `--bytes ^ README.md` offers filenames |
| `date` | M | B1 M1 | `--date to^ --utc` loses `today` |
| `df` | M | B1 M1 | `--type nt^ --total` loses `ntfs` |
| `dotnet` | M | B2 M3 | `watch ^ run` hides the watch commands |
| `env` | M | B2 M3 | `-u T^ tail` loses the variable |
| `fmt` | M | B2 M3 | `--width 7^ next` offers a directory |
| `fold` | M | B2 M3 | `--width 7^ next` offers a directory |
| `head` | M | B2 M3 | `-n 1^ later` loses the numeric ladder |
| `ln` | M | B2 M3 | `-S ^ target` loses the suffixes |
| `mktemp` | M | B3 M7 | later template drops the directory-only `-p` result |
| `nl` | M | B3 M7 | `--number-format r^ later` offers a filename |
| `nproc` | M | B3 M7 | later token drops the `--ignore` hint |
| `od` | M | B3 M7 | later token drops the `-A` radix |
| `paste` | M | B3 M7 | later token makes the delimiter a file |
| `pr` | M | B3 M7 | `--width 7^ note.txt` offers a file |
| `psfile` | M | B3 M7 | `-^ 123` enables `-c` from a later identifier |
| `psping` | M | B4 #97 | `-i^ 1 -b` loses `-i` |
| `ptx` | M | B4 #101 | `--width 8^0 tail` reports no value slot |
| `shred` | M | B5 #131 | `-n 3^ tail` offers a file |
| `shuf` | M | B5 #132 | `-i ^ tail` and `-n 2^ tail` lose the value branch |
| `stat` | M | B5 #135 | `--cached a^ input.txt` offers a file |
| `stdbuf` | M | B5 #136 | `-o ^ dummy` gives no MODE |
| `systeminfo` | M | B5 #139 | `/FO C^ /NH` loses `CSV` |
| `touch` | M | B5 #147 | `--date to^ file` offers files; quoted enum and miss fall through |
| `unexpand` | M | B5 #154 | `--tabs 4^ input` offers a file |
| `vdir` | M | B5 #159 | `--sort si^ze tail` loses `size` |
| `wevtutil` | M | B6 #162 | `gl Te^ /f:Text` loses the log |
| `where` | M | B6 #163 | `/R Te^ *.exe` loses the directory |
| `winapp` | M | B6 #165 | `r^ new` loses `run` |
| `wsl` | M | B6 #170 | `--shell-type lo^ --list` loses `login` |

<a id="d4"></a>
### D4. Mid-word cursor: prefix and whole word conflated

**Wave 5. Fix rule:** Filter on the active element sliced at the cursor; replace according to the engine span.

**Shared test:** `--opt^junk` returns the same candidates as `--opt^`.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `npm` | M | B3 M8 | `vers^zzz` loses candidates |
| `OhMyPosh` | M | B3 M8 | `--shell=p^zz` loses candidates |
| `pathchk` | M | B3 M8 | `--v^zzz` loses candidates |
| `playwright_cli` | M | B3 M8 | browser prefix `fir^zz` loses candidates |
| `psmux` | M | B3 M8 | `sele^ZZZZ` loses candidates |
| `testlimit` | M | B5 #145 | `-^accepteula` returns only `-accepteula` |
| `tskill` | M | B5 #150 | `/I^junk` misses `/ID:` |
| `uv` | M | B5 #158 | `--off^bad` loses `--offline` |
| `wc` | M | B5 #160 | `--he^bad` loses `--help` |
| `xargs` | M | B6 #173 | `--arg-file=alpha^BAD` loses the file |

<a id="d5"></a>
### D5. Command start and offset base wrong

**Wave 5. Fix rule:** Use the command elements of the actual command in one coordinate system. Skip `&` and preceding statements.

**Shared test:** Prefix each probe with `1; ` and with `& `: same candidates.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `apm` | M | B1 M15 | `1; apm init --format j` loses `json` |
| `contig` | M | B1 M5 | `& contig` counts the command name as an operand |
| `python` | M | B4 #103 | `& python` treats `python` as the script |
| `tskill` | M | B5 #150 | `& tskill` treats `tskill` as a process target |
| `wslconfig` | M | B6 #168 | `0; wslconfig /s Te^zz` uses an absolute cursor on relative text |

<a id="d6"></a>
### D6. Quoted or escaped text routed by source spelling

**Wave 5. Fix rule:** Classify settled elements by decoded constant value (either quote style, backtick escapes) without evaluating. Treat whitespace inside an open quote as part of the active word.

**Shared test:** Quote each settled subcommand or switch, and put a space inside an open quote: same routing as unquoted.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `attrib` | M | B1 M9 | backtick-escaped space replaces the absolute argument |
| `autorunsc` | M | B1 M9 | space inside open `-o "Demo ` quote leaves the path slot |
| `contig` | M | B1 M5 | space inside an open quote shifts the positional slot |
| `cursor_agent` | M | B1 M7 | quoted `'mcp'` loses child commands |
| `dism` | M | B2 M4 | quoted `'/Mount-Image'` loses child switches |
| `DSC` | M | B2 M4 | quoted `'config'` loses child switches |
| `findstr` | M | B2 M4 | space inside `/C:"two ` makes results replace the whole `/C:` word |
| `grok` | M | B2 M4 | quoted `'plugin'` loses child switches |
| `handle` | M | B2 M1 | single-quoted process name counted as two operands |
| `just` | M | B2 M4 | recorder receives `"red` with the opening quote |
| `listdlls` | M | B2 M4 | `-d "paper a` loses the matching DLL |
| `OhMyPosh` | M | B3 M12 | quoted `init` loses shell choices |
| `ollama` | M | B3 M15 | space in an open quote after `create -f` ends the filename |
| `pnpm` | M | B3 M12 | quoted `run` loses the script |
| `psfile` | M | B3 M12 | quoted host hides `-u` |
| `pskill` | M | B3 M12 | quoted host hides remote-process hints |
| `pslist` | M | B3 M12 | quoted host hides `-u` |
| `psloglist` | M | B3 M12 | single-quoted host file yields a local provider |
| `regjump` | M | B4 #109 | space at the end of an open quoted key resets to roots |
| `rustc` | M | B4 #114 | space inside open `--out-dir "demo ` quote ends the word |
| `sdelete` | M | B4 #122 | whitespace inside an open quoted path ends the argument (static) |
| `sigcheck` | M | B5 #133 | space in open quote reopens switches; escaped space echoes a fragment |
| `systeminfo` | M | B5 #139 | quoted `"LIST"` not recognized, `/NH` offered |
| `takeown` | M | B5 #142 | space inside open `/F "name ` quote offers switches |
| `tar` | M | B5 #143 | space inside open `-f "name ` quote ends the word |
| `testlimit` | M | B5 #145 | quoted `'-c'` bypasses last-option enforcement |
| `test` | M | B5 #146 | quoted `'-t'` falls to filesystem results |
| `tr` | M | B5 #149 | backtick-escaped space misses the fixture file |
| `tsort` | M | B5 #151 | backtick-escaped space misses the fixture file (shared with tr) |
| `wecutil` | M | B6 #161 | quoted `"gs"` and escaped space break matching |
| `whoami` | M | B6 #164 | quoted `'/UPN'` not recognized as terminal |
| `wsb` | M | B6 #167 | space in open `--host-path "` quote and quoted verb lose routing |
| `wsl` | M | B6 #170 | quoted `"Build Lab"` split by the regex tokenizer |
| `yes` | M | B6 #175 | space inside open `"abc ` quote treated as an empty operand |
| `zip` | M | B6 #176 | `--out="al` keeps the opening quote in the filename |
| `7z` | L | B1 L14 | quoted `'a'` loses paths; quoted `--` re-enables switches |
| `autorunsc` | L | B1 L9 | quoted category prefix gets no continuations |
| `compact` | L | B1 L5 | quoted `'/?'` does not suppress `/EXE` |
| `false` | L | B2 L1 | `"--he` does not match `--help` |
| `link` | L | B2 L1 | backtick-escaped space misses the fixture file |
| `netsh` | L | B3 L3 | tag values lost after a double quote |
| `od` | L | B3 L3 | quoted prefix loses attached format choices |
| `ollama` | L | B3 L3 | `--format='j` loses `json` |
| `onemd` | L | B3 L3 | open single quote loses the attached fidelity choice |
| `opencode` | L | B3 L3 | double-quoted format prefix loses `json` |
| `realpath` | L | B4 #107 | backtick-escaped space kept in the lookup key |
| `sbx` | L | B4 #118 | fully quoted attached enum yields no match |
| `sha384sum` | L | B4 #128 | typographic opening quote left in the filename |
| `uname` | L | B5 #153 | quoted `"--ke` matches no option |
| `unexpand` | L | B5 #154 | backtick-escaped space misses the fixture file (shared) |
| `uniq` | L | B5 #155 | backtick-escaped space misses the fixture file (shared) |
| `unlink` | L | B5 #156 | backtick-escaped space misses the fixture file (shared) |

<a id="d7"></a>
### D7. Owned value slot falls through to filenames or the wrong type

**Wave 5. Fix rule:** Separate slot ownership from match count: a recognized free-text, numeric or enum slot returns a handled result on a prefix miss.

**Shared test:** Unmatched prefix in each value slot with a same-prefix fixture file present: the file is not offered.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `comm` | M | B1 M4 | `--output-delimiter REA` offers `README.md` |
| `join` | M | B2 M5 | `-a ma` offers a file where only 1 or 2 is valid |
| `jq` | M | B2 M5 | `--args . ma` offers a file for a string |
| `ln` | M | B2 M5 | `-t pa` admits regular files in a directory slot |
| `onemd` | M | B3 M17 | extension filter dropped on a prefix miss |
| `stat` | M | B5 #135 | `-c fmt` offers `fmt.txt` |
| `stdbuf` | M | B5 #136 | quoted or valid MODE emits nothing, leaving file fallback |
| `tac` | M | B5 #140 | `-s Al` offers `Alpha.txt`; `-s ^ file` misses the slot; `<string>` inserted |
| `tail` | M | B5 #141 | `-n 1` offers file `1sample` |
| `truncate` | M | B5 #148 | `-s 1f` offers file `1file` |
| `uniq` | M | B5 #155 | `-f 123` offers file `123.txt` |
| `wslc` | M | B6 #169 | image prefix containing `/` sent to path lookup |
| `numfmt` | L | B3 L6 | numeric operand `42` offers file `42fixture` |

<a id="d8"></a>
### D8. Operand arity and option-value consumption

**Wave 5. Fix rule:** Consume option values, including pending and optional ones, before counting positionals. Stop offering operands once arity is met; repeat only variadic slots.

**Shared test:** Filled-form probes return no extra operands; separate and attached option values give the same positional state.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `cargo` | M | B1 M18 | separate `--limit 2` counted as a positional |
| `docker` | M | B2 M5 | repeated container operands stop completing after two |
| `DSC` | M | B2 M5 | `resource list NAME --out` loses the output flag |
| `fsutil` | M | B2 M5 | `/l` value counted as the directory operand (static) |
| `gawk` | M | B2 M5 | `-f prog.awk inp` offers only `inp=`, no files (static) |
| `grep` | M | B2 M2 | `-e --color=a` treats the pending pattern as a switch |
| `procdump` | M | B3 M19 | quoted `-dc` comment and optional `-r` count mis-consumed |
| `pslist` | M | B3 M20 | omitted optional `-s` interval hides the process operand |
| `py` | M | B4 #104 | selectors offered after a runtime is already selected |
| `tar` | M | B5 #143 | pending `--format f` read as a bundle |
| `test` | M | B5 #146 | `-n -t ` and `-e -` routed by spelling, not operand role |
| `uname` | M | B5 #153 | unsupported operand falls to filenames |
| `unlink` | M | B5 #156 | second filename offered after the sole FILE operand |
| `wpr` | M | B6 #166 | profile names offered again after the plus-delimited list |
| `zip` | M | B6 #176 | `-Z -s` offers split sizes while a value is pending |
| `autorunsc` | L | B1 L10 | second user offered after one is supplied |
| `claude` | L | B1 L19 | `import codex ge` offers a second source |
| `link` | L | B2 L1 | paths offered after both required operands |
| `mktemp` | L | B3 L10 | template offered after the positional is filled; X-run check wrong |
| `onemd` | L | B3 L10 | second help target offered after `help import` |
| `scoop` | L | B4 #120 | `help list ` repeats all topics |
| `uniq` | L | B5 #155 | third operand completed after INPUT and OUTPUT |

<a id="d9"></a>
### D9. Option scope: global, subcommand, verb, mode, terminal switch and case

**Wave 5. Fix rule:** Use one merged option set for listing and value dispatch. Check verb and mode membership and terminal switches. Compare switches ordinally.

**Shared test:** Global option before and after a subcommand; case-distinct switch pairs; Tab after terminal help.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `claude` | M | B1 M20 | inline value offered for a boolean and for an out-of-scope option |
| `codex` | M | B1 M12 | global option before `resume` disables the session overlay |
| `ollama` | M | B3 M14 | discovered subcommand is listed but cannot reach its own help |
| `onemd` | M | B3 M16 | global flag before `import` stops command discovery |
| `playwright_cli` | M | B3 M13 | global `-s` value slot lost after a command; stale static flags kept |
| `rg` | M | B4 #111 | `-v`/`-H` equated with terminal `-V`/`-h` |
| `takeown` | M | B5 #142 | completed inline `/Sfixture` loses remote context; local `.` enumerated |
| `uv` | M | B5 #158 | short alias `-m` loses the enum of `--mode` |
| `wevtutil` | M | B6 #162 | `im /a:` and `im /r:` offer values for options the verb lacks |
| `wt` | M | B6 #172 | `nt -w l` gets no window value after a subcommand |
| `cargo_clippy` | L | B1 L16 | lint flag `-d` matched like `-D` |
| `copilot` | L | B1 L6 | `PLUGINS` matched case-insensitively |
| `psexec` | L | B3 L4 | switches offered after terminal help |
| `psfile` | L | B3 L5 | `-p` offered without `-u` |
| `psinfo` | L | B3 L4 | targets and switches offered after terminal help |
| `pskill` | L | B3 L4 | help offered again after help |
| `psloglist` | L | B3 L4 | flags offered after terminal help |
| `psloglist` | L | B3 L7 | local-only `-w` offered for a remote target (static) |
| `psmux` | L | B3 L11 | `-s` and `-S` both offered for `new -s` |
| `sha224sum` | L | B4 #126 | `--check --ta` offers output-only `--tag` |
| `sha256sum` | L | B4 #127 | `--check --ta` offers output-only `--tag` |
| `sha384sum` | L | B4 #128 | `--check --ta` offers output-only `--tag` |
| `tar` | L | B5 #143 | members `alpha` and `Alpha` deduplicated case-insensitively (part of the High) |
| `testlimit` | L | B5 #145 | `-?` offered again after terminal help |
| `wslconfig` | L | B6 #168 | list modifiers offered at root; root reopens after one |

<a id="d10"></a>
### D10. Option grammar details: clusters, short-option `=`, attached-only values, spelling

**Wave 5. Fix rule:** Restrict `=` routing to long options, validate short clusters, honor attached-only optional values and preserve the user's switch style.

**Shared test:** Per-script grammar probes named in the rows.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `base64` | M | B1 M10 | cluster `-diw` offered but its width value is not completed |
| `dd` | M | B1 M3 | fallback offers `--if=`; `status pr` is not attached as `status=` |
| `shred` | M | B5 #131 | `--remove ` offers modes that are attached-only |
| `zip` | M | B6 #176 | `-drxalpha ` drops out of pattern-list mode |
| `choco` | L | B1 L18 | single-dash long name `-sour` not matched |
| `date` | L | B1 L2 | `-I=s` offers `-I=seconds` |
| `df` | L | B1 L2 | `-B=M` offers `-B=MB` |
| `od` | L | B3 L3 | `-A=d` offered instead of `-Ad` |
| `ru` | L | B4 #117 | `/` and `/?` prefixes not routed to switches |
| `sha1sum` | L | B4 #125 | cluster `-bc` extended to `-bcw` against verify-mode rules |
| `winapp` | L | B6 #165 | `run --arch` treated as a value prefix |
| `winapp` | L | B6 #165 | schema slash aliases `/?` and `/h` not matched |

<a id="e1"></a>
### E1. Discovery without a deadline, output bound or need

**Wave 6. Fix rule:** Close stdin, bound wait and captured output with one deadline passed through nested calls, cache failure briefly, and skip discovery the current slot does not need.

**Shared test:** Stub child that never exits or never stops writing: the callback returns within budget with the fallback catalog.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `codex` | M | B1 M13 | launcher invoked synchronously with no deadline |
| `code_insiders` | M | B1 M13 | `--list-extensions` runs synchronously on a cache miss |
| `sbx` | M | B4 #118 | stdout read can block past the five-second budget (static) |
| `sum` | M | B5 #138 | cold help is synchronous and unbounded (static) |
| `tac` | M | B5 #140 | cold help is synchronous and unbounded (static) |
| `tail` | M | B5 #141 | cold help has no deadline or output cap (static) |
| `tar` | M | B5 #143 | member listing buffered whole; 5,000 cap applied afterwards (static) |
| `uptime` | M | B5 #157 | cold help has no timeout or output cap (static) |
| `wc` | M | B5 #160 | cold help has no deadline or stdin closure (static) |
| `wpr` | M | B6 #166 | `wpr -profiles` runs with no deadline or stdin closure (static) |
| `wslconfig` | M | B6 #168 | `wslconfig /l` runs with no deadline (static) |
| `wsl` | M | B6 #170 | `wsl -l -q` runs unqualified with no timeout or cache (static) |
| `wtcli` | M | B6 #171 | walk budget checked only after nested list calls |
| `yes` | M | B6 #175 | `yes --help` output collected without a bound (static) |
| `pslist` | L | B3 L12 | native help invoked without a timeout (static) |
| `psloglist` | L | B3 L12 | log-name catalog reached for a plain switch prefix (static) |
| `psping` | L | B4 #97 | root-help probe can wait five seconds without governing candidates |
| `rustc` | L | B4 #114 | flag prefix can initialize five lists sequentially (static) |
| `vdir` | n/r | B5 #159 | help capture has the same no-deadline caveat as uptime (static) |

<a id="e2"></a>
### E2. Help text parsed loosely

**Wave 6. Fix rule:** Parse option declaration columns only, take exit status into account, keep the fallback when output is only diagnostic, and do not depend on a localized heading.

**Shared test:** Help fixture with a diagnostic line and prose mentioning `--other`: neither becomes a candidate.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `schtasks` | M | B4 #119 | command table depends on the English `Parameter List:` heading |
| `sha512sum` | M | B5 #129 | diagnostic output cached as the option catalog |
| `shred` | M | B5 #131 | diagnostic output cached as the option catalog |
| `shuf` | M | B5 #132 | diagnostic output cached as the option catalog |
| `touch` | M | B5 #147 | diagnostic output replaces the fallback; unscoped, unbounded help |
| `truncate` | M | B5 #148 | diagnostic output replaces the fallback; unscoped, unbounded help |
| `tr` | M | B5 #149 | help prose option promoted to a flag (shared) |
| `tsort` | M | B5 #151 | help prose option promoted to a flag (shared) |
| `tty` | M | B5 #152 | help prose option promoted to a flag (shared) |
| `comfy_cli` | L | B1 L13 | `One of:` list drops a choice starting with a digit |
| `ollama` | L | B3 L8 | type-less boolean declaration gets no true/false |
| `onemd` | L | B3 L8 | only the first negated switch on a usage line is collected |
| `pr` | L | B3 L8 | option-shaped word in help prose becomes an option |
| `sed` | L | B4 #123 | help group with one known token skipped, dropping a new alias (static) |
| `uname` | L | B5 #153 | help prose `--old` promoted to a flag (shared) |
| `unexpand` | L | B5 #154 | help prose `--old` promoted to a flag (shared) |
| `uniq` | L | B5 #155 | help prose `--old` promoted to a flag (shared) |
| `unlink` | L | B5 #156 | help prose `--old` promoted to a flag (shared) |

<a id="e3"></a>
### E3. Empty or failed discovery result mishandled or miscached

**Wave 6. Fix rule:** Normalize results to arrays, cache empty results by timestamp, track successful initialization separately and allow retry after failure.

**Shared test:** Empty and unparseable help stubs under strict mode: no error, fallback retained, one discovery per TTL.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `ollama` | M | B3 M14 | unparseable help: strict-mode `.Count` error and fallback lost |
| `scoop` | M | B4 #120 | installed and manifest lists concatenated as strings |
| `wc` | M | B5 #160 | empty help marks the catalog initialized permanently (static) |
| `dism` | L | B2 L2 | empty elevated help causes a strict-mode `.Count` error |
| `fd` | L | B2 L2 | cache initialized on empty help with no retry |
| `pskill` | L | B3 L4 | null element in an empty array hides root help choices |
| `schtasks` | L | B4 #119 | zero-result query never hits the cache |
| `unexpand` | L | B5 #154 | missing-tool result never re-resolved on unchanged PATH |
| `wevtutil` | L | B6 #162 | empty log or publisher list bypasses the TTL |

<a id="e4"></a>
### E4. Discovery reads the wrong source or misjudges its result

**Wave 6. Fix rule:** Key caches by resolved root, query the source the command line names, and require successful evidence before trusting a probe.

**Shared test:** Per-script fixtures named in the rows.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `cargo_clippy` | M | B1 M17 | `[features] # comment` header not recognized |
| `cargo` | M | B1 M19 | toolchain probe treats error text as success |
| `pi` | M | B3 M22 | default profile paths used; resource cache keyed by kind only |
| `py` | M | B4 #104 | `-V:One\3` offers a nonexistent publisher/tag pair |
| `tar` | M | B5 #143 | prior `-C src` not applied when enumerating source operands |
| `wecutil` | M | B6 #161 | ASCII-only filter drops non-Latin subscription names |
| `whoami` | M | B6 #164 | catalog chosen from bare-name lookup, not the invoked executable |
| `wpr` | M | B6 #166 | built-in profiles appended to a custom `.wprp!` prefix |
| `cargo_clippy` | L | B1 L17 | regex accepts `autobenchs`, not `autobenches` |
| `choco` | n/r | B1 note | unranked note: obsolete `list --local-only` for 2.x (static) |

<a id="e5"></a>
### E5. Fallback catalog gaps

**Wave 7. Fix rule:** Align the static fallback with the companion guide.

**Shared test:** Missing-tool stub: documented options are present.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `base32` | L | B1 L11 | fallback lacks `-i` |
| `date` | L | B1 L1 | fallback row for `+%:::z` does not pass the parser |
| `dircolors` | L | B1 L4 | fallback duplicates `--print-database` and lacks `--csh` |
| `numfmt` | L | B3 L2 | fallback lacks `--delimiter`, `--from-unit`, `--to-unit` |
| `pathchk` | L | B3 L2 | fallback lacks `-P` |
| `pip` | L | B3 L2 | missing-tool path omits `index versions` |
| `ptx` | L | B4 #101 | fallback lacks `--gap-size` and `-W` |
| `sha256sum` | L | B4 #127 | fallback lacks `-b`/`--binary` |
| `sum` | L | B5 #138 | fallback lacks `-s` |
| `tty` | L | B5 #152 | fallback lacks `--quiet` |

<a id="f1"></a>
### F1. Typed prefix treated as a wildcard pattern

**Wave 7. Fix rule:** Compare by literal prefix.

**Shared test:** Prefix containing `[` or `*`: no error, literal match.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `copilot` | M | B1 M6 | `--host *` treated as a wildcard; `'[` raises an invalid-pattern error |
| `wsl` | L | B6 #170 | `--[` raises an invalid-wildcard error |
| `wt` | L | B6 #172 | `-p Lab[` raises an invalid-wildcard error |

<a id="f2"></a>
### F2. Result type and directory-only filtering

**Wave 7. Fix rule:** Forward `ProviderContainer` for directories and keep directory-only filters in every branch.

**Shared test:** Directory fixture: result type and filter asserted.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `cursor_agent` | L | B1 L8 | `--workspace` offers a file in a directory-only slot |
| `dd` | L | B1 L3 | directory result marked `ProviderItem` |
| `qwen` | L | B4 #105 | `--add-dir` returns a file as `ProviderItem` |
| `realpath` | L | B4 #107 | directory loses `ProviderContainer` |

<a id="f3"></a>
### F3. Documentation

**Wave 7. Fix rule:** Correct the companion guide or README.

**Shared test:** None.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `code_insiders` | L | B1 L20 | guide example passes obsolete `-WordToComplete` |
| `printenv` | L | B3 L9 | guide describes filename operands |
| `test` | L | B5 #146 | README calls the script help-driven; it is static |
| `winapp` | L | B6 #165 | guide table lists a placeholder for `create-external-catalog` |
| `tty` | n/r | B5 #152 | README describes filesystem operands; tool takes none |

<a id="f4"></a>
### F4. Other narrow matching defects

**Wave 7. Fix rule:** See the rows.

**Shared test:** See the rows.

| Script | Sev | Source | Observation |
|---|---|---|---|
| `agy` | L | B1 L15 | bare relative prefix echoes instead of matching a directory |
| `curl` | L | B1 L7 | `--variable %PREFIX` test is reversed and echoes the prefix |
| `psmux` | L | B3 L11 | colour list holds 0-15 and 255, guide says 0-255 (static) |

## Per-script index

Classes are listed in ledger order with the number of rows when a script has more than one in a class. **Top** is the highest severity among the script's rows.

| # | Script | Top | Rows | Classes |
|---:|---|---|---:|---|
| 1 | [`7z`](../7z_completer/7z_completer.ps1) | L | 1 | D6 |
| 2 | [`accesschk`](../accesschk_completer/accesschk_completer.ps1) | M | 3 | A2, C1, C3 |
| 3 | [`agy`](../agy_completer/agy_completer.ps1) | L | 1 | F4 |
| 4 | [`apm`](../apm_completer/apm_completer.ps1) | M | 3 | D1, D3, D5 |
| 5 | [`attrib`](../attrib_completer/attrib_completer.ps1) | M | 1 | D6 |
| 6 | [`autorunsc`](../autorunsc_completer/autorunsc_completer.ps1) | M | 5 | A2, A3, D6 x2, D8 |
| 7 | [`base32`](../base32_completer/base32_completer.ps1) | M | 3 | D1, D3, E5 |
| 8 | [`base64`](../base64_completer/base64_completer.ps1) | M | 2 | D1, D10 |
| 9 | [`basename`](../basename_completer/basename_completer.ps1) | M | 1 | D1 |
| 10 | [`bun`](../bun_completer/bun_completer.ps1) | M | 1 | D1 |
| 11 | [`cargo_binstall`](../cargo_binstall_completer/cargo_binstall_completer.ps1) | M | 1 | C3 |
| 12 | [`cargo_clippy`](../cargo_clippy_completer/cargo_clippy_completer.ps1) | M | 3 | D9, E4 x2 |
| 13 | [`cargo`](../cargo_completer/cargo_completer.ps1) | M | 3 | A1, D8, E4 |
| 14 | [`choco`](../choco_completer/choco_completer.ps1) | L | 2 | D10, E4 |
| 15 | [`cksum`](../cksum_completer/cksum_completer.ps1) | M | 1 | D1 |
| 16 | [`claude`](../claude_completer/claude_completer.ps1) | M | 3 | C3, D8, D9 |
| 17 | [`cmd`](../cmd_completer/cmd_completer.ps1) | M | 2 | A3, C1 |
| 18 | [`codex`](../codex_completer/codex_completer.ps1) | M | 3 | D1, D9, E1 |
| 19 | [`code_insiders`](../code_insiders_completer/code_insiders_completer.ps1) | M | 3 | D1, E1, F3 |
| 20 | [`comfy_cli`](../comfy_cli_completer/comfy_cli_completer.ps1) | L | 2 | D1, E2 |
| 21 | [`comm`](../comm_completer/comm_completer.ps1) | M | 3 | D1, D3, D7 |
| 22 | [`compact`](../compact_completer/compact_completer.ps1) | L | 1 | D6 |
| 23 | [`contig`](../contig_completer/contig_completer.ps1) | M | 2 | D5, D6 |
| 24 | [`copilot`](../copilot_completer/copilot_completer.ps1) | M | 2 | D9, F1 |
| 25 | [`csplit`](../csplit_completer/csplit_completer.ps1) | M | 2 | D1, D3 |
| 26 | [`curl`](../curl_completer/curl_completer.ps1) | M | 2 | D1, F4 |
| 27 | [`cursor_agent`](../cursor_agent_completer/cursor_agent_completer.ps1) | M | 2 | D6, F2 |
| 28 | [`cut`](../cut_completer/cut_completer.ps1) | M | 2 | D1, D3 |
| 29 | [`date`](../date_completer/date_completer.ps1) | M | 4 | D1, D3, D10, E5 |
| 30 | [`dd`](../dd_completer/dd_completer.ps1) | M | 2 | D10, F2 |
| 31 | [`df`](../df_completer/df_completer.ps1) | M | 3 | D1, D3, D10 |
| 32 | [`dircolors`](../dircolors_completer/dircolors_completer.ps1) | M | 2 | D1, E5 |
| 33 | [`dirname`](../dirname_completer/dirname_completer.ps1) | M | 1 | D1 |
| 34 | [`dism`](../dism_completer/dism_completer.ps1) | M | 2 | D6, E3 |
| 35 | [`docker`](../docker_completer/docker_completer.ps1) | H | 2 | A1, D8 |
| 36 | [`dotnet`](../dotnet_completer/dotnet_completer.ps1) | M | 2 | C1, D3 |
| 37 | [`DSC`](../DSC_completer/DSC_completer.ps1) | M | 2 | D6, D8 |
| 38 | [`du`](../du_completer/du_completer.ps1) | M | 2 | C2, D1 |
| 39 | [`env`](../env_completer/env_completer.ps1) | M | 2 | C1, D3 |
| 40 | [`expr`](../expr_completer/expr_completer.ps1) | M | 1 | C2 |
| 41 | [`factor`](../factor_completer/factor_completer.ps1) | M | 2 | C2, D1 |
| 42 | [`false`](../false_completer/false_completer.ps1) | L | 1 | D6 |
| 43 | [`fd`](../fd_completer/fd_completer.ps1) | M | 3 | A1, D1, E3 |
| 44 | [`findstr`](../findstr_completer/findstr_completer.ps1) | M | 1 | D6 |
| 45 | [`fmt`](../fmt_completer/fmt_completer.ps1) | M | 2 | D1, D3 |
| 46 | [`fold`](../fold_completer/fold_completer.ps1) | M | 2 | D1, D3 |
| 47 | [`fsutil`](../fsutil_completer/fsutil_completer.ps1) | M | 2 | C1, D8 |
| 48 | [`gawk`](../gawk_completer/gawk_completer.ps1) | M | 2 | C1, D8 |
| 49 | [`gh_cli`](../gh_cli_completer/gh_cli_completer.ps1) | M | 1 | C1 |
| 50 | [`Git`](../Git_completer/Git_completer.ps1) | H | 2 | A1, D1 |
| 51 | [`go`](../go_completer/go_completer.ps1) | M | 1 | D1 |
| 52 | [`grep`](../grep_completer/grep_completer.ps1) | M | 2 | D1, D8 |
| 53 | [`groff`](../groff_completer/groff_completer.ps1) | M | 2 | C1, C2 |
| 54 | [`grok`](../grok_completer/grok_completer.ps1) | M | 3 | C2, D1, D6 |
| 55 | [`handle`](../handle_completer/handle_completer.ps1) | M | 3 | C1, C2, D6 |
| 56 | [`head`](../head_completer/head_completer.ps1) | M | 3 | C2, D1, D3 |
| 57 | [`icacls`](../icacls_completer/icacls_completer.ps1) | H | 2 | A2, C1 |
| 58 | [`ipconfig`](../ipconfig_completer/ipconfig_completer.ps1) | M | 1 | C1 |
| 59 | [`join`](../join_completer/join_completer.ps1) | M | 2 | D1, D7 |
| 60 | [`jq`](../jq_completer/jq_completer.ps1) | M | 3 | C1, D1, D7 |
| 61 | [`just`](../just_completer/just_completer.ps1) | M | 1 | D6 |
| 62 | [`link`](../link_completer/link_completer.ps1) | M | 3 | D1, D6, D8 |
| 63 | [`listdlls`](../listdlls_completer/listdlls_completer.ps1) | H | 3 | A1, C1, D6 |
| 64 | [`ln`](../ln_completer/ln_completer.ps1) | M | 3 | D1, D3, D7 |
| 65 | [`markitdown`](../markitdown_completer/markitdown_completer.ps1) | M | 3 | A2, C2, D1 |
| 66 | [`md5sum`](../md5sum_completer/md5sum_completer.ps1) | M | 2 | C3, D1 |
| 67 | [`mktemp`](../mktemp_completer/mktemp_completer.ps1) | M | 3 | C2, D3, D8 |
| 68 | [`netsh`](../netsh_completer/netsh_completer.ps1) | M | 4 | A1, C2, C4, D6 |
| 69 | [`nl`](../nl_completer/nl_completer.ps1) | M | 2 | D1, D3 |
| 70 | [`npm`](../npm_completer/npm_completer.ps1) | M | 3 | C1, D1, D4 |
| 71 | [`nproc`](../nproc_completer/nproc_completer.ps1) | M | 2 | D1, D3 |
| 72 | [`numfmt`](../numfmt_completer/numfmt_completer.ps1) | M | 4 | C1, D1, D7, E5 |
| 73 | [`od`](../od_completer/od_completer.ps1) | M | 3 | D3, D6, D10 |
| 74 | [`OhMyPosh`](../OhMyPosh_completer/OhMyPosh_completer.ps1) | M | 3 | A3, D4, D6 |
| 75 | [`ollama`](../ollama_completer/ollama_completer.ps1) | M | 6 | A3, D6 x2, D9, E2, E3 |
| 76 | [`onemd`](../onemd_completer/onemd_completer.ps1) | M | 5 | D6, D7, D8, D9, E2 |
| 77 | [`opencode`](../opencode_completer/opencode_completer.ps1) | M | 3 | B1, D1, D6 |
| 78 | [`paste`](../paste_completer/paste_completer.ps1) | M | 2 | D1, D3 |
| 79 | [`pathchk`](../pathchk_completer/pathchk_completer.ps1) | M | 4 | C5, D1, D4, E5 |
| 80 | [`pip`](../pip_completer/pip_completer.ps1) | M | 2 | D1, E5 |
| 81 | [`pi`](../pi_completer/pi_completer.ps1) | M | 3 | A1, D1, E4 |
| 82 | [`playwright_cli`](../playwright_cli_completer/playwright_cli_completer.ps1) | M | 3 | C1, D4, D9 |
| 83 | [`pnpm`](../pnpm_completer/pnpm_completer.ps1) | M | 2 | D1, D6 |
| 84 | [`printenv`](../printenv_completer/printenv_completer.ps1) | M | 3 | B1, C1, F3 |
| 85 | [`printf`](../printf_completer/printf_completer.ps1) | M | 2 | C3, D1 |
| 86 | [`procdump`](../procdump_completer/procdump_completer.ps1) | M | 2 | C1, D8 |
| 87 | [`pr`](../pr_completer/pr_completer.ps1) | M | 3 | D1, D3, E2 |
| 88 | [`psexec`](../psexec_completer/psexec_completer.ps1) | M | 4 | A2, C2, D2, D9 |
| 89 | [`psfile`](../psfile_completer/psfile_completer.ps1) | M | 4 | C3, D3, D6, D9 |
| 90 | [`psgetsid`](../psgetsid_completer/psgetsid_completer.ps1) | M | 3 | A2, C3 x2 |
| 91 | [`psinfo`](../psinfo_completer/psinfo_completer.ps1) | M | 2 | A2, D9 |
| 92 | [`pskill`](../pskill_completer/pskill_completer.ps1) | M | 4 | C1, D6, D9, E3 |
| 93 | [`pslist`](../pslist_completer/pslist_completer.ps1) | M | 4 | B2, D6, D8, E1 |
| 94 | [`psloglist`](../psloglist_completer/psloglist_completer.ps1) | M | 6 | A2, B2, D6, D9 x2, E1 |
| 95 | [`psmux`](../psmux_completer/psmux_completer.ps1) | M | 6 | A2, A3, C1, D4, D9, F4 |
| 96 | [`pspasswd`](../pspasswd_completer/pspasswd_completer.ps1) | M | 2 | A2, B2 |
| 97 | [`psping`](../psping_completer/psping_completer.ps1) | M | 2 | D3, E1 |
| 98 | [`psservice`](../psservice_completer/psservice_completer.ps1) | M | 2 | C1, C4 |
| 99 | [`psshutdown`](../psshutdown_completer/psshutdown_completer.ps1) | H | 2 | A2, C2 |
| 100 | [`pssuspend`](../pssuspend_completer/pssuspend_completer.ps1) | M | 1 | C3 |
| 101 | [`ptx`](../ptx_completer/ptx_completer.ps1) | M | 2 | D3, E5 |
| 102 | [`pwsh`](../pwsh_completer/pwsh_completer.ps1) | M | 1 | D2 |
| 103 | [`python`](../python_completer/python_completer.ps1) | M | 2 | D2, D5 |
| 104 | [`py`](../py_completer/py_completer.ps1) | M | 2 | D8, E4 |
| 105 | [`qwen`](../qwen_completer/qwen_completer.ps1) | M | 2 | C2, F2 |
| 106 | [`readlink`](../readlink_completer/readlink_completer.ps1) | M | 1 | D1 |
| 107 | [`realpath`](../realpath_completer/realpath_completer.ps1) | L | 2 | D6, F2 |
| 108 | [`RegDelNull`](../RegDelNull_completer/RegDelNull_completer.ps1) | H | 1 | C1 |
| 109 | [`regjump`](../regjump_completer/regjump_completer.ps1) | M | 1 | D6 |
| 110 | [`reg`](../reg_completer/reg_completer.ps1) | M | 1 | C1 |
| 111 | [`rg`](../rg_completer/rg_completer.ps1) | M | 2 | D1, D9 |
| 112 | [`robocopy`](../robocopy_completer/robocopy_completer.ps1) | H | 1 | A2 |
| 113 | [`rtk`](../rtk_completer/rtk_completer.ps1) | H | 1 | A4 |
| 114 | [`rustc`](../rustc_completer/rustc_completer.ps1) | M | 2 | D6, E1 |
| 115 | [`rustfmt`](../rustfmt_completer/rustfmt_completer.ps1) | H | 1 | C1 |
| 116 | [`rustup`](../rustup_completer/rustup_completer.ps1) | H | 1 | A1 |
| 117 | [`ru`](../ru_completer/ru_completer.ps1) | L | 1 | D10 |
| 118 | [`sbx`](../sbx_completer/sbx_completer.ps1) | M | 2 | D6, E1 |
| 119 | [`schtasks`](../schtasks_completer/schtasks_completer.ps1) | M | 3 | C4, E2, E3 |
| 120 | [`scoop`](../scoop_completer/scoop_completer.ps1) | M | 3 | C1, D8, E3 |
| 121 | [`sc`](../sc_completer/sc_completer.ps1) | H | 1 | C1 |
| 122 | [`sdelete`](../sdelete_completer/sdelete_completer.ps1) | M | 3 | C4, C5, D6 |
| 123 | [`sed`](../sed_completer/sed_completer.ps1) | L | 1 | E2 |
| 124 | [`seq`](../seq_completer/seq_completer.ps1) | M | 1 | C1 |
| 125 | [`sha1sum`](../sha1sum_completer/sha1sum_completer.ps1) | M | 2 | D1, D10 |
| 126 | [`sha224sum`](../sha224sum_completer/sha224sum_completer.ps1) | M | 2 | D1, D9 |
| 127 | [`sha256sum`](../sha256sum_completer/sha256sum_completer.ps1) | M | 3 | D1, D9, E5 |
| 128 | [`sha384sum`](../sha384sum_completer/sha384sum_completer.ps1) | M | 3 | D1, D6, D9 |
| 129 | [`sha512sum`](../sha512sum_completer/sha512sum_completer.ps1) | M | 3 | C3, D1, E2 |
| 130 | [`shellrunas`](../shellrunas_completer/shellrunas_completer.ps1) | M | 2 | C2, C5 |
| 131 | [`shred`](../shred_completer/shred_completer.ps1) | H | 6 | C2, C3, D1, D3, D10, E2 |
| 132 | [`shuf`](../shuf_completer/shuf_completer.ps1) | M | 4 | C2, D1, D3, E2 |
| 133 | [`sigcheck`](../sigcheck_completer/sigcheck_completer.ps1) | H | 2 | A2, D6 |
| 134 | [`split`](../split_completer/split_completer.ps1) | M | 3 | A1, A2, D1 |
| 135 | [`stat`](../stat_completer/stat_completer.ps1) | M | 4 | A2, D1, D3, D7 |
| 136 | [`stdbuf`](../stdbuf_completer/stdbuf_completer.ps1) | H | 6 | A1, A2, A3, D2, D3, D7 |
| 137 | [`strings`](../strings_completer/strings_completer.ps1) | H | 3 | A2, C2, C3 |
| 138 | [`sum`](../sum_completer/sum_completer.ps1) | M | 4 | A2, D1, E1, E5 |
| 139 | [`systeminfo`](../systeminfo_completer/systeminfo_completer.ps1) | M | 4 | B1, C2, D3, D6 |
| 140 | [`tac`](../tac_completer/tac_completer.ps1) | M | 4 | A2, D1, D7, E1 |
| 141 | [`tail`](../tail_completer/tail_completer.ps1) | M | 3 | D1, D7, E1 |
| 142 | [`takeown`](../takeown_completer/takeown_completer.ps1) | H | 3 | A2, D6, D9 |
| 143 | [`tar`](../tar_completer/tar_completer.ps1) | H | 7 | C5, D1, D6, D8, D9, E1, E4 |
| 144 | [`tasklist`](../tasklist_completer/tasklist_completer.ps1) | H | 2 | C1, C4 |
| 145 | [`testlimit`](../testlimit_completer/testlimit_completer.ps1) | M | 4 | C2, D4, D6, D9 |
| 146 | [`test`](../test_completer/test_completer.ps1) | M | 4 | C2, D6, D8, F3 |
| 147 | [`touch`](../touch_completer/touch_completer.ps1) | M | 4 | C2, D1, D3, E2 |
| 148 | [`truncate`](../truncate_completer/truncate_completer.ps1) | M | 4 | C2, D1, D7, E2 |
| 149 | [`tr`](../tr_completer/tr_completer.ps1) | H | 4 | A2, D1, D6, E2 |
| 150 | [`tskill`](../tskill_completer/tskill_completer.ps1) | H | 4 | C1, C4, D4, D5 |
| 151 | [`tsort`](../tsort_completer/tsort_completer.ps1) | M | 4 | A2, D1, D6, E2 |
| 152 | [`tty`](../tty_completer/tty_completer.ps1) | M | 4 | D1, E2, E5, F3 |
| 153 | [`uname`](../uname_completer/uname_completer.ps1) | M | 4 | D1, D6, D8, E2 |
| 154 | [`unexpand`](../unexpand_completer/unexpand_completer.ps1) | M | 6 | C2, D1, D3, D6, E2, E3 |
| 155 | [`uniq`](../uniq_completer/uniq_completer.ps1) | M | 6 | C2, D1, D6, D7, D8, E2 |
| 156 | [`unlink`](../unlink_completer/unlink_completer.ps1) | M | 4 | D1, D6, D8, E2 |
| 157 | [`uptime`](../uptime_completer/uptime_completer.ps1) | M | 2 | D1, E1 |
| 158 | [`uv`](../uv_completer/uv_completer.ps1) | M | 4 | C2, D2, D4, D9 |
| 159 | [`vdir`](../vdir_completer/vdir_completer.ps1) | M | 4 | C2, D1, D3, E1 |
| 160 | [`wc`](../wc_completer/wc_completer.ps1) | M | 5 | C1, D1, D4, E1, E3 |
| 161 | [`wecutil`](../wecutil_completer/wecutil_completer.ps1) | M | 2 | D6, E4 |
| 162 | [`wevtutil`](../wevtutil_completer/wevtutil_completer.ps1) | H | 4 | C1, D3, D9, E3 |
| 163 | [`where`](../where_completer/where_completer.ps1) | H | 3 | A3, C1, D3 |
| 164 | [`whoami`](../whoami_completer/whoami_completer.ps1) | M | 3 | C3, D6, E4 |
| 165 | [`winapp`](../winapp_completer/winapp_completer.ps1) | M | 4 | D3, D10 x2, F3 |
| 166 | [`wpr`](../wpr_completer/wpr_completer.ps1) | M | 3 | D8, E1, E4 |
| 167 | [`wsb`](../wsb_completer/wsb_completer.ps1) | M | 1 | D6 |
| 168 | [`wslconfig`](../wslconfig_completer/wslconfig_completer.ps1) | M | 4 | C1, D5, D9, E1 |
| 169 | [`wslc`](../wslc_completer/wslc_completer.ps1) | H | 4 | A1, C1, D2, D7 |
| 170 | [`wsl`](../wsl_completer/wsl_completer.ps1) | M | 6 | C1, D2, D3, D6, E1, F1 |
| 171 | [`wtcli`](../wtcli_completer/wtcli_completer.ps1) | M | 2 | C1, E1 |
| 172 | [`wt`](../wt_completer/wt_completer.ps1) | M | 3 | C1, D9, F1 |
| 173 | [`xargs`](../xargs_completer/xargs_completer.ps1) | H | 7 | A1, A2, A3, C1, C2, D2, D4 |
| 174 | [`xcopy`](../xcopy_completer/xcopy_completer.ps1) | H | 2 | A1, A2 |
| 175 | [`yes`](../yes_completer/yes_completer.ps1) | M | 4 | C2, D1, D6, E1 |
| 176 | [`zip`](../zip_completer/zip_completer.ps1) | H | 6 | A1, A2, C2, D6, D8, D10 |
