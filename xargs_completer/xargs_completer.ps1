# xargs tab completion for PowerShell
# Registers a native PowerShell argument completer for xargs.exe using the option surface
# of the xargs that resolves on PATH (its --help, cached) and lightweight value-aware completion.

Set-StrictMode -Version 2.0

function New-XargsCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType,
        [string]$ToolTip,
        [string]$ListItemText
    )

    if ([string]::IsNullOrWhiteSpace($ListItemText)) {
        $ListItemText = $CompletionText
    }

    if ([string]::IsNullOrWhiteSpace($ToolTip)) {
        $ToolTip = $CompletionText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $ListItemText,
        $ResultType,
        $ToolTip
    )
}

function Get-XargsStaticOptionTable {
    # GNU findutils surface; also the value-kind source for options the live help lists.
    @(
        [pscustomobject]@{ Token = '-0'; LongToken = '--null'; Description = 'Items are separated by a null, not whitespace'; ValueKind = 'NoValue' },
        [pscustomobject]@{ Token = '-a'; LongToken = '--arg-file'; Description = 'Read arguments from FILE, not standard input'; ValueKind = 'FilePath' },
        [pscustomobject]@{ Token = '-d'; LongToken = '--delimiter'; Description = 'Items in input stream are separated by CHARACTER'; ValueKind = 'Delimiter' },
        [pscustomobject]@{ Token = '-E'; LongToken = ''; Description = 'Set logical EOF string'; ValueKind = 'EofString' },
        [pscustomobject]@{ Token = '-e'; LongToken = '--eof'; Description = 'Equivalent to -E END if END is specified'; ValueKind = 'EofString' },
        [pscustomobject]@{ Token = '-I'; LongToken = ''; Description = 'Same as --replace=R'; ValueKind = 'ReplaceText' },
        [pscustomobject]@{ Token = '-i'; LongToken = '--replace'; Description = 'Replace R in INITIAL-ARGS with names read from standard input (R only in the attached form -iR / --replace=R; otherwise {})'; ValueKind = 'ReplaceTextAttached' },
        [pscustomobject]@{ Token = '-L'; LongToken = '--max-lines'; Description = 'Use at most MAX-LINES non-blank input lines per command line'; ValueKind = 'Integer' },
        [pscustomobject]@{ Token = '-l'; LongToken = ''; Description = 'Similar to -L but defaults to at most one non-blank input line'; ValueKind = 'OptionalInteger' },
        [pscustomobject]@{ Token = '-n'; LongToken = '--max-args'; Description = 'Use at most MAX-ARGS arguments per command line'; ValueKind = 'Integer' },
        [pscustomobject]@{ Token = '-o'; LongToken = '--open-tty'; Description = 'Reopen stdin as /dev/tty in the child process'; ValueKind = 'NoValue' },
        [pscustomobject]@{ Token = '-P'; LongToken = '--max-procs'; Description = 'Run at most MAX-PROCS processes at a time'; ValueKind = 'Integer' },
        [pscustomobject]@{ Token = '-p'; LongToken = '--interactive'; Description = 'Prompt before running commands'; ValueKind = 'NoValue' },
        [pscustomobject]@{ Token = ''; LongToken = '--process-slot-var'; Description = 'Set environment variable VAR in child processes'; ValueKind = 'VarName' },
        [pscustomobject]@{ Token = '-r'; LongToken = '--no-run-if-empty'; Description = 'If there are no arguments, then do not run COMMAND'; ValueKind = 'NoValue' },
        [pscustomobject]@{ Token = '-s'; LongToken = '--max-chars'; Description = 'Limit length of command line to MAX-CHARS'; ValueKind = 'Integer' },
        [pscustomobject]@{ Token = ''; LongToken = '--show-limits'; Description = 'Show limits on command-line length'; ValueKind = 'NoValue' },
        [pscustomobject]@{ Token = '-t'; LongToken = '--verbose'; Description = 'Print commands before executing them'; ValueKind = 'NoValue' },
        [pscustomobject]@{ Token = '-x'; LongToken = '--exit'; Description = 'Exit if the size (see -s) is exceeded'; ValueKind = 'NoValue' },
        [pscustomobject]@{ Token = ''; LongToken = '--help'; Description = 'Display help and exit'; ValueKind = 'NoValue' },
        [pscustomobject]@{ Token = ''; LongToken = '--version'; Description = 'Output version information and exit'; ValueKind = 'NoValue' }
    )
}

