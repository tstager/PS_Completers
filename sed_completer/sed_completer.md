# sed completer

## What it completes / overview

`sed_completer.ps1` registers a standalone native PowerShell argument completer for GNU `sed`.

The script follows the repository's standalone completer pattern:

- it uses a script-scoped cache,
- it probes `sed --help` once to discover the locally available option tokens,
- it supplements that help-derived option set with the runtime-verified `--zero-terminated` alias for `-z`,
- and it adds value-aware behavior for script files, locales, line lengths, and positional input files.

## Registration and command names

The script registers a native completer for:

- `sed`
- `sed.exe`

Registration is done with:

```powershell
Register-ArgumentCompleter -Native -CommandName @('sed', 'sed.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-SedNative -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
```

## How completion works

### 1. One-time catalog initialization

`Initialize-SedCompletionCatalog` populates `$script:SedCompletionCatalog` once per session.

It stores:

- the discovered `sed` executable path,
- option tokens parsed from `sed --help`,
- the resolved option-definition table used by the completer,
- line-length hint values,
- sample in-place backup suffix hints,
- and a lazily initialized locale cache for `--locale`.

### 2. Help-text discovery

The primary source for option tokens is:

```powershell
sed --help
```

`ConvertFrom-SedHelpText` parses each synopsis line (tokens, value placeholder, wrapped description) and yields tokens such as:

- `-n`
- `--quiet`
- `--silent`
- `-e`
- `--expression`
- `-f`
- `--file`
- `-i`
- `--in-place`
- `--locale`
- `-l`
- `--line-length`
- `-E`
- `-r`
- `--regexp-extended`
- `-z`
- `--null-data`

Help is additive: static definitions are kept only when the installed build documents at least one of their tokens, and every help group the static table lacks (for example `--follow-symlinks` on stock GNU builds) is added with a value kind inferred from its placeholder (`script`, `script-file`, `SUFFIX`, `N`, `locale-name`). A value slot whose placeholder matches none of those kinds gets no completion: the placeholder is never inserted, typed text stays as it is, and the null result keeps PowerShell 7.7 from listing file names there. A help group that shares a token with a static definition adds its other spellings to that definition, so a new long alias documented next to `-n` completes and dispatches like `-n`. If help probing fails, the script falls back to the embedded option metadata so completion still works. Help is read only from a resolved `sed` application, never from a function, alias or script of the same name.

`--zero-terminated` is intentionally added even though the local help output omits it, because runtime verification showed that alias is accepted by the installed build.

### 3. Parse-state tracking

The completer keeps a small parse state while walking completed tokens:

- `EndOfOptions`
- `PendingSeparateOption`
- `ExplicitScriptSource`
- `ImplicitScriptConsumed`

That state is used to decide whether the current token should be treated as:

- another option,
- an option value,
- the implicit sed script,
- or an input file.

### 4. Value-aware option routing

The completer has special handling for these value-taking options:

- `-e`, `--expression`
  - consumes a script value
  - offers a small set of starter sed-command hints such as `s///`, `p`, `d`, and `q`
  - avoids falling back to generic file completion for that slot
- `-f`, `--file`
  - completes filesystem paths, with `.sed` files sorted earlier when present
- `--locale`
  - completes cached .NET culture names
  - includes both hyphenated and underscored forms such as `en-US` and `en_US`
  - intentionally does **not** suggest `POSIX`
- `-l`, `--line-length`
  - offers a few small numeric hints
- `-i`, `--in-place`
  - treats bare forms as valid options
  - supports conservative attached/equals suffix completion hints such as `.bak` and `~`

### 5. Positional semantics

The script respects sed's implicit-script behavior:

