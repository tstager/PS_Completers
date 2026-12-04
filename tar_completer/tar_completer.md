# tar completer

## What it completes / overview

`tar_completer.ps1` registers a native PowerShell completer for `tar` and `tar.exe`.

It models whichever `tar` `Get-Command` resolves first. Two builds usually coexist on Windows: the libarchive `bsdtar` in `System32` and Git for Windows' GNU tar. The completer runs `tar --version` once per session and picks the flavor:

- `bsdtar`: the static catalog below, verified against `bsdtar 3.8.8`
- `GNU tar`: a catalog parsed live from `tar --help` (modes, every option with its description, `--format` values, `--quoting-style` styles), because GNU tar rejects roughly a third of the bsdtar spellings (`--cd`, `--norecurse`, `--fast-read`, `--newer-than`, ...) and adds modes of its own

It combines:

- mode-first completion for `-c`, `-r`, `-t`, `-u`, and `-x` (plus `-A`/`--catenate`, `--delete`, `-d`/`--diff`, `--test-label` under GNU tar)
- common and mode-specific short/long options
- archive and directory path completion for `-f` and `-C`
- file/directory operand completion in create/append/update modes
- member names of the archive named by `-f` in list/extract/compare/delete modes, then pattern hints
- value hints for `--format` and `--mtime`

## Registration and command names

The script ends by calling:

```powershell
Register-ArgumentCompleter -Native -CommandName 'tar', 'tar.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tar -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
```

Load it into the current session with:

```powershell
. .\tar_completer.ps1
```

## How completion works

### Initialization

On first use, the script creates `$script:TarCompletionCatalog` and:

- verifies `tar.exe` is available and remembers its resolved path; only an `.exe` or extensionless file is used, so a `tar.cmd`/`tar.bat` batch file is never started
- runs `tar --version` once to decide between the `bsdtar` and `GNU tar` flavors; this probe and the `GNU tar` `--help` read below have the same bounds as the member listing (stdin closed, one 5-second deadline, a 1 MB buffer, tar stopped on any limit), and a help text cut short is not parsed, so the static catalog stays
- for `bsdtar`, seeds a static catalog aligned with the local `bsdtar --help` output and relevant `bsdtar` documentation
- for `GNU tar`, parses `tar --help` into the same spec shape (including the lines such as `--exclude-caches-under`, `--exclude-tag-all=FILE` and `--ignore-command-error` that leave a single space before their description): value kinds are inferred from the placeholders (`FILE`, `DIR`, `DATE-OR-FILE`, `NUMBER`, `FORMAT`, `PATTERN`, `PROG`, ...), `[=VALUE]` options are marked optional so they never swallow the next token, and enum placeholders (`ORDER`, `METHOD`, `STYLE`, `CONTROL`, `TYPE`) get their documented value sets
- prepares small hint sets for `--mtime` and archive-entry patterns

### Mode-aware parsing

`bsdtar` requires the first option to be a mode specifier, so the completer treats:

- `-c` / `--create`
- `-r` / `--append`
- `-t` / `--list`
- `-u` / `--update`
- `-x` / `--extract`

as the root of the command grammar. It also understands the historical bundled short form without a leading dash for common cases such as `tar cf archive.tar`; like tar, it reads such a bundle only as the first argument, so a later bare word (`tar -c f`) is an operand.

Settled arguments are read by their value without evaluating them, so a quoted switch (`'-t'`) chooses the mode like `-t`. After a settled `--`, no word is completed as an option or an attached option value.

Before a mode is chosen, completion focuses on mode tokens and `--help`.

After a mode is chosen, the completer offers:

- common options such as `-f`, `-b`, `-v`, `-w`, `-C`, `--exclude`, `--include`, `-T`, `-X`, `--strip-components`, `--newer*`/`--older*`, `--uid`/`--gid`/`--uname`/`--gname`, `--options`, `--passphrase`
- create/update options such as `--format`, `--posix`, `--mtime`, `--clamp-mtime`, `-L`, `--one-file-system`, `--owner`/`--group`
- compression options (`-z`, `-j`, `-J`, `--lzma`, `--zstd`, `--lz4`, `--lzop`, `-Z`, `-I`) in create, list, and extract mode, where `bsdtar` accepts them
- extract options such as `-k`, `-m`, `-O`, `-p`, `-U`, `--acls`/`--xattrs`/`--fflags`

Every option's mode set was verified against the live `bsdtar 3.8.8` binary (`tar -<mode> <option> -f nonexist.tar` fails on the archive, not on the option), so options appear only in the modes that accept them. `--help` and `--version` are offered in every slot.

### Value-aware completion

The completer routes to specific value completion for:

