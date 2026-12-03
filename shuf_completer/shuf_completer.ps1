# shuf tab completion for PowerShell
# Static option completion for shuf.exe and shuf.

Set-StrictMode -Version 2.0

function Get-ShufCompletionOptions {
    $cache = Get-Variable -Name 'ShufCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-e', '--echo', '-i', '--input-range', '-n', '--head-count', '-o', '--output', '-r', '--repeat', '-z', '--zero-terminated', '--random-source', '--help', '--version')
    $commandCandidates = @('shuf.exe', 'shuf')
    foreach ($candidate in $commandCandidates) {
        $command = Get-Command -Name $candidate -ErrorAction Ignore
        if ($null -eq $command) {
            continue
        }

        # The status is reset first: a command that sets none (a script on PATH) must not leave
        # it unset under StrictMode or carry a failure from the user's previous command.
        try {
            $global:LASTEXITCODE = 0
            $helpLines = @($null | & $command.Source --help 2>$null | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' })
        } catch {
            continue
        }

        # Only a successful run is trusted, and only its option declaration column is read: an
        # indented line that starts with the option spellings, each of which may carry a value
        # placeholder after one space ('  -n, --head-count <COUNT>   output ...', '-n COUNT').
        # Diagnostics and prose that mention an option never become candidates.
        if ($LASTEXITCODE -ne 0) {
            continue
        }

        $options = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $descriptions = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        $spellingPattern = '--?[A-Za-z0-9][^\s,]*(?: (?:<[^<>\s]+>|\[[^\[\]\s]+\]|[A-Z][A-Z0-9_-]*))?'
        foreach ($line in $helpLines) {
            if ($line -cnotmatch ('^\s+(?<declaration>' + $spellingPattern + '(?:,\s*' + $spellingPattern + ')*)(?:\s{2,}(?<description>\S.*?))?\s*$')) {
                continue
            }

            $description = $Matches['description']
            foreach ($spelling in ($Matches['declaration'] -split ',\s*')) {
                $option = $spelling -replace '[=\[\s].*$', ''
                if ($option -notmatch '^-{1,2}[A-Za-z0-9][A-Za-z0-9-]*$') {
                    continue
                }

                [void]$options.Add($option)
                if ($description -and -not $descriptions.ContainsKey($option)) {
                    $descriptions[$option] = $description
                }
            }
        }

        if ($options.Count -gt 0) {
            Set-Variable -Name 'ShufCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'ShufCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'ShufCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'ShufCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'ShufCompletionOptions' -Scope Script).Value
}

function New-ShufCompletionResult {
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

function ConvertFrom-ShufTypedWord {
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

function ConvertTo-ShufQuotedValue {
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

function Get-ShufCurrentToken {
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

function Get-ShufPathCompletions {
    param(
        [string]$InputPath,
        [switch]$Attached
    )

    $cleanInput = ConvertFrom-ShufTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # The typed directory part (including its separator, e.g. .\ or ./) is kept exactly as typed.
    $typedDir = ''
    $leaf = $cleanInput
    if ($cleanInput -match '^(?<dir>.*[\\/]|[A-Za-z]:)(?<leaf>[^\\/]*)$') {
        $typedDir = $Matches['dir']
        $leaf = $Matches['leaf']
    }

    $parent = if ($typedDir) { $typedDir } else { '.' }
    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $typedDir + $item.Name
        # A whole-word name starting with a dash would parse as a parameter: anchor it to the current directory.
        if (-not $typedDir -and -not $Attached -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-ShufQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-ShufCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-ShufCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-ShufCommandState {
    # Settled state from the elements that end before the cursor word: the option still waiting
    # for its separate value, and whether a committed '--' ended option parsing. A '--' that is
    # the pending option's value is that value, not the terminator.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $separateValueOptions = @('-i', '--input-range', '-n', '--head-count', '-o', '--output', '--random-source')
    $pendingOption = $null
    $terminated = $false
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($null -ne $pendingOption) {
            $pendingOption = $null
        } elseif ($terminated) {
            continue
        } elseif ($text -ceq '--') {
            $terminated = $true
        } elseif ($text -cin $separateValueOptions) {
            $pendingOption = $text
        }
    }

    [pscustomobject]@{ PendingOption = $pendingOption; Terminated = $terminated }
}

function Get-ShufOptionValueCompletions {
    param(
        [string]$CurrentWord,
        [string]$WordToComplete,
        [pscustomobject]$State
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    if ($State.Terminated) {
        return @()
    } elseif ($null -ne $State.PendingOption) {
        # A required value takes the next word even when it starts with a dash.
        $option = $State.PendingOption
    } elseif ($CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    }

    # Each value slot inserts an editable example; its metasyntax lives in the tooltip.
    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-i'] = @(
        @{ Text = '1-10'; Tip = 'Numeric range LO-HI, e.g. 1-100.' }
    )
    $table['--input-range'] = $table['-i']
    $table['-n'] = @(
        @{ Text = '10'; Tip = 'COUNT: maximum lines to output.' }
    )
    $table['--head-count'] = $table['-n']
    $table['-o'] = 'path'
    $table['--output'] = 'path'
    $table['--random-source'] = 'path'
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-ShufPathCompletions -InputPath $prefix -Attached:([bool]$attached)) {
                New-ShufCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    $results = @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                New-ShufCompletionResult -CompletionText ($attached + $entry.Text) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )

    # A recognized value slot owns the word even when no example matches: the typed value
    # (the whole span PowerShell replaces) is kept instead of falling through to file names.
    # PowerShell hands over that span unquoted, so an attached value is quoted again in the
    # quote the user typed and stays one argument.
    if ($results.Count -eq 0 -and $WordToComplete) {
        $echo = $WordToComplete
        if ($attached) {
            if (-not $WordToComplete.StartsWith($attached, [System.StringComparison]::Ordinal)) {
                return @()
            }

            $typedQuote = if ($prefix -match '^[''"\u2018-\u201E]') { $prefix.Substring(0, 1) } else { '' }
            $echo = $attached + (ConvertTo-ShufQuotedValue -Value $WordToComplete.Substring($attached.Length) -QuoteChar $typedQuote)
        }

        return @(New-ShufCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip @($values)[0].Tip)
    }

    $results
}

function Get-ShufOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'ShufCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for shuf.'
}

function Complete-Shuf {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-ShufCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $state = Get-ShufCommandState -CommandAst $commandAst -CursorPosition $cursorPosition

    $optionValues = @(Get-ShufOptionValueCompletions -CurrentWord $currentWord -WordToComplete $wordToComplete -State $state)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    # After a committed '--' every word is an operand, never an option; the word after a value
    # option is that option's value.
    if (-not $state.Terminated -and $null -eq $state.PendingOption -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-ShufCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-ShufCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-ShufOptionDescription -Option $option)
                }
            }
        )
    }

    Get-ShufPathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'shuf', 'shuf.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Shuf -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
