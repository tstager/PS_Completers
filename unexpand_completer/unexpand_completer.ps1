# unexpand tab completion for PowerShell
# Static option completion for unexpand.exe and unexpand.

Set-StrictMode -Version 2.0

function Get-UnexpandCompletionCache {
    $cache = Get-Variable -Name 'UnexpandCompletionCache' -Scope Script -ErrorAction Ignore
    $path = [string]$env:PATH
    $now = [datetime]::UtcNow
    $hasCache = $null -ne $cache -and $null -ne $cache.Value
    $resolve = -not ($hasCache -and $cache.Value.Path -ceq $path)
    if (-not $resolve) {
        # A found binary is re-resolved when it disappears; a missing one is looked up again
        # once 30 seconds have passed, so an install on the unchanged PATH is picked up.
        $sources = @($cache.Value.Sources)
        $resolvedAt = $cache.Value.ResolvedAt
        $resolve = if ($sources.Count -gt 0) {
            -not [System.IO.File]::Exists($sources[0])
        } else {
            ($now - $resolvedAt).TotalSeconds -ge 30
        }
    }
    if ($resolve) {
        $resolvedAt = $now
        $sources = @(foreach ($candidate in @('unexpand.exe', 'unexpand')) {
            $command = Get-Command -Name $candidate -CommandType Application -ErrorAction Ignore | Select-Object -First 1
            if ($null -ne $command) {
                $command.Source
                break
            }
        })
    }

    $key = ''
    if ($sources.Count -gt 0) {
        $key = $sources[0] + '|' + [System.IO.File]::GetLastWriteTimeUtc($sources[0]).Ticks
    }

    if ($hasCache -and $cache.Value.Key -ceq $key) {
        $cache.Value.Path = $path
        $cache.Value.Sources = $sources
        $cache.Value.ResolvedAt = $resolvedAt
        return $cache.Value
    }

    $fallbackOptions = @('-a', '--all', '-i', '--initial', '-t', '--tabs', '--help', '--version')
    foreach ($source in $sources) {
        try {
            $helpOutput = $null | & $source --help 2>&1 | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' } | Out-String
        } catch {
            continue
        }

        if ([string]::IsNullOrWhiteSpace($helpOutput)) {
            continue
        }

        # Options come only from declaration rows: an indented line that starts with the option
        # spellings ('-c, --no-create', '-d, --date=STRING', '-t STAMP') followed by two spaces
        # and the description, or by nothing. Prose, notes and diagnostics that merely mention
        # an option are not rows.
        $options = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $descriptions = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        $spelling = '-{1,2}[A-Za-z0-9][A-Za-z0-9-]*(?:\[?=[^\s,\]]+\]?|\s<[^>]+>|\s[A-Z][A-Z_]*)?'
        foreach ($line in ([regex]::Split($helpOutput, '\r?\n'))) {
            $row = [regex]::Match($line, "^\s{1,8}(?<decl>$spelling(?:,\s*$spelling)*)(?:\s{2,}(?<desc>\S.*?))?\s*$")
            if (-not $row.Success) {
                continue
            }

            # The spellings are the declaration's comma-separated names plus any marked alias
            # field in the description ('[alias: -C]').
            $names = @([regex]::Matches($row.Groups['decl'].Value, '(?:^|,\s*)(?<name>-{1,2}[A-Za-z0-9][A-Za-z0-9-]*)') | ForEach-Object { $_.Groups['name'].Value })
            foreach ($aliasField in [regex]::Matches($row.Groups['desc'].Value, '\[(?:short )?alias(?:es)?: (?<list>[^\]]+)\]')) {
                $names += @([regex]::Matches($aliasField.Groups['list'].Value, '(?<![\w-])-{1,2}[A-Za-z0-9][A-Za-z0-9-]*') | ForEach-Object { $_.Value })
            }

            foreach ($normalized in $names) {
                [void]$options.Add($normalized)
                if ($row.Groups['desc'].Success -and -not $descriptions.ContainsKey($normalized)) {
                    $descriptions[$normalized] = $row.Groups['desc'].Value
                }
            }
        }

        if ($options.Count -gt 0) {
            $entry = @{ Path = $path; Sources = $sources; ResolvedAt = $resolvedAt; Key = $key; Options = @($options | Sort-Object); Descriptions = $descriptions }
            Set-Variable -Name 'UnexpandCompletionCache' -Value $entry -Scope Script
            return $entry
        }
    }

    $entry = @{ Path = $path; Sources = $sources; ResolvedAt = $resolvedAt; Key = $key; Options = $fallbackOptions; Descriptions = @{} }
    Set-Variable -Name 'UnexpandCompletionCache' -Value $entry -Scope Script
    $entry
}

function New-UnexpandCompletionResult {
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

function ConvertFrom-UnexpandTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic), or a bare
    # word with backtick escapes ('a` b'), is read by the PowerShell tokenizer, which drops the
    # quotes and undoes the escapes without evaluating anything. A word that does not read as
    # one string (a variable such as $x`y) is kept as typed.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]' -and -not ($Value.Contains('`') -and $Value -notmatch '^[-\u2013-\u2015]')) {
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

