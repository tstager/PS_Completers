<#
.SYNOPSIS
    Registers a native PowerShell argument completer for rustc.

.DESCRIPTION
    Provides a help-driven native completer for `rustc` and `rustc.exe`.

    The completer keeps its top level compatible with `Import-CompleterScript` by
    limiting top-level content to `Set-StrictMode`, function definitions, and one
    literal `Register-ArgumentCompleter -Native` call.
#>

Set-StrictMode -Version 2.0

function New-RustcCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType = 'ParameterValue',
        [string]$ToolTip = $CompletionText,
        [string]$ListItemText = $CompletionText
    )

    if ([string]::IsNullOrWhiteSpace($ListItemText)) {
        $ListItemText = $CompletionText
    }

    if ([string]::IsNullOrWhiteSpace($ToolTip)) {
        $ToolTip = $ListItemText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $ListItemText,
        $ResultType,
        $ToolTip
    )
}

function Get-RustcTokenState {
    param(
        [string]$Line,
        [int]$CursorPosition
    )

    if ($null -eq $Line) {
        $Line = ''
    }

    $safeCursor = [Math]::Min([Math]::Max($CursorPosition, 0), $Line.Length)
    $prefix = $Line.Substring(0, $safeCursor)
    $tokens = New-Object System.Collections.Generic.List[string]
    $builder = New-Object System.Text.StringBuilder
    $openQuote = ''

    foreach ($character in $prefix.ToCharArray()) {
        $quoteKind = Get-RustcQuoteKind -Character $character
        if ($quoteKind) {
            if (-not $openQuote) {
                $openQuote = $quoteKind
            } elseif ($openQuote -eq $quoteKind) {
                $openQuote = ''
            }

            [void]$builder.Append($character)
            continue
        }

        if ([char]::IsWhiteSpace($character) -and -not $openQuote) {
            if ($builder.Length -gt 0) {
                [void]$tokens.Add($builder.ToString())
                [void]$builder.Clear()
            }

            continue
        }

        [void]$builder.Append($character)
    }

    # Whitespace inside an open quote belongs to the word being completed.
    $hasTrailingSpace = -not $openQuote -and $prefix -match '\s$'
    if ($builder.Length -gt 0) {
        [void]$tokens.Add($builder.ToString())
    }

    if ($hasTrailingSpace) {
        return [pscustomobject]@{
            TokensBeforeCurrent = @($tokens.ToArray())
            CurrentToken        = ''
        }
    }

    if ($tokens.Count -gt 0) {
        return [pscustomobject]@{
            TokensBeforeCurrent = @($tokens | Select-Object -First ($tokens.Count - 1))
            CurrentToken        = $tokens[$tokens.Count - 1]
        }
    }

    [pscustomobject]@{
        TokensBeforeCurrent = @()
        CurrentToken        = ''
    }
}

function Get-RustcQuoteKind {
    # PowerShell treats ' and U+2018-U+201B as single quotes, and " and
    # U+201C-U+201E as double quotes.
    param([char]$Character)

    if (($Character -eq [char]39) -or (($Character -ge [char]0x2018) -and ($Character -le [char]0x201B))) {
        return 'Single'
    }

    if (($Character -eq [char]34) -or (($Character -ge [char]0x201C) -and ($Character -le [char]0x201E))) {
        return 'Double'
    }

    ''
}

function Remove-RustcOuterQuotes {
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    $quoteKind = Get-RustcQuoteKind -Character $Value[0]
    if (-not $quoteKind) {
        return $Value
    }

    # An unterminated quote (the word being typed) has no closing character.
    $inner = $Value.Substring(1)
    if (($inner.Length -gt 0) -and ((Get-RustcQuoteKind -Character $inner[$inner.Length - 1]) -eq $quoteKind)) {
        $inner = $inner.Substring(0, $inner.Length - 1)
    }

    if ($quoteKind -eq 'Single') {
        return $inner -replace "([''\u2018-\u201B])[''\u2018-\u201B]", '$1'
    }

    $inner -replace '`([`"$\u201C-\u201E])', '$1'
}

function ConvertTo-RustcQuotedValue {
    param(
        [string]$Value,
        [string]$OriginalToken = ''
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $Value
    }

    # Keep the quote the user typed; otherwise quote only a value that a bare
    # word cannot carry. A comma is left bare on purpose: PowerShell hands
    # a,b to a native command unchanged, and an unquoted comma list is
    # completed one segment at a time (see the comma handling in the completer).
    $quoteKind = if ($OriginalToken) { Get-RustcQuoteKind -Character $OriginalToken[0] } else { '' }
    if (-not $quoteKind) {
        if (($Value -notmatch '[\s{}();|&<>''"`$\u2018-\u201E]') -and ($Value -notmatch '^[@#]')) {
            return $Value
        }

        $quoteKind = 'Single'
    }

    if ($quoteKind -eq 'Single') {
        return "'" + ($Value -replace "([''\u2018-\u201B])", '$1$1') + "'"
    }

    '"' + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + '"'
}

function Split-RustcPathToken {
    param([string]$Value)

    # Split on the last separator instead of Split-Path: Split-Path throws on an
    # empty string, and on a trailing separator it returns the directory itself
    # as the leaf, so a path slot could never descend.
    if ([string]::IsNullOrEmpty($Value)) {
        return [pscustomobject]@{ Prefix = ''; Parent = '.'; Leaf = '' }
    }

    if ($Value -match '^[A-Za-z]:$') {
        return [pscustomobject]@{ Prefix = $Value; Parent = ($Value + [IO.Path]::DirectorySeparatorChar); Leaf = '' }
    }

    $index = $Value.LastIndexOfAny([char[]]@('\', '/'))
    if ($index -lt 0) {
        return [pscustomobject]@{ Prefix = ''; Parent = '.'; Leaf = $Value }
    }

    $prefix = $Value.Substring(0, $index + 1)
    [pscustomobject]@{ Prefix = $prefix; Parent = $prefix; Leaf = $Value.Substring($index + 1) }
}

function Test-RustcLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a
    # UNC path in either spelling (\\ or //), a mapped network drive, an unknown drive or a
    # non-FileSystem provider is ruled out before any provider call could reach it. The root
    # comes from GetPathRoot, so a local path on Linux or macOS ('/home/me') passes too.
    param([string]$Path)

    if ($Path -match '^[\\/]{2}') {
        return $false
    }

    $provider = $null
    $drive = $null
    $errorCountBefore = $Error.Count
    try {
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
    } catch {
        # An unknown drive or provider is an expected miss while completing, not a fault to
        # leave behind in $Error.
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }

        return $false
    }

    if ($provider.Name -ne 'FileSystem' -or $resolved -match '^[\\/]{2}') {
        return $false
    }

    $root = [System.IO.Path]::GetPathRoot($resolved)
    if ([string]::IsNullOrEmpty($root)) {
        return $false
    }

    [System.IO.DriveInfo]::new($root).DriveType -ne [System.IO.DriveType]::Network
}