function Get-XargsHelpText {
    param([string]$CommandPath)

    try {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $CommandPath
        [void]$startInfo.ArgumentList.Add('--help')
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8

        $process = [System.Diagnostics.Process]::Start($startInfo)
        try {
            $process.StandardInput.Close()
            $outputTask = $process.StandardOutput.ReadToEndAsync()
            [void]$process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit(5000)) {
                try { $process.Kill($true) } catch { Write-Debug -Message $_.Exception.Message }
                return ''
            }

            if ($outputTask.Wait(1000)) {
                return ($outputTask.Result -replace '\e\[[0-9;?]*[ -/]*[@-~]', '')
            }
        } finally {
            $process.Dispose()
        }
    } catch {
        Write-Debug -Message "xargs --help probe failed: $($_.Exception.Message)"
    }

    ''
}

function ConvertFrom-XargsHelpText {
    param([string]$HelpText)

    $staticTable = @(Get-XargsStaticOptionTable)
    $specs = New-Object System.Collections.Generic.List[object]
    foreach ($line in $HelpText -split '\r?\n') {
        # Option rows start within a few columns; wrapped description lines are indented much deeper.
        if ($line -notmatch '^ {1,8}(?<spec>-\S.*?)(?: {2,}(?<desc>\S.*))?$') {
            continue
        }

        $description = $matches['desc']
        if ($matches['spec'] -notmatch '^(?:(?<short>-[A-Za-z0-9])(?=[,\s\[]|$))?,?\s*(?<long>--[A-Za-z0-9][A-Za-z0-9-]*)?(?<arg>.*)$') {
            continue
        }

        $short = $matches['short']
        $long = $matches['long']
        $argument = $matches['arg'].Trim()
        if (-not $short -and -not $long) {
            continue
        }

        $known = $null
        foreach ($option in $staticTable) {
            if (($long -and [string]::Equals($option.LongToken, $long, [System.StringComparison]::Ordinal)) -or ($short -and [string]::Equals($option.Token, $short, [System.StringComparison]::Ordinal))) {
                $known = $option
                break
            }
        }

        if ($known) {
            $valueKind = $known.ValueKind
            $description = $known.Description
        } elseif ($argument -and -not $argument.StartsWith('[')) {
            $valueKind = 'Value'
        } else {
            $valueKind = 'NoValue'
        }

        [void]$specs.Add([pscustomobject]@{
                Token       = if ($short) { $short } else { '' }
                LongToken   = if ($long) { $long } else { '' }
                Description = $description
                ValueKind   = $valueKind
                Placeholder = if ($argument) { '<' + ($argument -replace '[\[\]<>=]', '').ToLowerInvariant() + '>' } else { '' }
            })
    }

    @($specs.ToArray())
}

function Test-XargsLocalPathEntry {
    # True for a fully qualified directory on a local drive. Decided from the text and the
    # local drive table, so a UNC path in either spelling (\\ or //) or a mapped network
    # drive is ruled out before anything could reach its server.
    param([string]$Directory)

    if ([string]::IsNullOrWhiteSpace($Directory) -or $Directory -match '^[\\/]{2}' -or
        -not [System.IO.Path]::IsPathFullyQualified($Directory)) {
        return $false
    }

    [System.IO.DriveInfo]::new([System.IO.Path]::GetPathRoot($Directory)).DriveType -ne [System.IO.DriveType]::Network
}

function Get-XargsLocalPathDirectories {
    # The PATH directories that are local and exist; a network entry is never tested.
    @($env:PATH -split [System.IO.Path]::PathSeparator | Where-Object { (Test-XargsLocalPathEntry -Directory $_) -and [System.IO.Directory]::Exists($_) })
}

function Test-XargsApplicationFile {
    # True for a file PowerShell would run as an Application: a PATHEXT extension on Windows,
    # the executable bit elsewhere.
    param([string]$File, [System.Collections.Generic.HashSet[string]]$Extensions)

    if ($IsWindows) {
        return $Extensions.Contains([System.IO.Path]::GetExtension($File))
    }

    $execute = [System.IO.UnixFileMode]::UserExecute -bor [System.IO.UnixFileMode]::GroupExecute -bor [System.IO.UnixFileMode]::OtherExecute
    ([System.IO.File]::GetUnixFileMode($File) -band $execute) -ne 0
}