- if no explicit `-e` or `-f` source has been provided, the first non-option positional token is treated as the sed script
- that implicit script slot does **not** get file completion
- after an explicit script source exists, later positional arguments complete as input files
- after the implicit script has been consumed, later positional arguments complete as input files
- only a local file system location is looked up for a script file or an input file: a mapped network drive or another provider gets the whole word under the cursor (attached option prefix included, also with the cursor inside it) back unchanged
- a word whose value starts with two slashes in any mix is a UNC path, a bare host included (`\\server`, `//server`, `\\server\share`, `/\server\share`, or the backtick-escaped `` `/`/server ``); in every value and operand slot (the implicit script, `-e`/`--expression`, `-f`/`--file`, `-l`/`--line-length`, `--locale`, `-i` suffixes and input files) it gets the whole word back the same way, so neither the completer nor PowerShell's own file completion reaches the share
- a bare word's backtick escapes are undone before a path is matched, so ``.`\al`` completes the same names as `.\al`
- `--` stops option completion, but the first post-`--` positional token is still treated as the implicit script when no explicit script source exists yet

## Key completion behaviors / supported values

### Option completion

The completer returns the currently available help-derived options, including:

- `-n`, `--quiet`, `--silent`
- `--debug`
- `-e`, `--expression`
- `-f`, `--file`
- `-i`, `--in-place`
- `-b`, `--binary`
- `-C`, `--ignore-locale`
- `--locale`
- `-l`, `--line-length`
- `--posix`
- `-E`, `-r`, `--regexp-extended`
- `-s`, `--separate`
- `--sandbox`
- `-u`, `--unbuffered`
- `-z`, `--null-data`, `--zero-terminated`
- `--help`
- `--version`

Option matching is case-sensitive so `-e`, `-E`, and `-C` remain distinct.

### `--option=value` forms

The completer routes these forms to value completion when appropriate:

- `--expression=...`
- `--file=...`
- `--locale=...`
- `--line-length=...`
- `--in-place=...`

### Short attached forms

The completer also handles conservative attached short forms for:

- `-eSCRIPT` (an opening quote is preserved: `-e's/` completes to `-e's///'`)
- `-fPATH`
- `-l80`
- `-i.bak` (PowerShell splits the token into `-i` and `.bak`; the completer re-joins adjacent command elements before routing, and because PowerShell replaces only the element under the cursor, each candidate drops the part of the word left of it, so `-i.b` completes to `-i.bak` and `-f./sc` to `-f./script.sed`)

Bundled short flags are walked the way getopt does: flag letters continue, and the first letter that takes a value owns the rest of the word. So `-ne <TAB>` and `-nf <TAB>` complete the script and script-file slots, `-nes<TAB>` completes to `-nes///`, `-nl7<TAB>` to `-nl70`/`-nl72`, and `-si.b<TAB>` to `-si.bak`. Because `-i` takes an optional suffix, `-ni` leaves nothing pending, and `-in` means suffix `n`. A word that contains an unknown letter is left alone. An unrecognised `--option` is treated as an option, never as the implicit script, so the following slot keeps its meaning.

## Dependencies or external command expectations

This completer expects GNU `sed` to be installed if you want help-derived option discovery.

Preferred discovery source:

```powershell
sed --help
```

Locale completion uses .NET culture metadata from the current PowerShell runtime.

## Usage / loading example

Dot-source the script:

```powershell
. .\sed_completer.ps1
```

Example completion scenarios:

```powershell
sed --<TAB>
sed -f <TAB>
sed --file=.<TAB>
sed --locale <TAB>
sed --line-length=<TAB>
sed script.sed <TAB>
sed -e 's/x/y/' <TAB>
sed -- -n <TAB>
```

## Limitations / notes

- The completer does not try to fully synthesize sed-program text for `-e` or `--expression`; it only offers a few starter hints to avoid generic fallback completion.
- `-i` / `--in-place` suffix completion is intentionally conservative and limited to sample hints.
- A bundled word that ends on a value-taking letter (`-ne` with no space) still completes only option names; its value slot opens after the space.
- Help parsing drives option discovery and value modes; the embedded metadata supplies richer value hints for the options it knows and is the offline fallback.