function Get-RustcPathCompletions {
    # CurrentToken is the word up to the cursor and RestOfWord the typed text after it: an
    # echo returns both, the whole word PowerShell replaces.
    param(
        [string]$CurrentToken,
        [string]$RestOfWord = '',
        [bool]$DirectoriesOnly = $false,
        [bool]$FilesOnly = $false,
        [bool]$RustSourceOnly = $false
    )

    $raw = if ($null -eq $CurrentToken) { '' } else { $CurrentToken }
    $clean = Remove-RustcOuterQuotes -Value $raw
    $split = Split-RustcPathToken -Value $clean
    $leaf = $split.Leaf

    # Only a local file system directory is listed. Anything else (a typed UNC path in
    # either spelling included) echoes the typed word, so PowerShell's own file
    # completion does not retry the same location.
    if ($clean -match '^[\\/]{2}' -or -not (Test-RustcLocalDirectory -Path $split.Parent)) {
        if ([string]::IsNullOrEmpty($raw)) {
            return @()
        }

        $typedWord = $raw + $RestOfWord
        return @(New-RustcCompletionResult -CompletionText $typedWord -ResultType 'ParameterValue' -ToolTip $typedWord -ListItemText $typedWord)
    }

    $results = New-Object System.Collections.Generic.List[System.Management.Automation.CompletionResult]
    try {
        $items = Get-ChildItem -LiteralPath $split.Parent -Force -ErrorAction Stop
    } catch {
        return @()
    }

    foreach ($item in $items) {
        if ($DirectoriesOnly -and -not $item.PSIsContainer) {
            continue
        }

        if ($FilesOnly -and $item.PSIsContainer) {
            continue
        }

        if ($RustSourceOnly -and -not $item.PSIsContainer -and $item.Extension -ne '.rs') {
            continue
        }

        if ($leaf -and -not $item.Name.StartsWith($leaf, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $completionPath = $split.Prefix + $item.Name
        if ($item.PSIsContainer) {
            $completionPath += [IO.Path]::DirectorySeparatorChar
        }

        $quoted = ConvertTo-RustcQuotedValue -Value $completionPath -OriginalToken $raw
        [void]$results.Add((New-RustcCompletionResult -CompletionText $quoted -ResultType 'ParameterValue' -ToolTip $item.FullName -ListItemText $item.Name))
    }

    @($results.ToArray() | Sort-Object ListItemText)
}

function Get-RustcCommandPath {
    if (Test-Path -LiteralPath variable:script:RustcCommandPath) {
        return $script:RustcCommandPath
    }

    # A native executable only: a rustc function, alias, rustc.ps1, rustc.cmd or rustc.bat
    # (the last two are Applications to PowerShell too) is never started on Tab.
    $command = Get-Command -Name rustc.exe, rustc -CommandType Application -ErrorAction Ignore |
        Where-Object { $_.Extension -eq '.exe' -or -not $_.Extension } |
        Select-Object -First 1
    $script:RustcCommandPath = if ($command) {
        if ($command.Source) { $command.Source } else { $command.Name }
    } else {
        $null
    }

    $script:RustcCommandPath
}

function Invoke-RustcProcess {
    param([string[]]$Arguments)

    $empty = [pscustomobject]@{ StdOut = @(); StdErr = @() }
    $commandPath = Get-RustcCommandPath
    if (-not $commandPath) {
        return $empty
    }

    # Bounded: stdin closed, both streams drained asynchronously, killed after
    # 5 s. The -C value probes need stderr, where rustc reports parse errors.
    $process = [System.Diagnostics.Process]::new()
    try {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new($commandPath)
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $startInfo.StandardErrorEncoding = [System.Text.Encoding]::UTF8
        # rustup picks the toolchain from the working directory.
        $location = Get-Location -PSProvider FileSystem -ErrorAction Ignore
        if ($location) {
            $startInfo.WorkingDirectory = $location.ProviderPath
        }
        foreach ($argument in $Arguments) {
            [void]$startInfo.ArgumentList.Add($argument)
        }

        $process.StartInfo = $startInfo
        [void]$process.Start()
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(5000)) {
            $process.Kill($true)
            return $empty
        }

        [pscustomobject]@{
            StdOut = @(($stdout.GetAwaiter().GetResult() -replace '\e\[[0-9;?]*[ -/]*[@-~]', '') -split '\r?\n')
            StdErr = @(($stderr.GetAwaiter().GetResult() -replace '\e\[[0-9;?]*[ -/]*[@-~]', '') -split '\r?\n')
        }
    } catch {
        $empty
    } finally {
        $process.Dispose()
    }
}

function Invoke-RustcText {
    param([string[]]$Arguments)

    @((Invoke-RustcProcess -Arguments $Arguments).StdOut)
}

function Get-RustcCatalog {
    if (Test-Path -LiteralPath variable:script:RustcCompletionCatalog) {
        return $script:RustcCompletionCatalog
    }

    $switches = @(
        [pscustomobject]@{ Token = '-h'; Aliases = @('-h', '--help'); Description = 'Display this message'; ValueKind = $null }
        [pscustomobject]@{ Token = '--cfg'; Aliases = @('--cfg'); Description = 'Configure the compilation environment.'; ValueKind = 'CfgSpec' }
        [pscustomobject]@{ Token = '--check-cfg'; Aliases = @('--check-cfg'); Description = 'Provide list of expected cfgs for checking.'; ValueKind = 'CheckCfgSpec' }
        [pscustomobject]@{ Token = '-L'; Aliases = @('-L'); Description = 'Add a directory to the library search path.'; ValueKind = 'LibrarySearchPath' }
        [pscustomobject]@{ Token = '-l'; Aliases = @('-l'); Description = 'Link generated crates to the specified native library.'; ValueKind = 'LinkLibrary' }
        [pscustomobject]@{ Token = '--crate-type'; Aliases = @('--crate-type'); Description = 'Specify emitted crate types.'; ValueKind = 'CrateType' }
        [pscustomobject]@{ Token = '--crate-name'; Aliases = @('--crate-name'); Description = 'Specify the crate name.'; ValueKind = 'CrateName' }
        [pscustomobject]@{ Token = '--edition'; Aliases = @('--edition'); Description = 'Specify the Rust edition.'; ValueKind = 'Edition' }
        [pscustomobject]@{ Token = '--emit'; Aliases = @('--emit'); Description = 'Specify emitted output types.'; ValueKind = 'EmitType' }
        [pscustomobject]@{ Token = '--print'; Aliases = @('--print'); Description = 'Print compiler information.'; ValueKind = 'PrintInfo' }
        [pscustomobject]@{ Token = '-g'; Aliases = @('-g'); Description = 'Equivalent to -C debuginfo=2.'; ValueKind = $null }
        [pscustomobject]@{ Token = '-O'; Aliases = @('-O'); Description = 'Equivalent to -C opt-level=3.'; ValueKind = $null }
        [pscustomobject]@{ Token = '-o'; Aliases = @('-o'); Description = 'Write output to file.'; ValueKind = 'OutputFile' }
        [pscustomobject]@{ Token = '--out-dir'; Aliases = @('--out-dir'); Description = 'Write output to directory.'; ValueKind = 'OutputDir' }
        [pscustomobject]@{ Token = '--explain'; Aliases = @('--explain'); Description = 'Explain an error code.'; ValueKind = 'ExplainCode' }
        [pscustomobject]@{ Token = '--test'; Aliases = @('--test'); Description = 'Build a test harness.'; ValueKind = $null }
        [pscustomobject]@{ Token = '--target'; Aliases = @('--target'); Description = 'Compile for a target tuple.'; ValueKind = 'TargetTriple' }
        [pscustomobject]@{ Token = '-A'; Aliases = @('-A', '--allow'); Description = 'Set lint allowed.'; ValueKind = 'LintName' }
        [pscustomobject]@{ Token = '-W'; Aliases = @('-W', '--warn'); Description = 'Set lint warnings.'; ValueKind = 'LintName' }
        [pscustomobject]@{ Token = '--force-warn'; Aliases = @('--force-warn'); Description = 'Set lint force-warn.'; ValueKind = 'LintName' }
        [pscustomobject]@{ Token = '-D'; Aliases = @('-D', '--deny'); Description = 'Set lint denied.'; ValueKind = 'LintName' }
        [pscustomobject]@{ Token = '-F'; Aliases = @('-F', '--forbid'); Description = 'Set lint forbidden.'; ValueKind = 'LintName' }
        [pscustomobject]@{ Token = '--cap-lints'; Aliases = @('--cap-lints'); Description = 'Cap lint level.'; ValueKind = 'LintLevel' }
        [pscustomobject]@{ Token = '-C'; Aliases = @('-C', '--codegen'); Description = 'Set a codegen option.'; ValueKind = 'CodegenOption' }
        [pscustomobject]@{ Token = '-V'; Aliases = @('-V', '--version'); Description = 'Print version info and exit.'; ValueKind = $null }
        [pscustomobject]@{ Token = '-v'; Aliases = @('-v', '--verbose'); Description = 'Use verbose output.'; ValueKind = $null }
        # Documented by `rustc --help -v` only, but accepted on every invocation.
        [pscustomobject]@{ Token = '--extern'; Aliases = @('--extern'); Description = 'Specify where an external rust library is located.'; ValueKind = 'ExternSpec' }
        [pscustomobject]@{ Token = '--sysroot'; Aliases = @('--sysroot'); Description = 'Override the system root.'; ValueKind = 'OutputDir' }
        [pscustomobject]@{ Token = '--error-format'; Aliases = @('--error-format'); Description = 'How errors and other messages are produced.'; ValueKind = 'ErrorFormat' }
        [pscustomobject]@{ Token = '--json'; Aliases = @('--json'); Description = 'Configure the JSON output of the compiler.'; ValueKind = 'JsonConfig' }
        [pscustomobject]@{ Token = '--color'; Aliases = @('--color'); Description = 'Configure coloring of output.'; ValueKind = 'ColorMode' }
        [pscustomobject]@{ Token = '--diagnostic-width'; Aliases = @('--diagnostic-width'); Description = 'Inform rustc of the width of the output.'; ValueKind = 'DiagnosticWidth' }
        [pscustomobject]@{ Token = '--remap-path-prefix'; Aliases = @('--remap-path-prefix'); Description = 'Remap source names in all output.'; ValueKind = 'RemapPathPrefix' }
        [pscustomobject]@{ Token = '--remap-path-scope'; Aliases = @('--remap-path-scope'); Description = 'Which scopes of paths --remap-path-prefix remaps.'; ValueKind = 'RemapPathScope' }
    )

    $aliasLookup = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
    foreach ($switch in $switches) {
        foreach ($alias in $switch.Aliases) {
            $aliasLookup[$alias] = $switch
        }
    }

    # The discovered lists start empty; Initialize-RustcCatalogPart fills each
    # one when the slot that needs it is completed.
    $script:RustcCompletionCatalog = [pscustomobject]@{
        Loaded         = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        Switches       = $switches
        AliasLookup    = $aliasLookup
        Editions       = @('2015', '2018', '2021', '2024', 'future')
        CrateTypes     = @('bin', 'lib', 'rlib', 'dylib', 'cdylib', 'staticlib', 'proc-macro')
        EmitTypes      = @('asm', 'llvm-bc', 'dep-info', 'link', 'llvm-ir', 'metadata', 'mir', 'obj', 'thin-link-bitcode')
        PrintInfos     = @('all-target-specs-json', 'backend-has-zstd', 'calling-conventions', 'cfg', 'check-cfg', 'code-models', 'crate-name', 'crate-root-lint-levels', 'deployment-target', 'file-names', 'host-tuple', 'link-args', 'native-static-libs', 'relocation-models', 'split-debuginfo', 'stack-protector-strategies', 'supported-crate-types', 'sysroot', 'target-cpus', 'target-features', 'target-libdir', 'target-list', 'target-spec-json', 'target-spec-json-schema', 'tls-models')
        LintLevels     = @('allow', 'warn', 'deny', 'forbid')
        LintNames      = @()
        LintGroups     = @()
        CodegenOptions = @()
        CodegenDescriptions = New-Object 'System.Collections.Generic.Dictionary[string, string]' ([System.StringComparer]::Ordinal)
        TargetTriples  = @()
        TargetCpus     = @()
        TargetFeatures = @('help')
        CodeModels     = @('tiny', 'small', 'kernel', 'medium', 'large')
        LtoModes       = @('off', 'thin', 'fat', 'yes', 'no')
        PanicModes     = @('abort', 'unwind')
        StripModes     = @('none', 'debuginfo', 'symbols')
        SplitDebuginfo = @('off', 'packed', 'unpacked')
        SymbolMangling = @('legacy', 'v0', 'hashed')
        OptLevels      = @('0', '1', '2', '3', 's', 'z')
        BoolValues     = @('yes', 'no', 'on', 'off', 'true', 'false')
    }

    $script:RustcCompletionCatalog
}

function Initialize-RustcCatalogPart {
    # Runs one discovery the first time a slot needs it, so each value slot starts
    # only its own probe. Switch names come from the static table and start none.
    param([string]$Part)

    $catalog = Get-RustcCatalog
    if (-not $catalog.Loaded.Add($Part)) {
        return
    }

    if ($Part -eq 'Lints') {
        # `rustc -W help` prints two tables: "Lint checks provided by rustc:" with a
        # default level per lint, and "Lint groups provided by rustc:" with the
        # group's sub-lints. Both are valid -A/-W/-D/-F/--force-warn values.
        $lintNames = New-Object System.Collections.Generic.List[string]
        $lintGroups = New-Object System.Collections.Generic.List[object]
        $inGroups = $false
        foreach ($line in (Invoke-RustcText -Arguments @('-W', 'help'))) {
            if ($line -match '^Lint groups provided by') {
                $inGroups = $true
                continue
            }

            if ($line -match '^[A-Za-z].*:\s*$') {
                $inGroups = $false
                continue
            }

            if ($line -match '^\s{2,}([a-z0-9][a-z0-9\-]*)\s{2,}(allow|warn|deny|forbid)\s{2,}') {
                [void]$lintNames.Add($matches[1])
                continue
            }

            if ($inGroups -and $line -match '^\s{2,}(?<name>[a-z0-9][a-z0-9\-]*)\s{2,}(?<sub>\S.*)$' -and $matches.name -ne 'name') {
                [void]$lintGroups.Add([pscustomobject]@{ Name = $matches.name; SubLints = $matches.sub.Trim() })
            }
        }

        $catalog.LintNames = @($lintNames.ToArray() | Sort-Object -Unique)
        $catalog.LintGroups = @($lintGroups.ToArray() | Sort-Object -Property Name -Unique)
    } elseif ($Part -eq 'Codegen') {
        $codegenOptions = New-Object System.Collections.Generic.List[string]
        foreach ($line in (Invoke-RustcText -Arguments @('-C', 'help'))) {
            if ($line -match '^\s+-C\s+([A-Za-z0-9\-]+)=val\b(?:\s+--\s+(.*))?') {
                [void]$codegenOptions.Add($matches[1])
                $catalog.CodegenDescriptions[$matches[1]] = if ($matches[2]) { $matches[2].Trim() } else { '' }
            }
        }

        $catalog.CodegenOptions = @($codegenOptions.ToArray() | Sort-Object -Unique)
    } elseif ($Part -eq 'TargetTriples') {
        $catalog.TargetTriples = @(Invoke-RustcText -Arguments @('--print', 'target-list') | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    } elseif ($Part -eq 'TargetCpus') {
        $targetCpus = New-Object System.Collections.Generic.List[string]
        foreach ($line in (Invoke-RustcText -Arguments @('--print', 'target-cpus'))) {
            if ($line -match '^\s{4}([A-Za-z0-9_\-+.]+)\b') {
                [void]$targetCpus.Add($matches[1])
            }
        }

        $catalog.TargetCpus = @($targetCpus.ToArray() | Sort-Object -Unique)
    }
}

function Get-RustcValueKindSuggestions {
    # RestOfWord is the typed text after the cursor, which a path echo keeps.
    param(
        [string]$ValueKind,
        [string]$CurrentToken,
        [string]$RestOfWord = ''
    )

    $catalog = Get-RustcCatalog
    $raw = if ($null -eq $CurrentToken) { '' } else { $CurrentToken }
    $clean = Remove-RustcOuterQuotes -Value $raw
    $results = New-Object System.Collections.Generic.List[System.Management.Automation.CompletionResult]

    # --crate-type, --emit and --remap-path-scope take comma-separated lists:
    # complete the segment after the last comma and keep the earlier segments.
    $listHead = ''
    $segment = $clean
    if ($ValueKind -in @('CrateType', 'EmitType', 'RemapPathScope')) {
        $lastComma = $clean.LastIndexOf(',')
        if ($lastComma -ge 0) {
            $listHead = $clean.Substring(0, $lastComma + 1)
            $segment = $clean.Substring($lastComma + 1)
        }
    }

    switch ($ValueKind) {
        'Edition' {
            foreach ($value in $catalog.Editions) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'Rust edition'))
                }
            }
        }
        'CrateType' {
            foreach ($value in $catalog.CrateTypes) {
                if ($value.StartsWith($segment, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $quoted = ConvertTo-RustcQuotedValue -Value ($listHead + $value) -OriginalToken $raw
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $quoted -ResultType 'ParameterValue' -ToolTip 'rustc crate type' -ListItemText $value))
                }
            }
        }
        'EmitType' {
            foreach ($value in $catalog.EmitTypes) {
                if ($value.StartsWith($segment, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $quoted = ConvertTo-RustcQuotedValue -Value ($listHead + $value) -OriginalToken $raw
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $quoted -ResultType 'ParameterValue' -ToolTip 'rustc emit type' -ListItemText $value))
                }
            }
            if ($clean -and ($results.Count -eq 0)) {
                [void]$results.Add((New-RustcCompletionResult -CompletionText $clean -ResultType 'ParameterValue' -ToolTip 'Custom --emit value'))
            }
        }
        'PrintInfo' {
            foreach ($value in $catalog.PrintInfos) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'rustc --print topic'))
                }
            }
        }
        'TargetTriple' {
            Initialize-RustcCatalogPart -Part 'TargetTriples'
            foreach ($value in $catalog.TargetTriples) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'Rust target triple'))
                }
            }
        }
        'LintName' {
            Initialize-RustcCatalogPart -Part 'Lints'
            foreach ($group in $catalog.LintGroups) {
                if ($group.Name.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $group.Name -ResultType 'ParameterValue' -ToolTip "lint group: $($group.SubLints)"))
                }
            }
            foreach ($value in $catalog.LintNames) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'rustc lint name'))
                }
            }
        }
        'ErrorFormat' {
            foreach ($value in @('human', 'json', 'short')) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'rustc --error-format'))
                }
            }
        }
        'ColorMode' {
            foreach ($value in @('auto', 'always', 'never')) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'rustc --color'))
                }
            }
        }
        'RemapPathScope' {
            foreach ($value in @('macro', 'diagnostics', 'debuginfo', 'coverage', 'object', 'all')) {
                if ($value.StartsWith($segment, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $quoted = ConvertTo-RustcQuotedValue -Value ($listHead + $value) -OriginalToken $raw
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $quoted -ResultType 'ParameterValue' -ToolTip 'rustc --remap-path-scope' -ListItemText $value))
                }
            }
        }
        'JsonConfig' {
            foreach ($value in @('artifacts', 'diagnostic-short', 'diagnostic-rendered-ansi', 'diagnostic-unicode', 'future-incompat')) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'rustc --json config'))
                }
            }
        }
        # Metasyntax such as <width> or <name> is menu text only: accepting it inserts a
        # typical value or an empty quoted argument to edit.
        'DiagnosticWidth' {
            if ([string]::IsNullOrEmpty($clean)) {
                [void]$results.Add((New-RustcCompletionResult -CompletionText '80' -ResultType 'ParameterValue' -ToolTip 'Output width in columns' -ListItemText '<width>'))
            }
        }
        'RemapPathPrefix' {
            if ([string]::IsNullOrEmpty($clean)) {
                [void]$results.Add((New-RustcCompletionResult -CompletionText "''" -ResultType 'ParameterValue' -ToolTip 'rustc --remap-path-prefix' -ListItemText '<from>=<to>'))
            }
        }
        'ExternSpec' {
            if ([string]::IsNullOrEmpty($clean)) {
                [void]$results.Add((New-RustcCompletionResult -CompletionText "''" -ResultType 'ParameterValue' -ToolTip 'rustc --extern NAME[=PATH]' -ListItemText '<name>=<path>'))
            }
        }
        'LintLevel' {
            foreach ($value in $catalog.LintLevels) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'Lint level'))
                }
            }
        }
        'CodegenOption' {
            if ($clean -match '^([^=]+)=(.*)$') {
                $optionName = $matches[1]
                $optionValuePrefix = $matches[2]
                # A quote opened after the '=' (target-feature="+a,+b) makes
                # PowerShell replace the whole word: keep name= bare and re-quote
                # the value so the quote is closed.
                $valueQuoteToken = ''
                if (-not (Get-RustcQuoteKind -Character $raw[0]) -and $optionValuePrefix -and (Get-RustcQuoteKind -Character $optionValuePrefix[0])) {
                    $valueQuoteToken = $optionValuePrefix
                    $optionValuePrefix = Remove-RustcOuterQuotes -Value $optionValuePrefix
                }

                foreach ($value in (Get-RustcCodegenValueSuggestions -OptionName $optionName -ValuePrefix $optionValuePrefix)) {
                    # A quoted token keeps its quote: list values carry commas.
                    $quoted = if ($valueQuoteToken) {
                        $optionName + '=' + (ConvertTo-RustcQuotedValue -Value $value.CompletionText.Substring($optionName.Length + 1) -OriginalToken $valueQuoteToken)
                    } else {
                        ConvertTo-RustcQuotedValue -Value $value.CompletionText -OriginalToken $raw
                    }
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $quoted -ResultType $value.ResultType -ToolTip $value.ToolTip -ListItemText $value.ListItemText))
                }
            } else {
                Initialize-RustcCatalogPart -Part 'Codegen'
                foreach ($value in $catalog.CodegenOptions) {
                    if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                        $toolTip = if ($catalog.CodegenDescriptions.ContainsKey($value) -and $catalog.CodegenDescriptions[$value]) { $catalog.CodegenDescriptions[$value] } else { 'rustc -C option' }
                        [void]$results.Add((New-RustcCompletionResult -CompletionText ($value + '=') -ResultType 'ParameterValue' -ToolTip $toolTip))
                    }
                }
            }
        }
        'LibrarySearchPath' {
            # -L [KIND=]PATH: the path after a typed KIND= is completed, and the prefix kept.
            $kindMatch = [regex]::Match($raw, '^(?:dependency|crate|native|framework|all)=')
            $kindPrefix = if ($kindMatch.Success) { $kindMatch.Value } else { '' }
            return @(
                Get-RustcPathCompletions -CurrentToken $raw.Substring($kindPrefix.Length) -RestOfWord $RestOfWord -DirectoriesOnly $true |
                    ForEach-Object {
                        New-RustcCompletionResult -CompletionText ($kindPrefix + $_.CompletionText) -ResultType $_.ResultType -ToolTip $_.ToolTip -ListItemText $_.ListItemText
                    }
            )
        }
        'OutputDir' { return Get-RustcPathCompletions -CurrentToken $raw -RestOfWord $RestOfWord -DirectoriesOnly $true }
        'OutputFile' { return Get-RustcPathCompletions -CurrentToken $raw -RestOfWord $RestOfWord }
        'InputFile' { return Get-RustcPathCompletions -CurrentToken $raw -RestOfWord $RestOfWord -RustSourceOnly $true }
        'ExplainCode' {
            foreach ($value in @('E0001', 'E0308', 'E0425', 'E0599')) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'rustc --explain code'))
                }
            }
        }
        'CfgSpec' {
            foreach ($entry in @(
                    @{ Text = 'feature=""'; List = 'feature="<name>"' }
                    @{ Text = 'test'; List = 'test' }
                    @{ Text = 'debug_assertions'; List = 'debug_assertions' }
                )) {
                if ($entry.Text.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $quoted = ConvertTo-RustcQuotedValue -Value $entry.Text -OriginalToken $raw
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $quoted -ResultType 'ParameterValue' -ToolTip 'cfg specification' -ListItemText $entry.List))
                }
            }
        }
        'CheckCfgSpec' {
            foreach ($entry in @(
                    @{ Text = 'cfg()'; List = 'cfg(<name>)' }
                    @{ Text = 'cfg(name, values("value"))'; List = 'cfg(<name>, values("<value>"))' }
                )) {
                if ($entry.Text.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $quoted = ConvertTo-RustcQuotedValue -Value $entry.Text -OriginalToken $raw
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $quoted -ResultType 'ParameterValue' -ToolTip 'check-cfg specification' -ListItemText $entry.List))
                }
            }
        }
        'LinkLibrary' {
            foreach ($value in @('static=', 'dylib=', 'framework=', 'static:+bundle=')) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'Native library specification' -ListItemText ($value + '<name>')))
                }
            }
        }
        'CrateName' {
            foreach ($value in @('my_crate')) {
                if ($value.StartsWith($clean, [System.StringComparison]::OrdinalIgnoreCase)) {
                    [void]$results.Add((New-RustcCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'Crate name'))
                }
            }
        }
    }

    @($results.ToArray())
}

