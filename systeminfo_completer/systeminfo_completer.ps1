# systeminfo tab completion for PowerShell
# Builds a small help-aware switch catalog and static value hints for systeminfo.

Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name SysteminfoCompletionCatalog -Scope Script -ErrorAction Ignore)) {
    $script:SysteminfoCompletionCatalog = @{
        Initialized  = $false
        SwitchOrder  = @('/S', '/U', '/P', '/FO', '/NH', '/?')
        SwitchInfo   = @{}
        FormatValues = @('TABLE', 'LIST', 'CSV')
    }
}

function New-SysteminfoCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType,
        [string]$ToolTip
    )

    if ([string]::IsNullOrWhiteSpace($ToolTip)) {
        $ToolTip = $CompletionText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $CompletionText,
        $ResultType,
        $ToolTip
    )
}

function Get-SysteminfoStaticSwitchCatalog {
    [ordered]@{
        '/s'  = @{
            CompletionText = '/S'
            Description    = 'Specifies the remote system to connect to.'
        }
        '/u'  = @{
            CompletionText = '/U'
            Description    = 'Specifies the user context under which the command should execute.'
        }
        '/p'  = @{
            CompletionText = '/P'
            Description    = 'Specifies the password for the given user context. Prompts for input if omitted.'
        }
        '/fo' = @{
            CompletionText = '/FO'
            Description    = 'Specifies the output format. Valid values: TABLE, LIST, CSV.'
        }
        '/nh' = @{
            CompletionText = '/NH'
            Description    = 'Suppresses the column header. Valid only for TABLE and CSV output.'
        }
        '/?'  = @{
            CompletionText = '/?'
            Description    = 'Displays this help message.'
        }
    }
}

function Initialize-SysteminfoCompletionCatalog {
    if ($script:SysteminfoCompletionCatalog.Initialized) {
        return
    }

    $catalog = Get-SysteminfoStaticSwitchCatalog

    $script:SysteminfoCompletionCatalog.SwitchInfo = @{}
    foreach ($entry in $catalog.GetEnumerator()) {
        $script:SysteminfoCompletionCatalog.SwitchInfo[$entry.Key] = @{
            CompletionText = $entry.Value.CompletionText
            Description    = $entry.Value.Description
        }
    }

    $script:SysteminfoCompletionCatalog.Initialized = $true
}

