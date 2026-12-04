# uname tab completion for PowerShell
# Static option completion for uname.exe and uname.

Set-StrictMode -Version 2.0

function Get-UnameCompletionOptions {
    $cache = Get-Variable -Name 'UnameCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-a', '--all', '-s', '--kernel-name', '-n', '--nodename', '-r', '--kernel-release', '-v', '--kernel-version', '-m', '--machine', '-p', '--processor', '-i', '--hardware-platform', '-o', '--operating-system', '--help', '--version')
    $commandCandidates = @('uname.exe', 'uname')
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
            Set-Variable -Name 'UnameCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'UnameCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'UnameCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'UnameCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'UnameCompletionOptions' -Scope Script).Value
}

function New-UnameCompletionResult {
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

function Get-UnameCurrentToken {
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

function Get-UnameShortFlagClusterCompletions {
    param([string]$CurrentWord)

    # uname parses with getopt_long, so '-sn' is '-s -n'; extend a cluster of known short flags
    # with each flag not yet in it.
    if ($CurrentWord -notmatch '^-[A-Za-z]{2,}$') {
        return @()
    }

    $shortFlags = @(Get-UnameCompletionOptions | Where-Object { $_ -cmatch '^-[A-Za-z]$' })
    $usedLetters = @($CurrentWord.Substring(1).ToCharArray() | ForEach-Object { [string]$_ })
    foreach ($letter in $usedLetters) {
        if (('-' + $letter) -cnotin $shortFlags) {
            return @()
        }
    }

    @(
        foreach ($flag in $shortFlags) {
            $letter = $flag.Substring(1)
            if ($letter -cin $usedLetters) {
                continue
            }

            $clustered = $CurrentWord + $letter
            New-UnameCompletionResult -CompletionText $clustered -ListItemText $clustered -ResultType 'ParameterName' -ToolTip ('{0}: {1}' -f $flag, (Get-UnameOptionDescription -Option $flag))
        }
    )
}

function Get-UnameOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'UnameCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for uname.'
}

function Complete-Uname {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = if ($cursorPosition -gt $commandAst.Extent.EndOffset) {
        ''
    } else {
        Get-UnameCurrentToken -Line $commandAst.ToString() -CursorPosition ($cursorPosition - $commandAst.Extent.StartOffset) -Fallback $wordToComplete
    }

    # A '--' left of the active word ends the options, and uname takes no operands after it.
    # A quoted or escaped '--' counts by the argument uname receives.
    $optionsEnded = $false
    foreach ($element in ($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -lt $cursorPosition) {
            $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
            if ($text -ceq '--') {
                $optionsEnded = $true
            }
        }
    }

    # An option opened with a quote ('"--ke') is matched by its content and completed in the
    # quote that was typed, closed.
    $quote = ''
    if ($currentWord.Length -gt 0 -and ($currentWord[0] -in @("'", '"') -or ([int]$currentWord[0] -ge 0x2018 -and [int]$currentWord[0] -le 0x201E))) {
        $quote = $currentWord.Substring(0, 1)
    }
    $typedWord = $currentWord.Substring($quote.Length)

    # uname takes no operands ('Usage: uname [OPTION]...'), so the empty slot offers the option
    # catalog and a typed non-option word gets nothing from this completer.
    if (-not $optionsEnded -and ([string]::IsNullOrEmpty($typedWord) -or $typedWord.StartsWith('-'))) {
        $optionMatches = @(
            foreach ($option in Get-UnameCompletionOptions) {
                if ($option.StartsWith($typedWord, [System.StringComparison]::Ordinal)) {
                    New-UnameCompletionResult -CompletionText ($quote + $option + $quote) -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-UnameOptionDescription -Option $option)
                }
            }
        )
        if ($optionMatches.Count -gt 0) {
            return $optionMatches
        }

        if (-not $quote) {
            $clusterMatches = @(Get-UnameShortFlagClusterCompletions -CurrentWord $typedWord)
            if ($clusterMatches.Count -gt 0) {
                return $clusterMatches
            }
        }
    }

    # PowerShell 7.7+ reads a null result as "no completions" and skips its filename fallback;
    # older versions cannot be stopped without inserting text.
    if ($PSVersionTable.PSVersion -ge [version]'7.7') {
        return $null
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName 'uname', 'uname.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Uname -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