function Get-RustcCodegenValueSet {
    param([string]$OptionName)

    if (-not (Test-Path -LiteralPath variable:script:RustcCodegenValueCache)) {
        $script:RustcCodegenValueCache = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
    }

    if ($script:RustcCodegenValueCache.ContainsKey($OptionName)) {
        return $script:RustcCodegenValueCache[$OptionName]
    }

    Initialize-RustcCatalogPart -Part 'Codegen'
    $catalog = Get-RustcCatalog
    $values = New-Object System.Collections.Generic.List[object]
    $listNames = New-Object System.Collections.Generic.List[object]

    # Only options `rustc -C help` listed are probed, so an unknown name or a
    # missing rustc never starts a process; either way the empty answer is cached.
    if ($catalog.CodegenDescriptions.ContainsKey($OptionName)) {
        $description = $catalog.CodegenDescriptions[$OptionName]
        if ($description -match '`rustc --print ([a-z0-9\-]+)`') {
            # code-model, relocation-model, target-cpu and target-feature point
            # at the --print topic that enumerates their values.
            $topic = $matches[1]
            $target = $values
            if ($topic -eq 'target-features') {
                $target = $listNames
                foreach ($value in $catalog.TargetFeatures) {
                    [void]$values.Add([pscustomobject]@{ Text = $value; ToolTip = 'Print the target features' })
                }
            }

            if ($topic -eq 'target-cpus') {
                Initialize-RustcCatalogPart -Part 'TargetCpus'
                foreach ($value in $catalog.TargetCpus) {
                    [void]$values.Add([pscustomobject]@{ Text = $value; ToolTip = '' })
                }
            } else {
                foreach ($line in (Invoke-RustcText -Arguments @('--print', $topic))) {
                    if ($line -match '^\s{2,}([A-Za-z0-9_.+\-]+)(?:\s+-\s+(.*))?$') {
                        $toolTip = if ($matches[2]) { $matches[2].Trim() } else { '' }
                        [void]$target.Add([pscustomobject]@{ Text = $matches[1]; ToolTip = $toolTip })
                    }
                }
            }
        } else {
            # rustc's own parse error for an invalid value names the accepted
            # values. With no input file nothing is compiled or written.
            $probe = Invoke-RustcProcess -Arguments @('-C', ($OptionName + '=?'))
            $pattern = 'for codegen option `' + [regex]::Escape($OptionName) + '` - (.+) was expected'
            foreach ($line in $probe.StdErr) {
                if ($line -notmatch $pattern) {
                    continue
                }

                # Values gated behind -Zunstable-options are not offered.
                $expected = $matches[1] -replace '\(with -Z[^)]*\).*$', ''
                $scalarPart = $expected
                $listPart = ''
                if ($expected -match '^(.*?)a list of enabled \(`\+` prefix\) and disabled \(`-` prefix\) [a-z ]+:(.*)$') {
                    $scalarPart = $matches[1]
                    $listPart = $matches[2]
                }

                $scalars = New-Object System.Collections.Generic.List[string]
                foreach ($match in [regex]::Matches($scalarPart, '\((\d+(?:,\s*\d+)*)\)')) {
                    foreach ($number in ($match.Groups[1].Value -split ',\s*')) {
                        [void]$scalars.Add($number)
                    }
                }

                foreach ($match in [regex]::Matches($scalarPart, '`([^`]+)`')) {
                    [void]$scalars.Add($match.Groups[1].Value)
                }

                if (($scalars.Count -eq 0) -and ($scalarPart -match '^one of:\s*(.+)$')) {
                    foreach ($word in ($matches[1].Trim() -split '\s+')) {
                        [void]$scalars.Add($word)
                    }
                }

                foreach ($value in $scalars) {
                    [void]$values.Add([pscustomobject]@{ Text = $value; ToolTip = '' })
                }

                foreach ($match in [regex]::Matches($listPart, '`([^`]+)`')) {
                    [void]$listNames.Add([pscustomobject]@{ Text = $match.Groups[1].Value; ToolTip = '' })
                }

                break
            }
        }
    }

    $entry = [pscustomobject]@{
        Values    = @($values.ToArray())
        ListNames = @($listNames.ToArray())
    }
    $script:RustcCodegenValueCache[$OptionName] = $entry
    $entry
}