function Get-XargsApplicationName {
    # The name PowerShell runs a PATH application by: without its extension on Windows, the
    # whole file name elsewhere.
    param([string]$File)

    if ($IsWindows) { [System.IO.Path]::GetFileNameWithoutExtension($File) } else { [System.IO.Path]::GetFileName($File) }
}

function Test-XargsNetworkWord {
    # True when the typed word names a UNC path in either spelling. Nothing local is offered
    # for it, and the engine's file completion must not retry it.
    param([string]$Text)

    $value = ConvertFrom-XargsTypedWord -Value $Text
    -not [string]::IsNullOrEmpty($value) -and [System.IO.Path]::GetPathRoot($value) -match '^[\\/]{2}'
}

function Test-XargsLocalDirectory {
    # True only for a FileSystem location on a local drive. A typed path is resolved as text,
    # so a UNC path, a mapped network drive, an unknown drive or a non-FileSystem provider is
    # ruled out before any provider call could reach it.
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

    $provider.Name -eq 'FileSystem' -and (Test-XargsLocalPathEntry -Directory $resolved)
}

function Get-XargsOptionSpecs {
    # The option table follows the xargs that resolves on PATH (uutils and GNU findutils differ).
    $cache = Get-Variable -Name 'XargsOptionSpecCache' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.Path -eq $env:PATH) {
        if (-not $cache.Value.Source -or [System.IO.File]::GetLastWriteTimeUtc($cache.Value.Source) -eq $cache.Value.WriteTime) {
            return $cache.Value.Specs
        }
    }

    # A PATH scan in PATHEXT order for exactly xargs plus an extension (never xargs.preview.exe),
    # or for an executable file named xargs off Windows; Get-Command spends seconds searching
    # modules when xargs is absent.
    $source = $null
    $extensions = if ($IsWindows) { @($env:PATHEXT -split ';' | Where-Object { $_ }) } else { @('') }
    foreach ($directory in Get-XargsLocalPathDirectories) {
        foreach ($extension in $extensions) {
            $candidate = [System.IO.Path]::Combine($directory, 'xargs' + $extension)
            if ([System.IO.File]::Exists($candidate) -and ($IsWindows -or (Test-XargsApplicationFile -File $candidate))) {
                $source = $candidate
                break
            }
        }

        if ($source) {
            break
        }
    }

    $writeTime = [datetime]::MinValue
    $specs = @()
    if ($source) {
        $writeTime = [System.IO.File]::GetLastWriteTimeUtc($source)
        # Only a native executable is started for help; a script or other file type that
        # resolves first keeps the static catalog.
        if (-not $IsWindows -or [System.IO.Path]::GetExtension($source) -in @('.exe', '.com')) {
            $specs = @(ConvertFrom-XargsHelpText -HelpText (Get-XargsHelpText -CommandPath $source))
        }
    }

    if ($specs.Count -eq 0) {
        $specs = @(Get-XargsStaticOptionTable)
    }

    Set-Variable -Name 'XargsOptionSpecCache' -Value @{ Path = $env:PATH; Source = $source; WriteTime = $writeTime; Specs = $specs } -Scope Script
    $specs
}

function Get-XargsOptionSpecByToken {
    param([string]$Token)

    $cleanToken = if ([string]::IsNullOrWhiteSpace($Token)) { '' } else { $Token.Trim() }
    if ([string]::IsNullOrWhiteSpace($cleanToken)) {
        return $null
    }

    # Ordinal: -P/-p, -L/-l, -I/-i and -E/-e are distinct options.
    foreach ($option in Get-XargsOptionSpecs) {
        if ([string]::Equals($option.Token, $cleanToken, [System.StringComparison]::Ordinal) -or [string]::Equals($option.LongToken, $cleanToken, [System.StringComparison]::Ordinal)) {
            return $option
        }
    }

    $null
}

function Get-XargsOptionSuggestions {
    param(
        [string]$CurrentToken,
        [string]$Prefix = ''
    )

    $results = New-Object System.Collections.Generic.List[object]
    $typed = if ($null -eq $CurrentToken) { '' } else { $CurrentToken }
    if ([string]::IsNullOrWhiteSpace($Prefix)) {
        $Prefix = ''
    }

    foreach ($option in Get-XargsOptionSpecs) {
        $matchingText = if ($typed.StartsWith('--')) { $option.LongToken } else { $option.Token }
        if ([string]::IsNullOrWhiteSpace($matchingText)) {
            continue
        }

        if ($matchingText -clike ([System.Management.Automation.WildcardPattern]::Escape($typed) + '*')) {
            $completionText = if ($Prefix) { $Prefix + $matchingText } else { $matchingText }
            [void]$results.Add((New-XargsCompletionResult -CompletionText $completionText -ResultType 'ParameterName' -ToolTip $option.Description -ListItemText $matchingText))
        }
    }

    @($results.ToArray())
}