function ConvertTo-UnexpandQuotedValue {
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

function Get-UnexpandCurrentToken {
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

function Get-UnexpandPathCompletions {
    param(
        [string]$InputPath,
        [string]$Attached = ''
    )

    # An attached '--opt=' prefix is quoted together with the path so the word stays one argument.
    $cleanInput = ConvertFrom-UnexpandTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
    } elseif ($cleanInput -match '[\\/]+$') {
        $parent = $cleanInput
        $leaf = ''
    } else {
        $parent = Split-Path -Path $cleanInput -Parent
        if ([string]::IsNullOrWhiteSpace($parent)) {
            $parent = '.'
        }

        $leaf = Split-Path -Path $cleanInput -Leaf
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    # The directory part is kept exactly as typed (.\, ./, ..\, C:\...), so no typed text is lost.
    $typedDirectory = if ($cleanInput -match '^(?<dir>.*[\\/:])') { $Matches['dir'] } else { '' }

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name

        # A bare word starting with a dash is parsed as a parameter; anchor it to the current directory.
        if (-not $typedDirectory -and -not $Attached -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-UnexpandQuotedValue -Value ($Attached + $pathText) -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-UnexpandCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-UnexpandCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-UnexpandWordState {
    # Reads the elements that end before the active word: a separate -t/--tabs leaves its value
    # slot pending, and a '--' that is not such a value ends option parsing. A quoted or
    # escaped element counts by the argument unexpand receives. Text right of the cursor is
    # never read.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $pendingOption = $null
    $optionsEnded = $false
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($null -ne $pendingOption) {
            $pendingOption = $null
        } elseif ($optionsEnded) {
            continue
        } elseif ($text -ceq '--') {
            $optionsEnded = $true
        } elseif ($text -cin @('-t', '--tabs')) {
            $pendingOption = $text
        }
    }

    [pscustomobject]@{
        PendingOption = $pendingOption
        OptionsEnded  = $optionsEnded
    }
}

function Get-UnexpandOptionValueCompletions {
    param(
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [string]$CurrentWord,
        [int]$CursorPosition,
        [AllowNull()][string]$PendingOption
    )

    $option = $PendingOption
    $prefix = $CurrentWord
    $attached = ''
    if ([string]::IsNullOrEmpty($option) -and $CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    }

    # The list form is offered as an editable example; '<list>' stays notation in the tooltip.
    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-t'] = @(
        @{ Text = '4'; Tip = 'Tabs every 4 columns.' }
        @{ Text = '8'; Tip = 'Tabs every 8 columns, the default.' }
        @{ Text = '4,8'; Tip = 'Comma-separated tab positions (<list>).' }
    )
    $table['--tabs'] = $table['-t']
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $quote = if ($prefix -match '^[''"\u2018-\u201E]') { $prefix.Substring(0, 1) } else { '' }
    $typed = ConvertFrom-UnexpandTypedWord -Value $prefix
    $results = @(
        foreach ($entry in $table[$option]) {
            if ($entry.Text.StartsWith($typed, [System.StringComparison]::Ordinal)) {
                New-UnexpandCompletionResult -CompletionText ($attached + (ConvertTo-UnexpandQuotedValue -Value $entry.Text -QuoteChar $quote)) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
    if ($results.Count -gt 0) {
        return $results
    }

    # The slot belongs to the option: echo the whole typed word so PowerShell's filename
    # fallback cannot offer a file in its place.
    foreach ($element in $commandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $element.Extent.EndOffset) {
            return @(New-UnexpandCompletionResult -CompletionText $element.Extent.Text -ResultType 'ParameterValue' -ToolTip 'Tab width N or a comma-separated list of tab positions.')
        }
    }

    @()
}

function Get-UnexpandOptionDescription {
    param(
        [string]$Option,
        [hashtable]$Descriptions
    )

    if ($Descriptions.ContainsKey($Option)) {
        return $Descriptions[$Option]
    }

    'Option for unexpand.'
}

function Complete-Unexpand {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-UnexpandCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $wordState = Get-UnexpandWordState -CommandAst $commandAst -CursorPosition $cursorPosition

    # After '--' every word is a FILE operand, a dash-leading one too.
    if ($wordState.OptionsEnded) {
        return Get-UnexpandPathCompletions -InputPath $currentWord
    }

    # A bare comma makes PowerShell read the tab list as an array and replace only the text
    # after the last comma, so a whole list cannot be completed there. PowerShell 7.7+ reads a
    # null result as "no completions"; older versions fall back to file names.
    $listValue = if ($null -ne $wordState.PendingOption) { $currentWord } elseif ($currentWord -cmatch '^(?:-t|--tabs)=(?<value>.*)$') { $Matches['value'] } else { '' }
    if ($listValue.Contains(',') -and $listValue -notmatch '^[''"\u2018-\u201E]') {
        if ($PSVersionTable.PSVersion -ge [version]'7.7') {
            return $null
        }

        return @()
    }

    $optionValues = @(Get-UnexpandOptionValueCompletions -commandAst $commandAst -CurrentWord $currentWord -CursorPosition $cursorPosition -PendingOption $wordState.PendingOption)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('-')) {
        $optionCache = Get-UnexpandCompletionCache
        return @(
            foreach ($option in $optionCache.Options) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-UnexpandCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-UnexpandOptionDescription -Option $option -Descriptions $optionCache.Descriptions)
                }
            }
        )
    }

    Get-UnexpandPathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'unexpand', 'unexpand.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Unexpand -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
