# false tab completion for PowerShell
# Static option completion for false.exe and false.

Set-StrictMode -Version 2.0

function Get-FalseCompletionOptions {
    $cache = Get-Variable -Name 'FalseCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('--help', '--version')
    $commandCandidates = @('false.exe', 'false')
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
            Set-Variable -Name 'FalseCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'FalseCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'FalseCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'FalseCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'FalseCompletionOptions' -Scope Script).Value
}

function New-FalseCompletionResult {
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

function Get-FalseCurrentToken {
    param(
        [string]$Line,
        [int]$CursorPosition,
        [string]$Fallback
    )

    if ([string]::IsNullOrWhiteSpace($Line)) {
        return $Fallback
    }

    $safeCursor = [Math]::Min([Math]::Max($CursorPosition, 0), $Line.Length)
    $prefix = $Line.Substring(0, $safeCursor)
    if ($prefix -match '\s$') {
        return ''
    }

    $parts = @([regex]::Matches($prefix, '"[^"]*"|''[^'']*''|\S+') | ForEach-Object { $_.Value })
    if ($parts.Count -gt 0) {
        return $parts[-1]
    }

    $Fallback
}

function Get-FalseTypedQuote {
    # The quote the user opened the word with, as its ASCII form ('' when bare). PowerShell
    # reads U+2018-U+201B as single quotes and U+201C-U+201E as double quotes.
    param([string]$Value)

    if ($Value -match '^[''\u2018-\u201B]') {
        return "'"
    }

    if ($Value -match '^["\u201C-\u201E]') {
        return '"'
    }

    ''
}

function ConvertFrom-FalseTypedWord {
    # The value false receives for a typed word. The word is parsed as an argument of 'false'
    # (as a statement, a dash-leading word would be a '--'/'-' operator expression), so the parser
    # drops its quotes and undoes backtick escapes and doubled quotes without evaluating
    # anything; a word still open at the cursor is closed first.
    param([string]$Value)

    foreach ($candidate in @($Value, ($Value + (Get-FalseTypedQuote -Value $Value)))) {
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput("false $candidate", [ref]$null, [ref]$parseErrors)
        if ($parseErrors.Count -gt 0) {
            continue
        }

        $command = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
        $arguments = @($command.CommandElements | Select-Object -Skip 1)
        if ($arguments.Count -eq 1 -and $arguments[0] -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $arguments[0].Extent.Text -eq $candidate) {
            return $arguments[0].Value
        }
    }

    $Value
}

function Get-FalseOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'FalseCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for false.'
}

function Complete-False {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = if ($cursorPosition -gt $commandAst.Extent.EndOffset) {
        ''
    } else {
        Get-FalseCurrentToken -Line $commandAst.ToString() -CursorPosition ($cursorPosition - $commandAst.Extent.StartOffset) -Fallback $wordToComplete
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    # Match on the value false receives: a quoted ('--he, "--he) or backtick-escaped prefix is
    # decoded first, and a typed quote is kept on the candidate.
    $quote = Get-FalseTypedQuote -Value $currentWord
    $typedValue = ConvertFrom-FalseTypedWord -Value $currentWord
    if ($typedValue.StartsWith('-')) {
        return @(
            foreach ($option in Get-FalseCompletionOptions) {
                if ($option.StartsWith($typedValue, [System.StringComparison]::Ordinal)) {
                    New-FalseCompletionResult -CompletionText ($quote + $option + $quote) -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-FalseOptionDescription -Option $option)
                }
            }
        )
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName 'false', 'false.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-False -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