function Get-RustcCodegenValueSuggestions {
    param(
        [string]$OptionName,
        [string]$ValuePrefix
    )

    $catalog = Get-RustcCatalog
    $results = New-Object System.Collections.Generic.List[System.Management.Automation.CompletionResult]
    $name = $OptionName.ToLowerInvariant()
    $defaultToolTip = "rustc -C $OptionName value"
    $candidates = New-Object System.Collections.Generic.List[object]
    $head = ''
    $segment = $ValuePrefix

    $live = Get-RustcCodegenValueSet -OptionName $name
    if (($live.Values.Count -gt 0) -or ($live.ListNames.Count -gt 0)) {
        # Signed lists (+feature,-feature) complete the segment after the last
        # comma and keep the earlier segments in the inserted text.
        $lastComma = $ValuePrefix.LastIndexOf(',')
        if (($live.ListNames.Count -gt 0) -and ($lastComma -ge 0)) {
            $head = $ValuePrefix.Substring(0, $lastComma + 1)
            $segment = $ValuePrefix.Substring($lastComma + 1)
        } else {
            foreach ($item in $live.Values) {
                [void]$candidates.Add($item)
            }
        }

        $signs = if ($segment.StartsWith('+') -or $segment.StartsWith('-')) { @($segment.Substring(0, 1)) } else { @('+', '-') }
        foreach ($sign in $signs) {
            foreach ($item in $live.ListNames) {
                [void]$candidates.Add([pscustomobject]@{ Text = $sign + $item.Text; ToolTip = $item.ToolTip })
            }
        }
    } else {
        # Static fallback for when rustc is absent or its message is not parseable.
        $values = switch ($name) {
            'opt-level' { $catalog.OptLevels }
            'debug-assertions' { $catalog.BoolValues }
            'embed-bitcode' { $catalog.BoolValues }
            'force-frame-pointers' { $catalog.BoolValues }
            'force-unwind-tables' { $catalog.BoolValues }
            'link-dead-code' { $catalog.BoolValues }
            'prefer-dynamic' { $catalog.BoolValues }
            'rpath' { $catalog.BoolValues }
            'save-temps' { $catalog.BoolValues }
            'target-cpu' { Initialize-RustcCatalogPart -Part 'TargetCpus'; $catalog.TargetCpus }
            'target-feature' { $catalog.TargetFeatures }
            'code-model' { $catalog.CodeModels }
            'lto' { $catalog.LtoModes }
            'panic' { $catalog.PanicModes }
            'strip' { $catalog.StripModes }
            'split-debuginfo' { $catalog.SplitDebuginfo }
            'symbol-mangling-version' { $catalog.SymbolMangling }
            default { @() }
        }

        foreach ($value in $values) {
            [void]$candidates.Add([pscustomobject]@{ Text = $value; ToolTip = '' })
        }
    }

    foreach ($item in $candidates) {
        if ($item.Text.StartsWith($segment, [System.StringComparison]::OrdinalIgnoreCase)) {
            $toolTip = if ($item.ToolTip) { $item.ToolTip } else { $defaultToolTip }
            [void]$results.Add((New-RustcCompletionResult -CompletionText ($OptionName + '=' + $head + $item.Text) -ResultType 'ParameterValue' -ToolTip $toolTip))
        }
    }

    # `name=<value>` is menu text only: accepting it keeps `name=` and the typed value to edit.
    if (($results.Count -eq 0) -and -not [string]::IsNullOrWhiteSpace($OptionName)) {
        [void]$results.Add((New-RustcCompletionResult -CompletionText ($OptionName + '=' + $ValuePrefix) -ResultType 'ParameterValue' -ToolTip 'Codegen option value placeholder' -ListItemText ($OptionName + '=<value>')))
    }

    @($results.ToArray())
}

