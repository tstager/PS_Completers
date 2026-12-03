# whoami tab completion for PowerShell
# Static-first native completer for whoami with runtime-shaped mode tracking.

Set-StrictMode -Version 2.0

function Get-WhoamiCompletionCatalog {
    if (-not (Get-Variable -Name WhoamiCompletionCatalog -Scope Script -ErrorAction Ignore)) {
        $script:WhoamiCompletionCatalog = @{
            Initialized      = $false
            SwitchOrder      = @('/UPN', '/FQDN', '/LOGONID', '/USER', '/GROUPS', '/CLAIMS', '/PRIV', '/ALL', '/FO', '/NH', '/?')
            SwitchInfo       = @{}
            FormatValues     = @('TABLE', 'LIST', 'CSV')
            IdentitySwitches = @('/UPN', '/FQDN', '/LOGONID')
            DetailSwitches   = @('/USER', '/GROUPS', '/CLAIMS', '/PRIV')
        }
    }

    $script:WhoamiCompletionCatalog
}

function New-WhoamiCompletionResult {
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

function Get-WhoamiStaticSwitchCatalog {
    [ordered]@{
        '/UPN' = 'Displays the user name in User Principal Name (UPN) format.'
        '/FQDN' = 'Displays the user name in Fully Qualified Distinguished Name (FQDN) format.'
        '/LOGONID' = 'Displays the logon ID of the current user.'
        '/USER' = 'Displays the current user and SID.'
        '/GROUPS' = 'Displays group membership, attributes, and SIDs.'
        '/CLAIMS' = 'Displays current user claims.'
        '/PRIV' = 'Displays the current user''s security privileges.'
        '/ALL' = 'Displays user, group, claim, privilege, and SID information.'
        '/FO' = 'Specifies the output format. Valid values: TABLE, LIST, CSV.'
        '/NH' = 'Suppresses the column header. Valid only for TABLE and CSV output.'
        '/?' = 'Displays whoami help.'
    }
}

function Initialize-WhoamiCompletionCatalog {
    $catalog = Get-WhoamiCompletionCatalog
    if ($catalog.Initialized) {
        return
    }

    $catalog.SwitchInfo = @{}
    foreach ($entry in (Get-WhoamiStaticSwitchCatalog).GetEnumerator()) {
        $catalog.SwitchInfo[$entry.Key] = $entry.Value
    }

    $catalog.GnuBuildByCommand = @{}
    $catalog.Initialized = $true
}

function Test-WhoamiWindowsDirectory {
    # The Windows build lives in the system directories: System32, SysWOW64 (the 32-bit
    # copy) and Sysnative (System32 seen from a 32-bit process).
    param([string]$Path)

    $directory = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($Path))
    foreach ($name in @('System32', 'SysWOW64', 'Sysnative')) {
        if ($directory.Equals((Join-Path -Path $env:SystemRoot -ChildPath $name), [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    $false
}

function Test-WhoamiGnuBuild {
    # 'whoami' can resolve to GNU coreutils whoami (Git for Windows puts it ahead of
    # System32 on PATH); that build takes only --help and --version and rejects every
    # Windows slash switch. The build is the application the command line names, and it
    # is the Windows one when it sits in a Windows system directory. A bare name is looked
    # up on PATH once per session. An explicit path is judged from its text alone (made
    # absolute against the current location), so a typed share path is never touched.
    param([System.Management.Automation.Language.CommandAst]$CommandAst)

    $catalog = Get-WhoamiCompletionCatalog
    $nameElement = $CommandAst.CommandElements[0]
    $invokedName = if ($nameElement -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $nameElement.Value } else { $nameElement.Extent.Text }
    if ($invokedName -match '[\\/]') {
        if ([System.IO.Path]::IsPathFullyQualified($invokedName)) {
            return -not (Test-WhoamiWindowsDirectory -Path $invokedName)
        }

        $provider = $null
        $drive = $null
        try {
            $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($invokedName, [ref]$provider, [ref]$drive)
        } catch {
            return $false
        }

        return $provider.Name -eq 'FileSystem' -and -not (Test-WhoamiWindowsDirectory -Path $fullPath)
    }

    if (-not $catalog.GnuBuildByCommand.ContainsKey($invokedName)) {
        $resolved = Get-Command -Name $invokedName -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        $catalog.GnuBuildByCommand[$invokedName] = [bool]($resolved -and $resolved.Source -and -not (Test-WhoamiWindowsDirectory -Path $resolved.Source))
    }

    $catalog.GnuBuildByCommand[$invokedName]
}

function Get-WhoamiGnuCompletions {
    param([string]$CurrentWord)

    $options = [ordered]@{
        '--help'    = 'Display GNU whoami help and exit.'
        '--version' = 'Output version information and exit.'
    }

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($entry in $options.GetEnumerator()) {
        if (-not [string]::IsNullOrWhiteSpace($CurrentWord) -and
            -not $entry.Key.StartsWith($CurrentWord, [System.StringComparison]::Ordinal)) {
            continue
        }

        $results.Add((New-WhoamiCompletionResult -CompletionText $entry.Key -ResultType 'ParameterName' -ToolTip $entry.Value))
    }

    @($results.ToArray())
}

function Get-WhoamiCurrentToken {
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

    $parts = @([regex]::Matches($prefix, '"[^"]*"|\S+') | ForEach-Object { $_.Value })
    if ($parts.Count -gt 0) {
        return $parts[-1]
    }

    $Fallback
}

function Remove-WhoamiOuterQuotes {
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    if ($Value.Length -ge 2 -and $Value.StartsWith('"') -and $Value.EndsWith('"')) {
        return $Value.Substring(1, $Value.Length - 2)
    }

    $Value.TrimStart('"')
}

function Get-WhoamiCommandState {
    param([string[]]$TokensBeforeCurrent)

    $catalog = Get-WhoamiCompletionCatalog
    $usedSwitchLookup = @{}
    $detailSwitchesUsed = New-Object System.Collections.Generic.List[string]
    $identityModeSwitch = $null
    $formatValue = $null
    $valueContext = $null

    for ($i = 0; $i -lt $TokensBeforeCurrent.Count; $i++) {
        $cleanToken = Remove-WhoamiOuterQuotes -Value $TokensBeforeCurrent[$i]
        if ([string]::IsNullOrWhiteSpace($cleanToken)) {
            continue
        }

        $switchKey = $cleanToken.ToUpperInvariant()
        if (-not $switchKey.StartsWith('/')) {
            continue
        }

        if ($switchKey -eq '/FO') {
            $usedSwitchLookup['/FO'] = $true
            if ($i + 1 -lt $TokensBeforeCurrent.Count) {
                $nextToken = Remove-WhoamiOuterQuotes -Value $TokensBeforeCurrent[$i + 1]
                if (-not [string]::IsNullOrWhiteSpace($nextToken) -and -not $nextToken.StartsWith('/')) {
                    $formatValue = $nextToken
                    $i++
                    continue
                }
            }
            continue
        }

        $usedSwitchLookup[$switchKey] = $true

        if (-not $identityModeSwitch -and $catalog.IdentitySwitches -contains $switchKey) {
            $identityModeSwitch = $switchKey
        }

        if ($catalog.DetailSwitches -contains $switchKey) {
            $detailSwitchesUsed.Add($switchKey)
        }
    }

    $hasAllMode = $usedSwitchLookup.ContainsKey('/ALL')
    $hasDetailMode = $detailSwitchesUsed.Count -gt 0
    $hasReportPrelude = $hasAllMode -or $hasDetailMode -or $usedSwitchLookup.ContainsKey('/FO') -or $usedSwitchLookup.ContainsKey('/NH')
    if ($TokensBeforeCurrent.Count -gt 0) {
        $lastToken = Remove-WhoamiOuterQuotes -Value $TokensBeforeCurrent[-1]
        if ($lastToken.ToUpperInvariant() -eq '/FO') {
            $valueContext = '/FO'
        }
    }

    [pscustomobject]@{
        UsedSwitchLookup  = $usedSwitchLookup
        ValueContext      = $valueContext
        FormatValue       = $formatValue
        IdentityModeSwitch = $identityModeSwitch
        DetailSwitchesUsed = @($detailSwitchesUsed)
        HasAllMode        = $hasAllMode
        HasDetailMode     = $hasDetailMode
        HasReportPrelude  = $hasReportPrelude
    }
}

function Get-WhoamiFormatCompletions {
    param(
        [string]$CurrentWord,
        [string]$TypedWord,
        [bool]$NoHeaderAlreadySpecified
    )

    $catalog = Get-WhoamiCompletionCatalog
    $typedValue = Remove-WhoamiOuterQuotes -Value $CurrentWord
    $allowedValues = if ($NoHeaderAlreadySpecified) {
        @('TABLE', 'CSV')
    } else {
        @($catalog.FormatValues)
    }

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($value in $allowedValues) {
        if (-not [string]::IsNullOrWhiteSpace($typedValue) -and
            -not $value.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $results.Add((New-WhoamiCompletionResult -CompletionText $value -ResultType 'ParameterValue' -ToolTip 'Output format.'))
    }

    # An unknown value is kept as typed: the whole word, since that is what is replaced.
    if ($results.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($TypedWord)) {
        $results.Add((New-WhoamiCompletionResult -CompletionText $TypedWord -ResultType 'ParameterValue' -ToolTip 'Output format.'))
    }

    @($results.ToArray())
}

function Get-WhoamiTerminalCompletions {
    param(
        [string]$CurrentWord,
        [string]$ToolTip
    )

    # Nothing further is valid here. Typed text is echoed back unchanged so an
    # accepted completion never rewrites it, and an empty word gets no result
    # rather than a literal space that would be inserted.
    if ([string]::IsNullOrEmpty($CurrentWord)) {
        return @()
    }

    @(
        New-WhoamiCompletionResult -CompletionText $CurrentWord -ResultType 'ParameterValue' -ToolTip $ToolTip
    )
}

function Get-WhoamiSwitchCompletions {
    param(
        [string]$CurrentWord,
        [pscustomobject]$State
    )

    $catalog = Get-WhoamiCompletionCatalog
    $results = New-Object System.Collections.Generic.List[object]

    foreach ($switchText in $catalog.SwitchOrder) {
        $key = $switchText.ToUpperInvariant()
        $explicitRequest = -not [string]::IsNullOrWhiteSpace($CurrentWord) -and
            $switchText.StartsWith($CurrentWord, [System.StringComparison]::OrdinalIgnoreCase)
        $includeSwitch = $false

        if ($State.UsedSwitchLookup.ContainsKey($key)) {
            continue
        }

        switch ($key) {
            '/?' {
                $includeSwitch = $State.UsedSwitchLookup.Count -eq 0
            }
            '/UPN' { $includeSwitch = -not $State.HasReportPrelude -and -not $State.IdentityModeSwitch }
            '/FQDN' { $includeSwitch = -not $State.HasReportPrelude -and -not $State.IdentityModeSwitch }
            '/LOGONID' { $includeSwitch = -not $State.HasReportPrelude -and -not $State.IdentityModeSwitch }
            '/USER' { $includeSwitch = -not $State.HasAllMode -and -not $State.IdentityModeSwitch }
            '/GROUPS' { $includeSwitch = -not $State.HasAllMode -and -not $State.IdentityModeSwitch }
            '/CLAIMS' { $includeSwitch = -not $State.HasAllMode -and -not $State.IdentityModeSwitch }
            '/PRIV' { $includeSwitch = -not $State.HasAllMode -and -not $State.IdentityModeSwitch }
            '/ALL' { $includeSwitch = -not $State.HasDetailMode -and -not $State.IdentityModeSwitch }
            '/FO' {
                $includeSwitch = -not $State.IdentityModeSwitch -and ($State.HasReportPrelude -or $explicitRequest)
            }
            '/NH' {
                $includeSwitch = -not $State.IdentityModeSwitch -and
                    -not ($State.FormatValue -and $State.FormatValue.Equals('LIST', [System.StringComparison]::OrdinalIgnoreCase)) -and
                    ($State.HasReportPrelude -or $explicitRequest)
            }
        }

        if (-not $includeSwitch) {
            continue
        }

        if (-not [string]::IsNullOrWhiteSpace($CurrentWord) -and -not $explicitRequest) {
            continue
        }

        $results.Add((New-WhoamiCompletionResult -CompletionText $switchText -ResultType 'ParameterName' -ToolTip $catalog.SwitchInfo[$key]))
    }

    @($results.ToArray())
}

function Complete-Whoami {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    Initialize-WhoamiCompletionCatalog

    # Tokens are split at the cursor rather than at the end of the line, so a
    # cursor inside an earlier token completes that token and ignores the rest.
    $line = $commandAst.ToString()
    $currentWord = if ($cursorPosition -gt $commandAst.Extent.EndOffset) {
        ''
    } else {
        Get-WhoamiCurrentToken -Line $line -CursorPosition ($cursorPosition - $commandAst.Extent.StartOffset) -Fallback $wordToComplete
    }

    # Settled words are read by the argument whoami receives, so a quoted '/UPN' is the
    # same switch as the bare spelling.
    $tokensBeforeCurrent = @(
        $commandAst.CommandElements |
            Select-Object -Skip 1 |
            Where-Object { $_.Extent.EndOffset -lt $cursorPosition } |
            ForEach-Object {
                if ($_ -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $_.Value } else { $_.Extent.Text }
            }
    )

    # PowerShell replaces the whole word under the cursor, so text that is kept unchanged
    # is the whole word, including any part right of the cursor.
    $typedWord = ''
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $element.Extent.EndOffset) {
            $typedWord = $element.Extent.Text
        }
    }

    if (Test-WhoamiGnuBuild -CommandAst $commandAst) {
        return @(Get-WhoamiGnuCompletions -CurrentWord $currentWord)
    }

    $state = Get-WhoamiCommandState -TokensBeforeCurrent $tokensBeforeCurrent

    if ($state.UsedSwitchLookup.ContainsKey('/?')) {
        return @(Get-WhoamiTerminalCompletions -CurrentWord $typedWord -ToolTip 'No further arguments are valid after /?.')
    }

    if ($state.IdentityModeSwitch) {
        return @(Get-WhoamiTerminalCompletions -CurrentWord $typedWord -ToolTip 'No further arguments are valid after an identity-format switch.')
    }

    if ($state.ValueContext -eq '/FO') {
        return @(Get-WhoamiFormatCompletions -CurrentWord $currentWord -TypedWord $typedWord -NoHeaderAlreadySpecified:$state.UsedSwitchLookup.ContainsKey('/NH'))
    }

    if ([string]::IsNullOrWhiteSpace($currentWord) -or $currentWord.StartsWith('/')) {
        $switchResults = @(Get-WhoamiSwitchCompletions -CurrentWord $currentWord -State $state)
        if ($switchResults.Count -gt 0) {
            return $switchResults
        }

        if ($state.HasAllMode -or $state.HasDetailMode -or $state.HasReportPrelude) {
            return @(Get-WhoamiTerminalCompletions -CurrentWord $typedWord -ToolTip 'No further arguments are valid for the current whoami mode.')
        }
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName 'whoami', 'whoami.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-Whoami -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
