# pskill.exe tab completion for PowerShell
# Native completer for PsKill with static switches, remote placeholders, and local process hints.

Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name PsKillCompletionCatalog -Scope Script -ErrorAction Ignore)) {
    $script:PsKillCompletionCatalog = @{
        SwitchOrder             = @('-t', '-u', '-p', '-nobanner', '-?', '/?', '--help')
        SwitchInfo              = @{
            '-t'        = 'Kill the process and its descendants.'
            '-u'        = 'Optional user name for remote login.'
            '-p'        = 'Optional password for the remote login.'
            '-nobanner' = 'Do not display the startup banner and copyright message.'
            '-?'        = 'Display pskill help.'
            '/?'        = 'Display pskill help.'
            '--help'    = 'Display pskill help.'
        }
        ProcessEntries          = @()
        ProcessCacheUpdated     = $null
        ProcessCacheTtlSeconds  = 2
        LocalAccounts           = $null
    }
}

function New-PsKillCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType,
        [string]$ToolTip,
        [string]$ListItemText
    )

    if ([string]::IsNullOrWhiteSpace($ToolTip)) {
        $ToolTip = $CompletionText
    }

    if ([string]::IsNullOrWhiteSpace($ListItemText)) {
        $ListItemText = $CompletionText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $ListItemText,
        $ResultType,
        $ToolTip
    )
}

