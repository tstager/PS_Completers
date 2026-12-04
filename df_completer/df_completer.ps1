# df tab completion for PowerShell
# Static option completion for df.exe and df.

Set-StrictMode -Version 2.0

function Get-DfCompletionOptions {
    $cache = Get-Variable -Name 'DfCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-a', '--all', '-B', '--block-size', '--total', '-h', '--human-readable', '-H', '--si', '-i', '--inodes', '-k', '-l', '--local', '--no-sync', '--output', '-P', '--portability', '--sync', '-t', '--type', '-T', '--print-type', '-w', '-x', '--exclude-type', '-V', '--version', '--help')
    $commandCandidates = @('df.exe', 'df')
    foreach ($candidate in $commandCandidates) {
        $command = Get-Command -Name $candidate -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if ($null -eq $command) {
            continue
        }

        try {
            $helpOutput = $null | & $command.Source --help 2>&1 | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' } | Out-String
        } catch {
            continue
        }

        if ([string]::IsNullOrWhiteSpace($helpOutput)) {
            continue
        }

        $options = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $descriptions = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        foreach ($line in ([regex]::Split($helpOutput, '\r?\n'))) {
            foreach ($match in [regex]::Matches($line, '(?<!\S)(--?[A-Za-z0-9][A-Za-z0-9-]*)(?=(\s|,|=|\[|$))')) {
                $rawOption = $match.Groups[1].Value
                $normalized = $rawOption.Trim()
                if ($normalized.StartsWith('--')) {
                    $normalized = $normalized -replace '\[.*$', ''
                    $normalized = $normalized -replace '=.*$', ''
                }
                if ($normalized -match '^-{1,2}[A-Za-z0-9][A-Za-z0-9-]*$') {
                    [void]$options.Add($normalized)
                if (-not $descriptions.ContainsKey($normalized)) {
                    $description = ($line -replace '^\s*(?:-{1,2}[A-Za-z0-9][A-Za-z0-9-]*(?:[=\[]\S*)?[,\s]+)+', '').Trim()
                    if ($description -and $description -ne $line.Trim()) {
                        $descriptions[$normalized] = $description
                    }
                }
                }
            }
        }

        if ($options.Count -gt 0) {
            Set-Variable -Name 'DfCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'DfCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'DfCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'DfCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'DfCompletionOptions' -Scope Script).Value
}


function New-DfCompletionResult {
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

function ConvertFrom-DfTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) or holding a
    # backtick is read by the PowerShell tokenizer, which drops the quotes and undoes the
    # escapes, so `\\host\share reads as the UNC path PowerShell passes on.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]|`') {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    if ($tokens[0] -isnot [System.Management.Automation.Language.StringToken]) {
        return $Value
    }

    $tokens[0].Value
}

function ConvertTo-DfQuotedValue {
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
        if ($Value -notmatch '[\s{}();,|&<>''"`$@#\u2018-\u201E]' -and $Value -notmatch '^[-\u2013-\u2015]') {
            return $Value
        }

        $QuoteChar = "'"
    }

    if ($QuoteChar -match '^[''\u2018-\u201B]$') {
        return $QuoteChar + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $QuoteChar
    }

    $QuoteChar + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $QuoteChar
}