function Remove-SysteminfoOuterQuotes {
    # The value of the active word. A word opened with a quote, open or closed (ASCII ' or ", or
    # a typographic quote U+2018-U+201E), is read by the PowerShell tokenizer, which drops the
    # quotes and undoes that quote style's escapes; nothing is evaluated.
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    $first = [int]$Value[0]
    if ($first -ne 34 -and $first -ne 39 -and ($first -lt 0x2018 -or $first -gt 0x201E)) {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    [string]$tokens[0].Value
}

function Get-SysteminfoCommandState {
    param([string[]]$TokensBeforeCurrent)

    $usedSwitchLookup = @{}
    $valuesBySwitch = @{}
    $valueTakingSwitches = @{
        '/s'  = $true
        '/u'  = $true
        '/p'  = $true
        '/fo' = $true
    }

    for ($i = 0; $i -lt $TokensBeforeCurrent.Count; $i++) {
        $token = $TokensBeforeCurrent[$i]
        if (-not $token.StartsWith('/')) {
            continue
        }

        $switchKey = $token.ToLowerInvariant()
        $usedSwitchLookup[$switchKey] = $true

        if ($valueTakingSwitches.ContainsKey($switchKey) -and $i + 1 -lt $TokensBeforeCurrent.Count) {
            $nextToken = $TokensBeforeCurrent[$i + 1]
            if (-not $nextToken.StartsWith('/')) {
                $valuesBySwitch[$switchKey] = $nextToken
                $i++
            }
        }
    }

    $valueContext = $null
    if ($TokensBeforeCurrent.Count -gt 0) {
        $lastToken = $TokensBeforeCurrent[-1].ToLowerInvariant()
        if ($valueTakingSwitches.ContainsKey($lastToken)) {
            $valueContext = $lastToken
        }
    }

    $formatValue = $null
    if ($valuesBySwitch.ContainsKey('/fo')) {
        $formatValue = $valuesBySwitch['/fo']
    }

    [pscustomobject]@{
        UsedSwitchLookup = $usedSwitchLookup
        ValueContext     = $valueContext
        FormatValue      = $formatValue
    }
}

function Get-SysteminfoPlaceholderValueCompletions {
    param(
        [string]$CurrentWord,
        [string[]]$Candidates,
        [string]$GenericToolTip
    )

    $typedValue = Remove-SysteminfoOuterQuotes -Value $CurrentWord
    $results = New-Object System.Collections.Generic.List[object]

    foreach ($candidate in $Candidates) {
        if (-not [string]::IsNullOrWhiteSpace($typedValue) -and
            -not $candidate.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $results.Add((New-SysteminfoCompletionResult -CompletionText $candidate -ResultType 'ParameterValue' -ToolTip $GenericToolTip))
    }

    if ($results.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($CurrentWord)) {
        $results.Add((New-SysteminfoCompletionResult -CompletionText $CurrentWord -ResultType 'ParameterValue' -ToolTip $GenericToolTip))
    }

    @($results.ToArray())
}

function Get-SysteminfoFormatCompletions {
    param(
        [string]$CurrentWord,
        [bool]$NoHeaderAlreadySpecified
    )

    $typedValue = Remove-SysteminfoOuterQuotes -Value $CurrentWord
    $allowedValues = if ($NoHeaderAlreadySpecified) {
        @('TABLE', 'CSV')
    } else {
        @($script:SysteminfoCompletionCatalog.FormatValues)
    }

    $allowedValues |
        Where-Object {
            [string]::IsNullOrWhiteSpace($typedValue) -or
            $_.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)
        } |
        ForEach-Object {
            New-SysteminfoCompletionResult -CompletionText $_ -ResultType 'ParameterValue' -ToolTip 'Output format.'
        }
}

function Get-SysteminfoSwitchCompletions {
    param(
        [string]$CurrentWord,
        [hashtable]$UsedSwitchLookup,
        [string]$FormatValue
    )

    $results = New-Object System.Collections.Generic.List[object]

    foreach ($switchText in $script:SysteminfoCompletionCatalog.SwitchOrder) {
        $key = $switchText.ToLowerInvariant()
        $includeSwitch = $true

        if ($UsedSwitchLookup.ContainsKey('/?')) {
            break
        }

        if ($UsedSwitchLookup.ContainsKey($key)) {
            continue
        }

        $typedInFull = $switchText.Equals($CurrentWord, [System.StringComparison]::OrdinalIgnoreCase)

        switch ($key) {
            '/u' {
                if (-not $typedInFull -and -not $UsedSwitchLookup.ContainsKey('/s')) {
                    $includeSwitch = $false
                }
            }
            '/p' {
                if (-not $typedInFull -and -not $UsedSwitchLookup.ContainsKey('/u')) {
                    $includeSwitch = $false
                }
            }
            '/nh' {
                if ($FormatValue -and $FormatValue.Equals('LIST', [System.StringComparison]::OrdinalIgnoreCase)) {
                    $includeSwitch = $false
                }
            }
            '/?' {
                if ($UsedSwitchLookup.Count -gt 0) {
                    $includeSwitch = $false
                }
            }
        }

        if (-not $includeSwitch) {
            continue
        }

        if (-not [string]::IsNullOrWhiteSpace($CurrentWord) -and
            -not $switchText.StartsWith($CurrentWord, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $toolTip = $script:SysteminfoCompletionCatalog.SwitchInfo[$key].Description
        $results.Add((New-SysteminfoCompletionResult -CompletionText $switchText -ResultType 'ParameterName' -ToolTip $toolTip))
    }

    @($results.ToArray())
}

function Get-SysteminfoTerminalCompletions {
    param([string]$CurrentWord)

    $completionText = if ([string]::IsNullOrEmpty($CurrentWord)) { ' ' } else { $CurrentWord }
    @(
        New-SysteminfoCompletionResult `
            -CompletionText $completionText `
            -ResultType 'ParameterValue' `
            -ToolTip 'No further arguments are valid after /?.'
    )
}

function Complete-Systeminfo {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    Initialize-SysteminfoCompletionCatalog

    # Settled words are the elements that end before the cursor, read by the value systeminfo
    # receives ("LIST" is LIST); nothing is evaluated. The active word is the element under
    # the cursor, cut at the cursor, so text right of the cursor never feeds the state.
    $tokensBeforeCurrent = New-Object System.Collections.Generic.List[string]
    $currentWord = ''
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.EndOffset -lt $cursorPosition) {
            $value = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $extent.Text }
            $tokensBeforeCurrent.Add($value)
            continue
        }

        if ($extent.StartOffset -lt $cursorPosition) {
            $currentWord = $extent.Text.Substring(0, $cursorPosition - $extent.StartOffset)
        }

        break
    }

    $state = Get-SysteminfoCommandState -TokensBeforeCurrent $tokensBeforeCurrent.ToArray()
    $usedSwitchLookup = $state.UsedSwitchLookup

    if ($usedSwitchLookup.ContainsKey('/?')) {
        return @(Get-SysteminfoTerminalCompletions -CurrentWord $currentWord)
    }

    if ($state.ValueContext -eq '/p' -and
        -not [string]::IsNullOrEmpty($currentWord) -and
        $currentWord.StartsWith('/')) {
        return @(Get-SysteminfoSwitchCompletions -CurrentWord $currentWord -UsedSwitchLookup $usedSwitchLookup -FormatValue $state.FormatValue)
    }

    # Placeholders such as <computer-name> are not valid arguments, so only real values are
    # inserted. A slot with nothing to offer returns $null, which PowerShell reads as handled
    # with no completions, so its filename fallback does not run.
    switch ($state.ValueContext) {
        '/s' {
            return @(Get-SysteminfoPlaceholderValueCompletions -CurrentWord $currentWord -Candidates @('localhost', '\\localhost') -GenericToolTip 'Remote computer name or IP address.')
        }
        '/u' {
            $userResults = @(Get-SysteminfoPlaceholderValueCompletions -CurrentWord $currentWord -Candidates @() -GenericToolTip 'User name in [domain\]user form.')
            if ($userResults.Count -eq 0) {
                return $null
            }

            return $userResults
        }
        '/p' {
            # A typed password is never echoed into the menu or the completion text.
            return $null
        }
        '/fo' {
            $formatResults = @(Get-SysteminfoFormatCompletions -CurrentWord $currentWord -NoHeaderAlreadySpecified:$usedSwitchLookup.ContainsKey('/nh'))
            if ($formatResults.Count -eq 0) {
                return $null
            }

            return $formatResults
        }
    }

    if ([string]::IsNullOrWhiteSpace($currentWord) -or $currentWord.StartsWith('/')) {
        return @(Get-SysteminfoSwitchCompletions -CurrentWord $currentWord -UsedSwitchLookup $usedSwitchLookup -FormatValue $state.FormatValue)
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName 'systeminfo', 'systeminfo.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-Systeminfo -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