function Get-RustcState {
    param([string[]]$TokensBeforeCurrent)

    $catalog = Get-RustcCatalog
    $pendingValueKind = $null
    $operandCount = 0

    foreach ($token in $TokensBeforeCurrent) {
        $clean = Remove-RustcOuterQuotes -Value $token
        if ([string]::IsNullOrWhiteSpace($clean)) {
            continue
        }

        if ($pendingValueKind) {
            $pendingValueKind = $null
            continue
        }

        if ($clean -match '^(--[A-Za-z0-9\-]+)=(.*)$') {
            continue
        }

        $lookup = $clean
        if ($catalog.AliasLookup.ContainsKey($lookup)) {
            $spec = $catalog.AliasLookup[$lookup]
            if ($spec.ValueKind) {
                $pendingValueKind = $spec.ValueKind
            }
            continue
        }

        if ($clean.StartsWith('-')) {
            continue
        }

        $operandCount++
    }

    [pscustomobject]@{
        PendingValueKind = $pendingValueKind
        OperandCount     = $operandCount
    }
}

function Get-RustcSwitchSuggestions {
    param([string]$CurrentToken)

    $catalog = Get-RustcCatalog
    $clean = Remove-RustcOuterQuotes -Value $CurrentToken
    $results = New-Object System.Collections.Generic.List[System.Management.Automation.CompletionResult]

    # Ordinal throughout: rustc's short flags are case-distinct in three pairs
    # (-L/-l, -O/-o, -V/-v). A case-insensitive match plus a case-insensitive
    # Sort-Object -Unique keeps only one spelling of each pair.
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($switch in $catalog.Switches) {
        foreach ($alias in $switch.Aliases) {
            if ($alias.StartsWith($clean, [System.StringComparison]::Ordinal) -and $seen.Add($alias)) {
                [void]$results.Add((New-RustcCompletionResult -CompletionText $alias -ResultType 'ParameterName' -ToolTip $switch.Description -ListItemText $alias))
            }
        }
    }

    @($results.ToArray() | Sort-Object -Property CompletionText -CaseSensitive)
}