function ConvertFrom-XargsTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes.
    # $null when the quoted part does not make up the whole word ('sp'ace).
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]') {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    if ($tokens[0].Extent.EndOffset -ne $Value.Length) {
        return $null
    }

    $tokens[0].Value
}

function ConvertTo-XargsQuotedValue {
    # Renders a value as one PowerShell argument: bare when safe and no quote was typed,
    # otherwise in the quote the user typed (single by default). PowerShell reads ' and
    # U+2018-U+201B as single quotes and " and U+201C-U+201E as double quotes.
    param(
        [string]$Value,
        [string]$QuoteChar = ''
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

    if (-not $QuoteChar) {
        if ($Value -notmatch '[\s{}();,|&<>''"`$@#\u2018-\u201E]') {
            return $Value
        }

        $QuoteChar = "'"
    }

    if ($QuoteChar -match '^[''\u2018-\u201B]$') {
        return $QuoteChar + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $QuoteChar
    }

    $QuoteChar + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $QuoteChar
}

function Get-XargsCurrentWord {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # PowerShell re-quotes a quoted word it hands over; the parser keeps an unterminated
    # quoted word as one element, so the word is read from there. Text is the element up to
    # the cursor, which candidates are matched against; Whole is the full element, which is
    # the span PowerShell replaces, text after the cursor included.
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return [pscustomobject]@{
                Text  = $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
                Whole = $extent.Text
            }
        }
    }

    [pscustomobject]@{ Text = ''; Whole = '' }
}

function Get-XargsPathCompletions {
    param(
        [string]$CurrentValue,
        [string]$Prefix = '',
        [string]$WholeElement = ''
    )

    $results = New-Object System.Collections.Generic.List[object]
    $cleanValue = ConvertFrom-XargsTypedWord -Value $CurrentValue
    if ($null -eq $cleanValue) {
        return @()
    }

    $quoteChar = if ($CurrentValue -match '^[''"\u2018-\u201E]') { $CurrentValue.Substring(0, 1) } else { '' }

    # The typed directory part (.\, ./, ..\ included) is kept exactly as typed.
    $directory = ''
    $leaf = ''
    if (-not [string]::IsNullOrWhiteSpace($cleanValue) -and $cleanValue -match '(?s)^(?<dir>.*[\\/]|[A-Za-z]:)?(?<leaf>[^\\/]*)$') {
        $directory = [string]$matches['dir']
        $leaf = $matches['leaf']
    }

    $parent = if ($directory) { $directory } else { '.' }

    # Only a local file system directory is tested and enumerated. A typed nonlocal parent
    # gets the typed element back unchanged, so PowerShell's own file completion does not
    # retry it either.
    if (-not (Test-XargsLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($WholeElement)) {
            return @()
        }

        return @(New-XargsCompletionResult -CompletionText $WholeElement -ResultType 'ParameterValue' -ToolTip $WholeElement -ListItemText $WholeElement)
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $pattern = [System.Management.Automation.WildcardPattern]::Escape($leaf) + '*'
    foreach ($item in @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore | Where-Object { $_.Name -like $pattern })) {
        $completionText = if ($cleanValue) { $directory + $item.Name } else { $item.FullName }

        if ($item.PSIsContainer -and -not $completionText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $completionText += [System.IO.Path]::DirectorySeparatorChar
        }

        # A bare word starting with a dash parses as a parameter; prefix .\ as PowerShell does.
        if (-not $directory -and -not $quoteChar -and -not $Prefix -and $completionText -match '^[-\u2013-\u2015]') {
            $completionText = '.' + [System.IO.Path]::DirectorySeparatorChar + $completionText
        }

        $completionText = $Prefix + (ConvertTo-XargsQuotedValue -Value $completionText -QuoteChar $quoteChar)
        [void]$results.Add((New-XargsCompletionResult -CompletionText $completionText -ResultType 'ParameterValue' -ToolTip $item.FullName -ListItemText $item.Name))
    }

    @($results.ToArray())
}

