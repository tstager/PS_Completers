# tty tab completion for PowerShell
# Static option completion for tty.exe and tty.

Set-StrictMode -Version 2.0

function Get-TtyCompletionOptions {
    $cache = Get-Variable -Name 'TtyCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-s', '--silent', '--quiet', '--help', '--version')
    $commandCandidates = @('tty.exe', 'tty')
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
        # spellings ('-s, --silent, --quiet') followed by two spaces and the description, or by
        # nothing. Prose, notes and diagnostics that merely mention an option are not rows.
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
            Set-Variable -Name 'TtyCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'TtyCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'TtyCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'TtyCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'TtyCompletionOptions' -Scope Script).Value
}

function New-TtyCompletionResult {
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

function Get-TtyCurrentToken {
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

function Get-TtyOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'TtyCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for tty.'
}

function Complete-Tty {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = if ($cursorPosition -gt $commandAst.Extent.EndOffset) {
        ''
    } else {
        Get-TtyCurrentToken -Line $commandAst.ToString() -CursorPosition ($cursorPosition - $commandAst.Extent.StartOffset) -Fallback $wordToComplete
    }

    # A '--' left of the active word ends the options, and tty takes no operands after it.
    # A quoted or escaped '--' counts by the argument tty receives.
    $optionsEnded = $false
    foreach ($element in ($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -lt $cursorPosition) {
            $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
            if ($text -ceq '--') {
                $optionsEnded = $true
            }
        }
    }

    # tty takes no operands ('Usage: tty [OPTION]...'), so the empty slot offers the option
    # catalog and a typed non-option word gets nothing from this completer.
    if (-not $optionsEnded -and ([string]::IsNullOrEmpty($currentWord) -or $currentWord.StartsWith('-'))) {
        return @(
            foreach ($option in Get-TtyCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-TtyCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-TtyOptionDescription -Option $option)
                }
            }
        )
    }

    # PowerShell 7.7+ reads a null result as "no completions" and skips its filename fallback;
    # older versions cannot be stopped without inserting text.
    if ($PSVersionTable.PSVersion -ge [version]'7.7') {
        return $null
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName 'tty', 'tty.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tty -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
