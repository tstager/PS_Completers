# nl tab completion for PowerShell
# Static option completion for nl.exe and nl.

Set-StrictMode -Version 2.0

function Get-NlCompletionOptions {
    $cache = Get-Variable -Name 'NlCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-b', '--body-numbering', '-d', '--section-delimiter', '-f', '--footer-numbering', '-h', '--header-numbering', '-i', '--line-increment', '-l', '--join-blank-lines', '-n', '--number-format', '-p', '--no-renumber', '-s', '--number-separator', '-v', '--starting-line-number', '-w', '--number-width', '--help', '--version')
    $commandCandidates = @('nl.exe', 'nl')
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
            Set-Variable -Name 'NlCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'NlCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'NlCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'NlCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'NlCompletionOptions' -Scope Script).Value
}

function New-NlCompletionResult {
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

function ConvertFrom-NlTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]') {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    $tokens[0].Value
}

function ConvertTo-NlQuotedValue {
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

function Get-NlCurrentToken {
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

function Get-NlCommandState {
    # Walks the arguments that end before the cursor, so text right of the cursor never changes
    # the slot. A value option consumes the next argument, so `-s --` keeps options open.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [string[]]$ValueOptions
    )

    $pending = $null
    $endOfOptions = $false
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $word = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($null -ne $pending) {
            $pending = $null
        } elseif ($endOfOptions) {
            continue
        } elseif ($word -ceq '--') {
            $endOfOptions = $true
        } elseif ($ValueOptions -ccontains $word) {
            $pending = $word
        }
    }

    [pscustomobject]@{
        PendingOption = $pending
        EndOfOptions  = $endOfOptions
    }
}