function Get-XargsValueSuggestions {
    param(
        [pscustomobject]$OptionSpec,
        [string]$CurrentValue,
        [string]$Prefix = '',
        [string]$WholeElement = ''
    )

    if ($null -eq $OptionSpec) {
        return @()
    }

    $typed = if ($null -eq $CurrentValue) { '' } else { $CurrentValue }
    $toolTip = if ([string]::IsNullOrWhiteSpace($OptionSpec.Description)) { $OptionSpec.Token } else { $OptionSpec.Description }

    if ($OptionSpec.ValueKind -eq 'FilePath') {
        $results = @(Get-XargsPathCompletions -CurrentValue $typed -Prefix $Prefix -WholeElement $WholeElement)
        if ($results.Count -gt 0) {
            return $results
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($typed)) {
        return @()
    }

    # The <placeholder> is menu text only; accepting it inserts an editable example that is
    # one valid argument, or nothing when no example fits.
    $hint = switch ($OptionSpec.ValueKind) {
        'Delimiter' { @{ List = '<delimiter>'; Text = "'\n'" } }
        'Integer' { @{ List = '<max>'; Text = '1' } }
        'OptionalInteger' { @{ List = '<max-lines>'; Text = '1' } }
        'ReplaceText' { @{ List = '<R>'; Text = "'{}'" } }
        'ReplaceTextAttached' { @{ List = '<R>'; Text = "'{}'" } }
        'EofString' { @{ List = '<eof-string>'; Text = 'END' } }
        'VarName' { @{ List = '<var>'; Text = 'SLOT' } }
        'Value' { @{ List = $OptionSpec.Placeholder; Text = "''" } }
        default { $null }
    }

    if ($null -eq $hint -or [string]::IsNullOrEmpty($hint.List)) {
        return @()
    }

    @(New-XargsCompletionResult -CompletionText ($Prefix + $hint.Text) -ResultType 'ParameterValue' -ToolTip $toolTip -ListItemText $hint.List)
}

function Get-XargsCommandNames {
    $cache = Get-Variable -Name 'XargsCommandCache' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.Path -eq $env:PATH) {
        return $cache.Value.Names
    }

    # The applications PowerShell would find on PATH (files with a PATHEXT extension on
    # Windows, executable files elsewhere), read from local PATH directories only.
    $extensions = [System.Collections.Generic.HashSet[string]]::new([string[]]@($env:PATHEXT -split ';' | Where-Object { $_ }), [System.StringComparer]::OrdinalIgnoreCase)
    $names = @(
        foreach ($directory in Get-XargsLocalPathDirectories) {
            try {
                foreach ($file in [System.IO.Directory]::EnumerateFiles($directory)) {
                    if (Test-XargsApplicationFile -File $file -Extensions $extensions) {
                        Get-XargsApplicationName -File $file
                    }
                }
            } catch {
                Write-Debug -Message "xargs PATH scan skipped ${directory}: $($_.Exception.Message)"
            }
        }
    )
    $names = @($names | Where-Object { $_ -and $_ -ne 'xargs' } | Sort-Object -Unique)
    Set-Variable -Name 'XargsCommandCache' -Value @{ Path = $env:PATH; Names = $names } -Scope Script
    $names
}

function Get-XargsCommandSuggestions {
    param([string]$CurrentValue)

    $typed = ConvertFrom-XargsTypedWord -Value $CurrentValue
    if ($null -eq $typed) {
        return @()
    }

    $quoteChar = if ($CurrentValue -match '^[''"\u2018-\u201E]') { $CurrentValue.Substring(0, 1) } else { '' }

    # Each name is inserted as one literal argument; the raw name stays the menu text.
    @(
        foreach ($name in Get-XargsCommandNames) {
            if ($name.StartsWith($typed, [System.StringComparison]::OrdinalIgnoreCase)) {
                New-XargsCompletionResult -CompletionText (ConvertTo-XargsQuotedValue -Value $name -QuoteChar $quoteChar) -ResultType 'Command' -ToolTip 'Command to execute' -ListItemText $name
            }
        }
    )
}