- `-f` / `--file`, `-T`, `-X`, `--newer-than`, `--older-than` → file path
- `-C` / `--directory` → directory path; after an earlier `-C`, a relative value is looked up under that directory, as tar joins it (`tar -c -C src -C <TAB>` lists the folders inside `src`), while an archive path stays relative to the shell location
- `--format` → the 18 formats this libarchive build accepts (`ustar`, `pax`, `paxr`, `cpio`, `odc`, `newc`, `shar`, `shardump`, `gnutar`, `v7tar`, `bsdtar`, `mtree`, `zip`, `7zip`, `iso9660`, `xar`, `raw`, `warc`)
- `--mtime`, `--newer`, `--older`, `--newer-mtime`, `--older-mtime` → date hints in the forms `bsdtar` parses (`yyyy-MM-dd`, `"yyyy-MM-dd HH:mm:ss"`, `@<unix-epoch>`), computed at completion time
- `--strip-components` → `1`, `2`, `3`; `-I` → common compression program names
- `--exclude` / `--include` → pattern hints plus path suggestions
- `--uid` / `--gid` → `0`, `1000`; `--uname` / `--gname`, `--options` and GNU free-text values → a `<name>`-style entry that is menu text only: accepting it on an empty slot inserts an empty `''` argument to fill in
- `--passphrase` → nothing: a typed or empty passphrase gets a null result, so it is never echoed into the menu and the filename fallback cannot replace it

A pending option value owns the next word whatever it looks like: `tar -c --format f<TAB>` completes formats, never a bundle or a file. When a format, date, count or other non-path value slot has no match, the typed word is kept, and an empty slot without matches gets nothing (a null result, which PowerShell 7.7 and later read as "no completions"), so the filename fallback never fills a value slot.

A quoted path that is still open (`tar -c -f "C:\Program Fi<Tab>`) is tokenized as one value and completes inside the quoted directory.
The typed directory part (`.\`, `./`, `..\`, and its separators) is kept as typed, and a file name that starts with a dash is offered as `.\-name` so PowerShell does not read it as a parameter.

It also understands compact forms such as `-cf`, `-xf`, and attached-value prefixes well enough to complete the value after the short option.

### Operand completion

In create/append/update modes, non-option operands complete as filesystem paths. A settled `-C <dir>` (`-C src`, `-Csrc`, `--directory=src`; a later relative `-C` is joined to the earlier one) is applied when looking them up, as tar applies it before reading the files: `tar -c -C src 1<TAB>` lists names inside `src` and inserts them as typed. The shell location is not changed. A typed path whose directory is not on a local filesystem drive (a UNC path in either spelling, `\\server\share` or `//server/share`, a mapped network drive, a non-FileSystem provider) is never enumerated and is kept as typed (the whole word, text after the cursor included, with the `@` of `@//server/share/a.tar`), so PowerShell's own file completion does not retry it either; an archive named by `-f` in such a location is never listed. A `-C` directory that is not on a local filesystem drive (a UNC path in either spelling, a mapped network drive, a non-FileSystem provider) is never enumerated. Whenever a lookup under a `-C` directory finds nothing (that directory is not local, does not exist, or holds no match), the whole typed word is kept and an empty position gets a null result, so PowerShell's filename fallback cannot list the shell location instead.

If the current operand starts with `@`, the completer treats it as the documented `@<archive>` form and completes the archive path after the `@`.

In list/extract modes (and GNU tar's `-d`/`--diff` and `--delete`), trailing operands are archive members rather than filesystem paths. When the command line already names an archive with `-f`/`--file` (`-f a.tar`, `-xf a.tar`, `-fa.tar`, `--file=a.tar`, old-style `xf a.tar`), the completer lists it with the resolved tar's own `-t -f`, read-only, and offers the member names first, followed by the wildcard-friendly pattern hints. Members that contain spaces or PowerShell metacharacters are quoted (single quotes by default, double quotes when you opened one). Members are kept apart by exact, case-sensitive name, so `alpha` and `Alpha` are both offered. A member whose name starts with a dash (`--help`) would reach tar as an option, quoted or not, and tar matches members by exact name, so it is offered only after a settled `--` (`tar -t -f a.tar -- <TAB>`).

The listing runs beside the archive with a relative name, because GNU tar reads `C:\...` as a remote `host:path` archive. It is bounded while it is read: one 5-second deadline, a fixed 1 MB output buffer and 5000 entries; tar is stopped (with its process tree) as soon as any limit is reached, a name cut off by the stop is dropped, and standard error is discarded unbuffered. The listing is cached per session, keyed by the tar binary, the archive path, its size and its write time, so a changed archive is listed again. A missing archive, a directory, `-f -` (stdin) or an archive the tar cannot read (for example a `.tgz` under GNU tar without `gzip` on `PATH`) falls back to the pattern hints alone.

## Dependencies or external command expectations

This completer expects:

- `tar.exe` to be available
- the local `bsdtar --help` surface to stay broadly consistent
- local filesystem access for archive/file/directory completion

## Usage / loading example

```powershell
. .\tar_completer.ps1

tar <TAB>
tar -c <TAB>
tar -cf <TAB>
tar -c --format <TAB>
tar -c @<TAB>
tar -x -f archive.tar <TAB>
```

## Limitations / notes

- Under GNU tar the option surface is only as complete as `tar --help`; options are not mode-gated there, and GNU's `-L` is the numeric `--tape-length`, not bsdtar's `--dereference`.
- Archive members are listed only when `-f` names a readable archive on disk; a first Tab on a large or compressed archive pays for one `tar -t` run (cold Tab measured at about 120-150 ms for a small archive and about 0.9 s for a 6000-entry one).
- The catalog covers the options verified against the installed `bsdtar 3.8.8`; macOS-only options (`--mac-metadata`, `--hfsCompression`, `--nodump`) and `-s` (rejected by this build) are deliberately left out.