function Get-DfCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The parser keeps an unterminated quoted word as one element running to the cursor.
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Get-DfCurrentTokenTail {
    # The part of the word under the cursor that lies right of it. PowerShell replaces the whole
    # word with a completion, so an echo that leaves the line unchanged ends with this text.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring($CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Test-DfLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a
    # UNC path in either spelling (\\ or //), a mapped network drive, an unknown drive or a
    # non-FileSystem provider is ruled out before any provider call could reach it.
    param([string]$Path)

    # Two leading separators make a UNC path on Windows only; elsewhere //usr is the path /usr.
    if ($IsWindows -and $Path -match '^[\\/]{2}') {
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

    if ($provider.Name -ne 'FileSystem' -or ($IsWindows -and $resolved -match '^[\\/]{2}')) {
        return $false
    }

    $root = [System.IO.Path]::GetPathRoot($resolved)
    if ([string]::IsNullOrEmpty($root)) {
        return $false
    }

    [System.IO.DriveInfo]::new($root).DriveType -ne [System.IO.DriveType]::Network
}

function Get-DfPathCompletions {
    # $Tail is the part of the word right of the cursor, kept in the echo of a nonlocal word.
    param(
        [string]$InputPath,
        [string]$Tail = ''
    )

    $cleanInput = ConvertFrom-DfTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # Keep the typed directory text (.\, ./, C:, ..\x/) exactly and complete only the leaf.
    if ($cleanInput -notmatch '^(?<dir>(?:[A-Za-z]:)?(?:.*[\\/])?)(?<leaf>[^\\/]*)$') {
        return @()
    }

    $dirText = $Matches['dir']
    $leaf = $Matches['leaf']
    $parent = if ($dirText) { $dirText } else { '.' }
    $separator = if ($dirText -match '[\\/](?=[^\\/]*$)') { $Matches[0] } else { [string][System.IO.Path]::DirectorySeparatorChar }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-DfLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        # PowerShell replaces the whole word, so the echo keeps the text right of the cursor.
        $echo = $InputPath + $Tail
        return New-DfCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip $echo
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $dirText + $item.Name
        if (-not $dirText -and $item.Name -match '^[-\u2013-\u2015]') {
            # A bare word starting with a dash is parsed as a parameter: anchor it like PowerShell does.
            $pathText = '.' + $separator + $item.Name
        }

        if ($item.PSIsContainer) {
            $pathText += $separator
        }

        $quotedPath = ConvertTo-DfQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-DfCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-DfCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-DfCommandState {
    # Settled state from the elements strictly left of the active word: the predecessor,
    # and whether a '--' that is not a pending option's value has ended the options.
    # Each element is read by the value df receives: a constant string (either quote
    # style, backtick escapes) is decoded; anything that would need evaluating keeps its source text.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $separateValueOptions = @('-B', '--block-size', '-t', '--type', '-x', '--exclude-type')
    $previous = $null
    $pendingValue = $false
    $endOfOptions = $false
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        $previous = $text
        if ($pendingValue) {
            $pendingValue = $false
        } elseif (-not $endOfOptions) {
            if ($text -eq '--') {
                $endOfOptions = $true
            } else {
                $pendingValue = $separateValueOptions -ccontains $text
            }
        }
    }

    [pscustomobject]@{
        Previous     = $previous
        EndOfOptions = $endOfOptions
    }
}

function Get-DfOptionValueCompletions {
    param(
        [AllowNull()][string]$Previous,
        [string]$CurrentWord,
        [string]$WordToComplete
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    # '=' separates an attached value only for long options; in '-B=M' it is part of the value.
    if ($CurrentWord -match '^(?<option>--[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    } elseif ($CurrentWord -cmatch '^(?<option>-[Btx])(?<value>.+)$') {
        # df's help documents the attached short spelling ('-BM').
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option
    } elseif (-not $CurrentWord.StartsWith('-')) {
        $option = $Previous

        # --output[=FIELD_LIST] takes its argument only attached; a separate word is an operand.
        if ($option -ceq '--output') {
            $option = $null
        }
    }

    if ([string]::IsNullOrEmpty($option)) {
        return @()
    }

    # FIELD_LIST is comma-separated: complete the segment after the last comma, keep the
    # earlier fields and skip the ones already listed (df rejects a repeated field).
    $head = ''
    $listed = @()
    if ($option -ceq '--output') {
        $commaIndex = $prefix.LastIndexOf(',')
        if ($commaIndex -ge 0) {
            $head = $prefix.Substring(0, $commaIndex + 1)
            $prefix = $prefix.Substring($commaIndex + 1)
            $listed = $head.Split(',')
        }
    }

    # In argument mode PowerShell ends $wordToComplete at a ',', and replaces only that part,
    # so the text before it is left out of CompletionText.
    $skip = 0
    if ($head -and $CurrentWord.Length -gt $WordToComplete.Length -and $CurrentWord.EndsWith($WordToComplete, [System.StringComparison]::Ordinal)) {
        $skip = $CurrentWord.Length - $WordToComplete.Length
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-B'] = @(
        @{ Text = 'K'; Tip = 'Scale sizes by K.' }
        @{ Text = 'M'; Tip = 'Scale sizes by M.' }
        @{ Text = 'G'; Tip = 'Scale sizes by G.' }
        @{ Text = 'T'; Tip = 'Scale sizes by T.' }
        @{ Text = 'KB'; Tip = 'Scale sizes by KB.' }
        @{ Text = 'MB'; Tip = 'Scale sizes by MB.' }
        @{ Text = 'GB'; Tip = 'Scale sizes by GB.' }
        @{ Text = '1K'; Tip = 'Scale sizes by 1K.' }
        @{ Text = '1M'; Tip = 'Scale sizes by 1M.' }
    )
    $table['--block-size'] = @(
        @{ Text = 'K'; Tip = 'Scale sizes by K.' }
        @{ Text = 'M'; Tip = 'Scale sizes by M.' }
        @{ Text = 'G'; Tip = 'Scale sizes by G.' }
        @{ Text = 'T'; Tip = 'Scale sizes by T.' }
        @{ Text = 'KB'; Tip = 'Scale sizes by KB.' }
        @{ Text = 'MB'; Tip = 'Scale sizes by MB.' }
        @{ Text = 'GB'; Tip = 'Scale sizes by GB.' }
        @{ Text = '1K'; Tip = 'Scale sizes by 1K.' }
        @{ Text = '1M'; Tip = 'Scale sizes by 1M.' }
    )
    $table['-t'] = @(
        @{ Text = 'ntfs'; Tip = 'ntfs file system.' }
        @{ Text = 'fat32'; Tip = 'fat32 file system.' }
        @{ Text = 'exfat'; Tip = 'exfat file system.' }
        @{ Text = 'refs'; Tip = 'refs file system.' }
        @{ Text = 'udf'; Tip = 'udf file system.' }
        @{ Text = 'vfat'; Tip = 'vfat file system.' }
    )
    $table['--type'] = @(
        @{ Text = 'ntfs'; Tip = 'ntfs file system.' }
        @{ Text = 'fat32'; Tip = 'fat32 file system.' }
        @{ Text = 'exfat'; Tip = 'exfat file system.' }
        @{ Text = 'refs'; Tip = 'refs file system.' }
        @{ Text = 'udf'; Tip = 'udf file system.' }
        @{ Text = 'vfat'; Tip = 'vfat file system.' }
    )
    $table['-x'] = @(
        @{ Text = 'ntfs'; Tip = 'ntfs file system.' }
        @{ Text = 'fat32'; Tip = 'fat32 file system.' }
        @{ Text = 'exfat'; Tip = 'exfat file system.' }
        @{ Text = 'refs'; Tip = 'refs file system.' }
        @{ Text = 'udf'; Tip = 'udf file system.' }
        @{ Text = 'vfat'; Tip = 'vfat file system.' }
    )
    $table['--exclude-type'] = @(
        @{ Text = 'ntfs'; Tip = 'ntfs file system.' }
        @{ Text = 'fat32'; Tip = 'fat32 file system.' }
        @{ Text = 'exfat'; Tip = 'exfat file system.' }
        @{ Text = 'refs'; Tip = 'refs file system.' }
        @{ Text = 'udf'; Tip = 'udf file system.' }
        @{ Text = 'vfat'; Tip = 'vfat file system.' }
    )
    $table['--output'] = @(
        @{ Text = 'source'; Tip = 'Output field source.' }
        @{ Text = 'fstype'; Tip = 'Output field fstype.' }
        @{ Text = 'itotal'; Tip = 'Output field itotal.' }
        @{ Text = 'iused'; Tip = 'Output field iused.' }
        @{ Text = 'iavail'; Tip = 'Output field iavail.' }
        @{ Text = 'ipcent'; Tip = 'Output field ipcent.' }
        @{ Text = 'size'; Tip = 'Output field size.' }
        @{ Text = 'used'; Tip = 'Output field used.' }
        @{ Text = 'avail'; Tip = 'Output field avail.' }
        @{ Text = 'pcent'; Tip = 'Output field pcent.' }
        @{ Text = 'file'; Tip = 'Output field file.' }
        @{ Text = 'target'; Tip = 'Output field target.' }
    )
    if (-not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-DfPathCompletions -InputPath $prefix) {
                # Quote the whole attached word so it stays one constant argument.
                New-DfCompletionResult -CompletionText (ConvertTo-DfQuotedValue -Value ($attached + $result.ListItemText)) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal) -and $listed -cnotcontains $entry.Text) {
                New-DfCompletionResult -CompletionText ($attached + $head + $entry.Text).Substring($skip) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-DfOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'DfCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for df.'
}

function Complete-Df {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-DfCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $tail = Get-DfCurrentTokenTail -CommandAst $commandAst -CursorPosition $cursorPosition

    $state = Get-DfCommandState -CommandAst $commandAst -CursorPosition $cursorPosition
    if (-not $state.EndOfOptions) {
        $optionValues = @(Get-DfOptionValueCompletions -Previous $state.Previous -CurrentWord $currentWord -WordToComplete $wordToComplete)
        if ($optionValues.Count -gt 0) {
            return $optionValues
        }
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if (-not $state.EndOfOptions -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-DfCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-DfCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-DfOptionDescription -Option $option)
                }
            }
        )
    }

    Get-DfPathCompletions -InputPath $currentWord -Tail $tail
}

Register-ArgumentCompleter -Native -CommandName 'df', 'df.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Df -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