function Get-NlWordTail {
    # The text of the word under the cursor that lies right of the cursor. PowerShell replaces
    # the whole word with the accepted result, so an echo of the typed word carries it too.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -lt $extent.EndOffset) {
            return $extent.Text.Substring($CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Test-NlLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a
    # UNC path in either spelling (\\ or //), a mapped network drive, an unknown drive or a
    # non-FileSystem provider is ruled out before any provider call could reach it.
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

function Get-NlPathCompletions {
    param(
        [string]$InputPath,
        [string]$Tail = ''
    )

    $cleanInput = ConvertFrom-NlTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
        $typedDir = ''
    } elseif ($cleanInput -match '[\\/]+$') {
        $parent = $cleanInput
        $leaf = ''
        $typedDir = $cleanInput
    } else {
        $parent = Split-Path -Path $cleanInput -Parent
        if ([string]::IsNullOrWhiteSpace($parent)) {
            $parent = '.'
        }

        $leaf = Split-Path -Path $cleanInput -Leaf
        # The directory part exactly as typed, so a typed .\ or ./ prefix and separator style survive.
        $typedDir = if ($cleanInput -match '^(.*[\\/])') { $Matches[1] } else { '' }
    }

    # Only a local file system directory is looked up. Anything else echoes the whole typed word
    # (Tail is the text right of the cursor, which PowerShell replaces too), so PowerShell's own
    # file completion does not retry the same location.
    # Split-Path reads a host-only '//server' as the drive root '\', so the typed word is checked too.
    if ($cleanInput -match '^[\\/]{2}' -or -not (Test-NlLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        $typedWord = $InputPath + $Tail
        return New-NlCompletionResult -CompletionText $typedWord -ListItemText $typedWord -ResultType 'ParameterValue' -ToolTip $typedWord
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $typedDir + $item.Name
        if (-not $typedDir -and $item.Name -match '^[-\u2013-\u2015]') {
            # A bare word starting with a dash parses as a parameter; anchor it to the current directory.
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-NlQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-NlCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-NlCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-NlOptionValueTable {
    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-b'] = @(
        @{ Text = 'a'; Tip = 'Number all lines.' }
        @{ Text = 't'; Tip = 'Number only non-empty lines.' }
        @{ Text = 'n'; Tip = 'Number no lines.' }
        @{ Text = 'p<regex>'; Tip = 'Number only lines matching the regex.' }
    )
    $table['--body-numbering'] = @(
        @{ Text = 'a'; Tip = 'Number all lines.' }
        @{ Text = 't'; Tip = 'Number only non-empty lines.' }
        @{ Text = 'n'; Tip = 'Number no lines.' }
        @{ Text = 'p<regex>'; Tip = 'Number only lines matching the regex.' }
    )
    $table['-f'] = @(
        @{ Text = 'a'; Tip = 'Number all lines.' }
        @{ Text = 't'; Tip = 'Number only non-empty lines.' }
        @{ Text = 'n'; Tip = 'Number no lines.' }
        @{ Text = 'p<regex>'; Tip = 'Number only lines matching the regex.' }
    )
    $table['--footer-numbering'] = @(
        @{ Text = 'a'; Tip = 'Number all lines.' }
        @{ Text = 't'; Tip = 'Number only non-empty lines.' }
        @{ Text = 'n'; Tip = 'Number no lines.' }
        @{ Text = 'p<regex>'; Tip = 'Number only lines matching the regex.' }
    )
    $table['-h'] = @(
        @{ Text = 'a'; Tip = 'Number all lines.' }
        @{ Text = 't'; Tip = 'Number only non-empty lines.' }
        @{ Text = 'n'; Tip = 'Number no lines.' }
        @{ Text = 'p<regex>'; Tip = 'Number only lines matching the regex.' }
    )
    $table['--header-numbering'] = @(
        @{ Text = 'a'; Tip = 'Number all lines.' }
        @{ Text = 't'; Tip = 'Number only non-empty lines.' }
        @{ Text = 'n'; Tip = 'Number no lines.' }
        @{ Text = 'p<regex>'; Tip = 'Number only lines matching the regex.' }
    )
    $table['-d'] = @(
        @{ Text = '<cc>'; Tip = 'Two-character section delimiter.' }
    )
    $table['--section-delimiter'] = @(
        @{ Text = '<cc>'; Tip = 'Two-character section delimiter.' }
    )
    $table['-i'] = @(
        @{ Text = '<number>'; Tip = 'Numeric value.' }
    )
    $table['--line-increment'] = @(
        @{ Text = '<number>'; Tip = 'Numeric value.' }
    )
    $table['-l'] = @(
        @{ Text = '<number>'; Tip = 'Numeric value.' }
    )
    $table['--join-blank-lines'] = @(
        @{ Text = '<number>'; Tip = 'Numeric value.' }
    )
    $table['-v'] = @(
        @{ Text = '<number>'; Tip = 'Numeric value.' }
    )
    $table['--starting-line-number'] = @(
        @{ Text = '<number>'; Tip = 'Numeric value.' }
    )
    $table['-w'] = @(
        @{ Text = '<number>'; Tip = 'Numeric value.' }
    )
    $table['--number-width'] = @(
        @{ Text = '<number>'; Tip = 'Numeric value.' }
    )
    $table['-n'] = @(
        @{ Text = 'ln'; Tip = 'Left justified, no leading zeros.' }
        @{ Text = 'rn'; Tip = 'Right justified, no leading zeros.' }
        @{ Text = 'rz'; Tip = 'Right justified, leading zeros.' }
    )
    $table['--number-format'] = @(
        @{ Text = 'ln'; Tip = 'Left justified, no leading zeros.' }
        @{ Text = 'rn'; Tip = 'Right justified, no leading zeros.' }
        @{ Text = 'rz'; Tip = 'Right justified, leading zeros.' }
    )
    $table['-s'] = @(
        @{ Text = '<string>'; Tip = 'Text after the line number.' }
    )
    $table['--number-separator'] = @(
        @{ Text = '<string>'; Tip = 'Text after the line number.' }
    )
    $table
}

function Get-NlOptionValueCompletions {
    param(
        [System.Collections.Hashtable]$Table,
        [string]$PendingOption,
        [string]$CurrentWord
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    if ($CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    } elseif (-not $CurrentWord.StartsWith('-')) {
        $option = $PendingOption
    }

    if ([string]::IsNullOrEmpty($option)) {
        return @()
    }

    $table = $Table
    if (-not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-NlPathCompletions -InputPath $prefix) {
                New-NlCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    $valueQuote = if ($prefix -match '^[''"\u2018-\u201E]') { $prefix.Substring(0, 1) } else { '' }
    $prefix = ConvertFrom-NlTypedWord -Value $prefix
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                # A placeholder such as <number> or p<regex> goes in as one quoted literal, never as redirection.
                $valueText = ConvertTo-NlQuotedValue -Value $entry.Text -QuoteChar $valueQuote
                New-NlCompletionResult -CompletionText ($attached + $valueText) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-NlOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'NlCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for nl.'
}

function Complete-Nl {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-NlCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $tail = Get-NlWordTail -CommandAst $commandAst -CursorPosition $cursorPosition
    $valueTable = Get-NlOptionValueTable
    $state = Get-NlCommandState -CommandAst $commandAst -CursorPosition $cursorPosition -ValueOptions @($valueTable.Keys)

    if ($state.EndOfOptions) {
        return @(Get-NlPathCompletions -InputPath $currentWord -Tail $tail)
    }

    $optionValues = @(Get-NlOptionValueCompletions -Table $valueTable -PendingOption $state.PendingOption -CurrentWord $currentWord)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return Get-NlPathCompletions -InputPath ''
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-NlCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-NlCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-NlOptionDescription -Option $option)
                }
            }
        )
    }

    Get-NlPathCompletions -InputPath $currentWord -Tail $tail
}

Register-ArgumentCompleter -Native -CommandName 'nl', 'nl.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Nl -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