function Get-PsKillCurrentToken {
    param(
        [string]$Line,
        [int]$CursorPosition,
        [string]$Fallback
    )

    if ([string]::IsNullOrWhiteSpace($Line)) {
        return $Fallback
    }

    if ($CursorPosition -gt $Line.Length) {
        return ''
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

function Get-PsKillElementValue {
    # The value PsKill receives for a settled element: a quoted or backtick-escaped constant
    # reads like the bare word. Anything that would need evaluating keeps its source text and
    # is never run.
    param([System.Management.Automation.Language.Ast]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Element.Value
    }

    if ($Element -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -and $Element.NestedExpressions.Count -eq 0) {
        return $Element.Value
    }

    $Element.Extent.Text
}

function Update-PsKillProcessCache {
    $lastUpdated = $script:PsKillCompletionCatalog.ProcessCacheUpdated
    if ($null -ne $lastUpdated) {
        $cacheAge = (Get-Date) - $lastUpdated
        if ($cacheAge.TotalSeconds -lt $script:PsKillCompletionCatalog.ProcessCacheTtlSeconds) {
            return
        }
    }

    $nameSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $idSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $entries = [System.Collections.Generic.List[object]]::new()

    foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
        if ($process.ProcessName -and $nameSet.Add($process.ProcessName)) {
            $entries.Add([pscustomobject]@{
                    CompletionText = $process.ProcessName
                    ResultType     = 'ParameterValue'
                    ToolTip        = "Process name $($process.ProcessName)"
                })
        }

        $processIdText = [string]$process.Id
        if ($processIdText -and $idSet.Add($processIdText)) {
            $entries.Add([pscustomobject]@{
                    CompletionText = $processIdText
                    ResultType     = 'ParameterValue'
                    ToolTip        = "Process ID $processIdText"
                })
        }
    }

    $script:PsKillCompletionCatalog.ProcessEntries = @(
        $entries |
            Sort-Object -Property CompletionText
    )
    $script:PsKillCompletionCatalog.ProcessCacheUpdated = Get-Date
}

function New-PsKillLiteralValueResults {
    param(
        [string]$CurrentValue,
        [string]$Placeholder,
        [string]$ToolTip
    )

    # The '<name>' placeholder is menu text only: '<' is a redirection, so an empty quoted
    # value is inserted for the user to fill in.
    if ([string]::IsNullOrWhiteSpace($CurrentValue)) {
        return @(
            New-PsKillCompletionResult -CompletionText "''" -ListItemText $Placeholder -ResultType 'ParameterValue' -ToolTip $ToolTip
        )
    }

    @(
        New-PsKillCompletionResult -CompletionText $CurrentValue -ResultType 'ParameterValue' -ToolTip $ToolTip
    )
}

function ConvertFrom-PsKillTypedValue {
    param([string]$Value)

    $quote = ''
    $text = [string]$Value
    if ($text.Length -gt 0 -and ($text[0] -eq [char]"'" -or $text[0] -eq [char]'"')) {
        $quote = [string]$text[0]
        $text = $text.Substring(1)
        if ($text.EndsWith($quote)) {
            $text = $text.Substring(0, $text.Length - 1)
        }
    }

    [pscustomobject]@{
        Text  = $text
        Quote = $quote
    }
}

function ConvertTo-PsKillArgument {
    param(
        [string]$Value,
        [string]$Quote
    )

    if ($Quote -eq '"') {
        return '"' + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + '"'
    }

    # A bare value with whitespace, PowerShell syntax or a typographic quote (U+2018-U+201E)
    # would not reach PsKill as one argument, so it is single-quoted.
    if ($Quote -eq "'" -or $Value -match '[\s{}();,|&<>''"`$\u2018-\u201E]' -or $Value -match '^[@#]') {
        return "'" + ($Value -replace "(['\u2018-\u201B])", '$1$1') + "'"
    }

    $Value
}

function Get-PsKillKnownHost {
    # Local, passive sources only: this computer, the logon server and the
    # servers behind persistent mapped drives. Nothing here touches the network.
    $candidates = [System.Collections.Generic.List[string]]::new()
    $candidates.Add([string]$env:COMPUTERNAME)
    $candidates.Add([string]$env:LOGONSERVER)

    $networkKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Network')
    if ($null -ne $networkKey) {
        try {
            foreach ($driveName in $networkKey.GetSubKeyNames()) {
                $driveKey = $networkKey.OpenSubKey($driveName)
                if ($null -eq $driveKey) {
                    continue
                }

                try {
                    $candidates.Add([string]$driveKey.GetValue('RemotePath'))
                } finally {
                    $driveKey.Dispose()
                }
            }
        } finally {
            $networkKey.Dispose()
        }
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $hostNames = [System.Collections.Generic.List[string]]::new()
    foreach ($candidate in $candidates) {
        $hostName = $candidate.TrimStart('\').Split('\')[0]
        if ($hostName -match '^[A-Za-z0-9._-]+$' -and $seen.Add($hostName)) {
            $hostNames.Add('\\' + $hostName)
        }
    }

    @($hostNames.ToArray())
}

function Get-PsKillHostCompletions {
    param([string]$CurrentWord)

    $typedHost = [string]$CurrentWord
    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($hostName in @(Get-PsKillKnownHost)) {
        if ($typedHost.Length -gt 0 -and -not $hostName.StartsWith($typedHost, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $results.Add((New-PsKillCompletionResult -CompletionText $hostName -ResultType 'ParameterValue' -ToolTip "Remote computer $hostName"))
    }

    if ($typedHost.Length -le 2) {
        $results.Add((New-PsKillCompletionResult -CompletionText '\\computer' -ResultType 'ParameterValue' -ToolTip 'Remote computer placeholder.'))
    }

    if ($results.Count -eq 0) {
        # Keep the typed host as a no-op: an empty answer hands '\\host' to
        # PowerShell's UNC fallback, which goes to the network for share names.
        $results.Add((New-PsKillCompletionResult -CompletionText $typedHost -ResultType 'ParameterValue' -ToolTip 'Remote computer.'))
    }

    @($results.ToArray())
}

function Get-PsKillLocalAccount {
    if ($null -ne $script:PsKillCompletionCatalog['LocalAccounts']) {
        return @($script:PsKillCompletionCatalog['LocalAccounts'])
    }

    $names = [System.Collections.Generic.List[string]]::new()
    $errorCountBefore = $Error.Count
    try {
        # The local SAM through ADSI: a fraction of Get-LocalUser's module-load cost.
        $computer = [ADSI]('WinNT://' + $env:COMPUTERNAME + ',computer')
        $null = $computer.Children.SchemaFilter.Add('user')
        foreach ($entry in $computer.Children) {
            # 0x2 is ADS_UF_ACCOUNTDISABLE.
            if (-not ([int]$entry.Properties['UserFlags'].Value -band 2)) {
                $names.Add([string]$entry.Name)
            }
        }
    } catch {
        Write-Debug ('pskill completer: cannot list local accounts: ' + $_.Exception.Message)
    } finally {
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }
    }

    $script:PsKillCompletionCatalog['LocalAccounts'] = @($names.ToArray())
    @($script:PsKillCompletionCatalog['LocalAccounts'])
}

function Get-PsKillUserCompletions {
    param([string]$CurrentWord)

    $typed = ConvertFrom-PsKillTypedValue -Value $CurrentWord
    $candidates = [System.Collections.Generic.List[string]]::new()
    $candidates.Add([string]$env:USERNAME)
    if (-not [string]::IsNullOrEmpty($env:USERDOMAIN) -and -not [string]::IsNullOrEmpty($env:USERNAME)) {
        $candidates.Add($env:USERDOMAIN + '\' + $env:USERNAME)
    }

    foreach ($accountName in @(Get-PsKillLocalAccount)) {
        $candidates.Add($accountName)
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($userName in $candidates) {
        if ([string]::IsNullOrWhiteSpace($userName) -or -not $seen.Add($userName)) {
            continue
        }

        if ($typed.Text.Length -gt 0 -and -not $userName.StartsWith($typed.Text, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $results.Add((New-PsKillCompletionResult -CompletionText (ConvertTo-PsKillArgument -Value $userName -Quote $typed.Quote) -ResultType 'ParameterValue' -ToolTip "User name $userName"))
    }

    if ([string]::IsNullOrWhiteSpace($CurrentWord)) {
        $results.AddRange(@(New-PsKillLiteralValueResults -CurrentValue '' -Placeholder '<username>' -ToolTip 'Remote user name.'))
    }

    if ($results.Count -eq 0) {
        return @(New-PsKillLiteralValueResults -CurrentValue $CurrentWord -Placeholder '<username>' -ToolTip 'Remote user name.')
    }

    @($results.ToArray())
}

function Get-PsKillProcessCompletions {
    param([string]$CurrentWord)

    Update-PsKillProcessCache

    # Each name is inserted as one literal argument ('Alpha Process'), in the quote the user
    # typed; the raw name stays the list text.
    $typed = ConvertFrom-PsKillTypedValue -Value $CurrentWord
    $results = $script:PsKillCompletionCatalog.ProcessEntries |
        Where-Object {
            [string]::IsNullOrWhiteSpace($typed.Text) -or $_.CompletionText.StartsWith($typed.Text, [System.StringComparison]::OrdinalIgnoreCase)
        } |
        ForEach-Object {
            New-PsKillCompletionResult -CompletionText (ConvertTo-PsKillArgument -Value $_.CompletionText -Quote $typed.Quote) -ListItemText $_.CompletionText -ResultType $_.ResultType -ToolTip $_.ToolTip
        }

    if (@($results).Count -gt 0) {
        return @($results)
    }

    @(New-PsKillLiteralValueResults -CurrentValue $CurrentWord -Placeholder '<process-or-pid>' -ToolTip 'Process name or PID.')
}

function Get-PsKillCommandState {
    param([object[]]$TokensBeforeCurrent)

    $TokensBeforeCurrent = @($TokensBeforeCurrent)

    $usedSwitchLookup = @{}
    $valueContext = $null
    $remoteTarget = $null
    $remoteUser = $null
    $remotePassword = $null
    $processTarget = $null
    $helpRequested = $false

    for ($index = 0; $index -lt $TokensBeforeCurrent.Count; $index++) {
        $token = [string]$TokensBeforeCurrent[$index]
        if ([string]::IsNullOrWhiteSpace($token)) {
            continue
        }

        $lookup = $token.ToLowerInvariant()

        if ($lookup -in @('-?', '/?', '--help')) {
            $helpRequested = $true
            $usedSwitchLookup[$lookup] = $true
            continue
        }

        if ($lookup -in @('-u', '-p')) {
            $usedSwitchLookup[$lookup] = $true
            if ($index -eq ($TokensBeforeCurrent.Count - 1)) {
                $valueContext = $lookup
                break
            }

            if ($lookup -eq '-u') {
                $remoteUser = [string]$TokensBeforeCurrent[$index + 1]
            } else {
                $remotePassword = [string]$TokensBeforeCurrent[$index + 1]
            }

            $index++
            continue
        }

        if ($lookup.StartsWith('-')) {
            $usedSwitchLookup[$lookup] = $true
            continue
        }

        if (-not $remoteTarget -and $token.StartsWith('\\')) {
            $remoteTarget = $token
            continue
        }

        if (-not $processTarget) {
            $processTarget = $token
        }
    }

    [pscustomobject]@{
        UsedSwitchLookup = $usedSwitchLookup
        ValueContext     = $valueContext
        RemoteTarget     = $remoteTarget
        RemoteUser       = $remoteUser
        RemotePassword   = $remotePassword
        ProcessTarget    = $processTarget
        HelpRequested    = $helpRequested
    }
}

function Get-PsKillSwitchCompletions {
    param(
        [string]$CurrentWord,
        [pscustomobject]$State,
        [bool]$NoArgumentsYet
    )

    $prefix = if ([string]::IsNullOrWhiteSpace($CurrentWord)) { '' } else { $CurrentWord }
    $results = [System.Collections.Generic.List[object]]::new()

    foreach ($token in $script:PsKillCompletionCatalog.SwitchOrder) {
        if (-not [string]::IsNullOrWhiteSpace($prefix) -and
            -not $token.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        if ($token -in @('-?', '/?', '--help')) {
            if (-not $NoArgumentsYet) {
                continue
            }
        } elseif ($State.UsedSwitchLookup.ContainsKey($token)) {
            continue
        }

        $results.Add((New-PsKillCompletionResult -CompletionText $token -ResultType 'ParameterName' -ToolTip $script:PsKillCompletionCatalog.SwitchInfo[$token]))
    }

    @($results.ToArray())
}

function Complete-PsKill {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $line = $commandAst.ToString()
    $currentWord = if ([string]::IsNullOrEmpty($wordToComplete)) {
        Get-PsKillCurrentToken -Line $line -CursorPosition ($cursorPosition - $commandAst.Extent.StartOffset) -Fallback $wordToComplete
    } else {
        $wordToComplete
    }

    # Settled words are the elements that end before the word under the cursor, read by the
    # value PsKill receives, so a quoted '\\host' or "-u" counts like the bare word. The
    # list is collected directly, so no words leaves it truly empty.
    $settled = [System.Collections.Generic.List[object]]::new()
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $cursorPosition) {
            break
        }

        $settled.Add((Get-PsKillElementValue -Element $element))
    }
    $tokensBeforeCurrent = $settled.ToArray()

    $state = Get-PsKillCommandState -TokensBeforeCurrent $tokensBeforeCurrent

    # Help ends the command line: PsKill prints usage and ignores the rest. $null is a handled
    # answer with no completions, so PowerShell's file fallback does not run either.
    if ($state.HelpRequested) {
        return $null
    }

    switch ($state.ValueContext) {
        '-u' {
            return @(Get-PsKillUserCompletions -CurrentWord $currentWord)
        }
        '-p' {
            # A password is never offered, inserted or echoed, typed or not; $null is a handled
            # answer with no completions, so PowerShell's file fallback does not run either.
            return $null
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($currentWord) -and $currentWord.StartsWith('\\')) {
        return @(Get-PsKillHostCompletions -CurrentWord $currentWord)
    }

    if (-not [string]::IsNullOrWhiteSpace($currentWord) -and $currentWord.StartsWith('-')) {
        return @(Get-PsKillSwitchCompletions -CurrentWord $currentWord -State $state -NoArgumentsYet:($tokensBeforeCurrent.Count -eq 0))
    }

    if ([string]::IsNullOrWhiteSpace($currentWord)) {
        $results = [System.Collections.Generic.List[object]]::new()
        foreach ($item in @(Get-PsKillSwitchCompletions -CurrentWord $currentWord -State $state -NoArgumentsYet:($tokensBeforeCurrent.Count -eq 0))) {
            $results.Add($item)
        }

        if (-not $state.ProcessTarget) {
            if ($state.RemoteTarget) {
                $results.AddRange(@(New-PsKillLiteralValueResults -CurrentValue '' -Placeholder '<process-or-pid>' -ToolTip 'Remote process name or PID.'))
            } else {
                foreach ($item in @(Get-PsKillHostCompletions -CurrentWord '')) {
                    $results.Add($item)
                }

                foreach ($item in @(Get-PsKillProcessCompletions -CurrentWord '')) {
                    $results.Add($item)
                }
            }
        }

        return @($results.ToArray())
    }

    if (-not $state.ProcessTarget) {
        if ($state.RemoteTarget) {
            return @(
                New-PsKillLiteralValueResults -CurrentValue $currentWord -Placeholder '<process-or-pid>' -ToolTip 'Remote process name or PID.'
            )
        }

        return @(Get-PsKillProcessCompletions -CurrentWord $currentWord)
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName @('pskill', 'pskill.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $results = @(Complete-PsKill -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition)
    # An empty answer hands the word to PowerShell's file completion, which enumerates a UNC word
    # (\\host\share or //host/share, bare or FileSystem::-qualified) on the network; $null is a
    # handled answer that stops it.
    if ($results.Count -eq 0 -and [string]$wordToComplete -match '^[''"]?@?((Microsoft\.PowerShell\.Core\\)?FileSystem::)?[\\/]{2}') {
        return $null
    }

    $results
}
