# cut tab completion for PowerShell
# Static option completion for cut.exe and cut.

Set-StrictMode -Version 2.0

function Get-CutCompletionOptions {
    $cache = Get-Variable -Name 'CutCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-b', '--bytes', '-c', '--characters', '-d', '--delimiter', '-f', '--fields', '--complement', '-n', '-s', '--only-delimited', '-z', '--zero-terminated', '--output-delimiter', '-h', '--help', '-V', '--version')
    $commandCandidates = @('cut.exe', 'cut')
    foreach ($candidate in $commandCandidates) {
        $command = Get-Command -Name $candidate -ErrorAction Ignore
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
        # Only indented lines that start with an option count, and the option block ends at
        # the next section heading, so the LIST legend (-M) and Examples (-f1) stay out.
        $inOptions = $false
        foreach ($line in ([regex]::Split($helpOutput, '\r?\n'))) {
            if ($line -match '^\s+-') {
                $inOptions = $true
            } elseif ($inOptions -and $line -match '^\S') {
                break
            } else {
                continue
            }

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
            Set-Variable -Name 'CutCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'CutCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'CutCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'CutCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'CutCompletionOptions' -Scope Script).Value
}


function New-CutCompletionResult {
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

function ConvertFrom-CutTypedWord {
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

function ConvertTo-CutQuotedValue {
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

function Get-CutCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The parser keeps an unterminated quote as one element running to the cursor.
    foreach ($element in $CommandAst.CommandElements) {
        $extent = $element.Extent
        if ($CursorPosition -gt $extent.StartOffset -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Get-CutPathCompletions {
    param([string]$InputPath)

    $cleanInput = ConvertFrom-CutTypedWord -Value $InputPath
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

    # Keep the directory part exactly as typed (.\, ./, ..\ and the typed separators).
    $typedDirectory = $cleanInput.Substring(0, $cleanInput.Length - $leaf.Length)

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name
        # A bare word starting with a dash parses as a parameter, so anchor it like PowerShell does.
        if (-not $typedDirectory -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-CutQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-CutCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-CutCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-CutCommandState {
    # Settled state from the elements strictly left of the active word: the predecessor,
    # and whether a '--' that is not a pending option's value has ended the options.
    # Each element is read by the value cut receives: a constant string (either quote
    # style, backtick escapes) is decoded; anything that would need evaluating keeps its source text.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $separateValueOptions = @('-b', '--bytes', '-c', '--characters', '-f', '--fields', '-d', '--delimiter', '--output-delimiter')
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

function Get-CutOptionValueCompletions {
    param(
        [AllowNull()][string]$Previous,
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
        $option = $Previous
    }

    if ([string]::IsNullOrEmpty($option)) {
        return @()
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-b'] = @(
        @{ Text = '<list>'; Tip = 'Byte, character or field list, e.g. 1-3,5.' }
    )
    $table['--bytes'] = @(
        @{ Text = '<list>'; Tip = 'Byte, character or field list, e.g. 1-3,5.' }
    )
    $table['-c'] = @(
        @{ Text = '<list>'; Tip = 'Byte, character or field list, e.g. 1-3,5.' }
    )
    $table['--characters'] = @(
        @{ Text = '<list>'; Tip = 'Byte, character or field list, e.g. 1-3,5.' }
    )
    $table['-f'] = @(
        @{ Text = '<list>'; Tip = 'Byte, character or field list, e.g. 1-3,5.' }
    )
    $table['--fields'] = @(
        @{ Text = '<list>'; Tip = 'Byte, character or field list, e.g. 1-3,5.' }
    )
    $table['-d'] = @(
        @{ Text = '<delim>'; Tip = 'Single field delimiter character.' }
    )
    $table['--delimiter'] = @(
        @{ Text = '<delim>'; Tip = 'Single field delimiter character.' }
    )
    $table['--output-delimiter'] = @(
        @{ Text = '<string>'; Tip = 'Output field delimiter.' }
    )
    if (-not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        # Quote the whole word, so an attached --opt=value stays one constant argument.
        $quoteChar = if ($prefix -match '^[''"\u2018-\u201E]') { $prefix.Substring(0, 1) } else { '' }
        return @(
            foreach ($result in Get-CutPathCompletions -InputPath $prefix) {
                New-CutCompletionResult -CompletionText (ConvertTo-CutQuotedValue -Value ($attached + $result.ListItemText) -QuoteChar $quoteChar) -ListItemText $result.ListItemText -ResultType $result.ResultType -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                New-CutCompletionResult -CompletionText ($attached + $entry.Text) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-CutOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'CutCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for cut.'
}

function Complete-Cut {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete closes an open quote and spans past the cursor.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-CutCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition

    $state = Get-CutCommandState -CommandAst $commandAst -CursorPosition $cursorPosition
    if (-not $state.EndOfOptions) {
        $optionValues = @(Get-CutOptionValueCompletions -Previous $state.Previous -CurrentWord $currentWord)
        if ($optionValues.Count -gt 0) {
            return $optionValues
        }
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if (-not $state.EndOfOptions -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-CutCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-CutCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-CutOptionDescription -Option $option)
                }
            }
        )
    }

    Get-CutPathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'cut', 'cut.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Cut -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