function Get-XargsOperandState {
    # Where the word being completed sits: 'Options' while xargs still reads its own options,
    # 'Command' when the next word is the child command (after a committed --), and
    # 'ChildArguments' once the child command is settled; from there the text is the child's.
    param([string[]]$TokensBeforeCurrent)

    $skipNext = $false
    $terminated = $false
    foreach ($token in @($TokensBeforeCurrent)) {
        if ($terminated) {
            return 'ChildArguments'
        }

        if ($skipNext) {
            $skipNext = $false
            continue
        }

        if ($token -ceq '--') {
            $terminated = $true
            continue
        }

        if ($token -match '^--[A-Za-z0-9-]+=') {
            continue
        }

        # -i/--replace only take R attached, so the token after them is the COMMAND.
        if ($token -match '^--[A-Za-z0-9-]+$') {
            $spec = Get-XargsOptionSpecByToken -Token $token
            if ($spec -and $spec.ValueKind -notin @('NoValue', 'OptionalInteger', 'ReplaceTextAttached')) {
                $skipNext = $true
            }
            continue
        }

        if ($token -match '^-[A-Za-z0-9]') {
            $spec = Get-XargsOptionSpecByToken -Token $token.Substring(0, 2)
            if ($spec -and $token.Length -eq 2 -and $spec.ValueKind -notin @('NoValue', 'OptionalInteger', 'ReplaceTextAttached')) {
                $skipNext = $true
            }
            continue
        }

        return 'ChildArguments'
    }

    if ($terminated) {
        return 'Command'
    }

    'Options'
}

function Get-XargsCompletionContext {
    param(
        [string]$CurrentToken,
        [string[]]$TokensBeforeCurrent
    )

    $currentValue = $CurrentToken
    if ($currentValue -match '^(?<option>--[A-Za-z0-9][A-Za-z0-9\-]*)=(?<value>.*)$') {
        $optionSpec = Get-XargsOptionSpecByToken -Token $matches['option']
        if ($optionSpec -and $optionSpec.ValueKind -ne 'NoValue') {
            return [pscustomobject]@{
                OptionSpec = $optionSpec
                ValueText  = $matches['value']
                Prefix     = $matches['option'] + '='
            }
        }
    }

    if ($TokensBeforeCurrent.Count -gt 0) {
        $lastToken = $TokensBeforeCurrent[-1]
        $optionSpec = Get-XargsOptionSpecByToken -Token $lastToken
        if ($optionSpec -and $optionSpec.ValueKind -notin @('NoValue', 'ReplaceTextAttached')) {
            return [pscustomobject]@{
                OptionSpec = $optionSpec
                ValueText  = $currentValue
                Prefix     = ''
            }
        }
    }

    $null
}

Register-ArgumentCompleter -Native -CommandName 'xargs', 'xargs.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    # Settled words are read by their decoded value, so a quoted '--' or '-n' is the same word
    # xargs receives.
    $tokensBeforeCurrent = @()
    foreach ($element in $commandAst.CommandElements | Select-Object -Skip 1) {
        if ($element.Extent.EndOffset -lt $cursorPosition) {
            $tokensBeforeCurrent += if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        }
    }

    # Options and the terminator are consumed first: once the child command is settled the
    # rest of the line is its own, and after -- the next word is the child command even when
    # it starts with a dash.
    $currentWord = Get-XargsCurrentWord -CommandAst $commandAst -CursorPosition $cursorPosition
    $context = Get-XargsCompletionContext -CurrentToken $currentWord.Text -TokensBeforeCurrent $tokensBeforeCurrent
    $operandState = Get-XargsOperandState -TokensBeforeCurrent $tokensBeforeCurrent

    # A typed UNC word outside a file option (which echoes it) gets a handled no-result, so
    # the engine's file completion does not retry the host.
    $echoesPath = $operandState -eq 'Options' -and $context -and $context.OptionSpec.ValueKind -eq 'FilePath'
    if (-not $echoesPath -and (Test-XargsNetworkWord -Text $currentWord.Text)) {
        return $null
    }

    switch ($operandState) {
        'ChildArguments' {
            return @()
        }
        'Command' {
            return Get-XargsCommandSuggestions -CurrentValue $currentWord.Text
        }
    }

    if ($context) {
        return Get-XargsValueSuggestions -OptionSpec $context.OptionSpec -CurrentValue $context.ValueText -Prefix $context.Prefix -WholeElement $currentWord.Whole
    }

    if ($currentWord.Text.StartsWith('-')) {
        return Get-XargsOptionSuggestions -CurrentToken $currentWord.Text
    }

    Get-XargsCommandSuggestions -CurrentValue $currentWord.Text
}