Register-ArgumentCompleter -Native -CommandName @('rustc', 'rustc.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    # $cursorPosition is an offset into the whole input line, while
    # $commandAst.Extent.Text is command-relative.
    $relativeCursor = $cursorPosition - $commandAst.Extent.StartOffset
    $tokenState = Get-RustcTokenState -Line $commandAst.Extent.Text -CursorPosition $relativeCursor
    $currentToken = if ($null -eq $tokenState.CurrentToken) { $wordToComplete } else { $tokenState.CurrentToken }
    $tokensBeforeCurrent = @($tokenState.TokensBeforeCurrent)

    # PowerShell replaces the whole word under the cursor, so an echo of the typed word keeps
    # the text after the cursor too.
    $restOfWord = ''
    foreach ($element in $commandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -lt $element.Extent.EndOffset) {
            $restOfWord = $element.Extent.Text.Substring($cursorPosition - $element.Extent.StartOffset)
            break
        }
    }

    # A UNC path in either spelling, bare or as an '@' argument file, is never a switch or a
    # value name. Every slot keeps it as typed, the path slots and the others alike (--target
    # takes a target-spec file too), so PowerShell's own file completion never looks it up.
    if ((Remove-RustcOuterQuotes -Value $currentToken) -match '^@?[\\/]{2}') {
        $typedWord = $currentToken + $restOfWord
        return New-RustcCompletionResult -CompletionText $typedWord -ResultType 'ParameterValue' -ToolTip $typedWord -ListItemText $typedWord
    }

    # An unquoted comma splits the word for PowerShell, which then replaces only
    # the segment after the last comma. A -C signed list (target-feature=+a,+b)
    # or a --crate-type/--emit/--remap-path-scope list is completed whole and
    # trimmed back to that segment. A comma inside quotes, including a quote
    # opened after the '=' (--emit="asm,ll), does not split the word: PowerShell
    # replaces all of it, so it is completed whole below.
    $listKinds = @('CodegenOption', 'CrateType', 'EmitType', 'RemapPathScope')
    $listHead = ''
    $openQuote = ''
    for ($index = 0; $index -lt $currentToken.Length; $index++) {
        $quoteKind = Get-RustcQuoteKind -Character $currentToken[$index]
        if ($quoteKind) {
            if (-not $openQuote) {
                $openQuote = $quoteKind
            } elseif ($openQuote -eq $quoteKind) {
                $openQuote = ''
            }
        } elseif (($currentToken[$index] -eq ',') -and -not $openQuote) {
            $listHead = $currentToken.Substring(0, $index + 1)
        }
    }

    if ($listHead) {
        $listResults = $null
        $listState = Get-RustcState -TokensBeforeCurrent @($tokensBeforeCurrent | Select-Object -Skip 1)
        if ($listState.PendingValueKind -in $listKinds) {
            $listResults = @(Get-RustcValueKindSuggestions -ValueKind $listState.PendingValueKind -CurrentToken $currentToken)
        } elseif ($currentToken -match '^(--[A-Za-z0-9\-]+)=(.*)$') {
            $catalog = Get-RustcCatalog
            $optionName = $matches[1]
            $attachedValue = $matches[2]
            if ($catalog.AliasLookup.ContainsKey($optionName) -and $catalog.AliasLookup[$optionName].ValueKind -in $listKinds) {
                $listResults = @(
                    Get-RustcValueKindSuggestions -ValueKind $catalog.AliasLookup[$optionName].ValueKind -CurrentToken $attachedValue |
                        ForEach-Object {
                            New-RustcCompletionResult -CompletionText ($optionName + '=' + $_.CompletionText) -ResultType $_.ResultType -ToolTip $_.ToolTip
                        }
                )
            }
        }

        if ($null -ne $listResults) {
            return @(
                $listResults |
                    Where-Object { $_.CompletionText.Length -gt $listHead.Length -and $_.CompletionText.StartsWith($listHead, [System.StringComparison]::Ordinal) } |
                    ForEach-Object {
                        New-RustcCompletionResult -CompletionText $_.CompletionText.Substring($listHead.Length) -ResultType $_.ResultType -ToolTip $_.ToolTip
                    }
            )
        }
    }

    if ([string]::IsNullOrEmpty($wordToComplete) -and -not [string]::IsNullOrEmpty($currentToken)) {
        $tokensBeforeCurrent = @($tokensBeforeCurrent + $currentToken)
        $currentToken = ''
        $restOfWord = ''
    }
    $tokensBeforeCurrent = @($tokensBeforeCurrent | Select-Object -Skip 1)
    $state = Get-RustcState -TokensBeforeCurrent $tokensBeforeCurrent

    if ($state.PendingValueKind) {
        return Get-RustcValueKindSuggestions -ValueKind $state.PendingValueKind -CurrentToken $currentToken -RestOfWord $restOfWord
    }

    $cleanCurrent = Remove-RustcOuterQuotes -Value $currentToken
    if ($cleanCurrent -match '^(--[A-Za-z0-9\-]+)=(.*)$') {
        $catalog = Get-RustcCatalog
        $optionName = $matches[1]
        $attachedValue = $matches[2]
        if ($catalog.AliasLookup.ContainsKey($optionName)) {
            $spec = $catalog.AliasLookup[$optionName]
            if ($spec.ValueKind) {
                # Keep the "--opt=" prefix on every suggestion so accepting one
                # does not delete the option name.
                return @(
                    Get-RustcValueKindSuggestions -ValueKind $spec.ValueKind -CurrentToken $attachedValue -RestOfWord $restOfWord |
                        ForEach-Object {
                            New-RustcCompletionResult -CompletionText ($optionName + '=' + $_.CompletionText) -ResultType $_.ResultType -ToolTip $_.ToolTip -ListItemText $_.ListItemText
                        }
                )
            }
        }

        return @()
    }

    if ($cleanCurrent.StartsWith('-')) {
        return Get-RustcSwitchSuggestions -CurrentToken $currentToken
    }

    if ([string]::IsNullOrEmpty($cleanCurrent)) {
        # The INPUT operand is reachable from a bare TAB: offer the switches and
        # the .rs sources rustc actually compiles.
        return @(
            @(Get-RustcSwitchSuggestions -CurrentToken $currentToken) +
            @(Get-RustcPathCompletions -CurrentToken $currentToken -RestOfWord $restOfWord -RustSourceOnly $true)
        )
    }

    Get-RustcPathCompletions -CurrentToken $currentToken -RestOfWord $restOfWord -RustSourceOnly $true
}
