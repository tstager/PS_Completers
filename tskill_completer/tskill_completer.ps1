# tskill.exe tab completion for PowerShell
# Provides lightweight native argument completion for process targets and documented switches.
# Usage: . .\tskill_completer.ps1

Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name TskillCompletionCatalog -Scope Script -ErrorAction Ignore)) {
    $script:TskillCompletionCatalog = @{
        SwitchTokens             = @('/SERVER:', '/ID:', '/A', '/V', '/?')
        ProcessEntries           = @()
        ProcessCacheUpdated      = $null
        ProcessCacheTtlSeconds   = 2
        SessionIds               = @()
        SessionCacheUpdated      = $null
        SessionCacheTtlSeconds   = 20
        ServerNames              = @()
        ServerCacheUpdated       = $null
        ServerCacheTtlSeconds    = 20
    }
}

function Test-TskillCommandAvailable {
    if (Get-Command -Name tskill.exe -ErrorAction SilentlyContinue) {
        return $true
    }

    if (Get-Command -Name tskill -ErrorAction SilentlyContinue) {
        return $true
    }

    $false
}

function New-TskillCompletionResult {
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

function Get-TskillElementValue {
    # The argument tskill receives for a settled element: a quoted or escaped constant by its
    # value, anything else by its source text. Nothing is evaluated.
    param([System.Management.Automation.Language.Ast]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Element.Value
    }

    $Element.Extent.Text
}

function ConvertFrom-TskillTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic), or a bare
    # word with backtick escapes, is read by the PowerShell tokenizer, which drops the quotes
    # and undoes the escapes without evaluating anything. A word that does not read as one
    # string (a variable such as $x`y) is kept as typed.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]' -and -not $Value.Contains('`')) {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    if ($tokens[0] -isnot [System.Management.Automation.Language.StringToken]) {
        return $Value
    }

    [string]$tokens[0].Value
}

function ConvertTo-TskillQuotedValue {
    # Renders a value as one literal PowerShell argument: bare when safe and no quote was
    # typed, otherwise in the quote the user typed (single by default). Whitespace and the
    # argument-mode metacharacters ($, backtick, ;, |, #, parentheses, braces, quotes and the
    # typographic quotes) would split or change a bare word.
    param(
        [string]$Value,
        [string]$QuoteChar = ''
    )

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

function Update-TskillProcessCache {
    $lastUpdated = $script:TskillCompletionCatalog.ProcessCacheUpdated
    if ($null -ne $lastUpdated) {
        $cacheAge = (Get-Date) - $lastUpdated
        if ($cacheAge.TotalSeconds -lt $script:TskillCompletionCatalog.ProcessCacheTtlSeconds) {
            return
        }
    }

    $nameSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $idSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $processNames = [System.Collections.Generic.List[string]]::new()
    $processIds = [System.Collections.Generic.List[int]]::new()

    foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
        if ($process.ProcessName -and $nameSet.Add($process.ProcessName)) {
            $processNames.Add($process.ProcessName)
        }

        $processIdText = [string]$process.Id
        if ($processIdText -and $idSet.Add($processIdText)) {
            $processIds.Add($process.Id)
        }
    }

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($processName in @($processNames | Sort-Object)) {
        $entries.Add([pscustomobject]@{
                CompletionText = $processName
                ResultType     = 'ParameterValue'
                ToolTip        = "Process name $processName"
            })
    }

    foreach ($processId in @($processIds | Sort-Object)) {
        $processIdText = [string]$processId
        $entries.Add([pscustomobject]@{
                CompletionText = $processIdText
                ResultType     = 'ParameterValue'
                ToolTip        = "Process ID $processIdText"
            })
    }

    $script:TskillCompletionCatalog.ProcessEntries = @($entries)
    $script:TskillCompletionCatalog.ProcessCacheUpdated = Get-Date
}

function Update-TskillSessionIdCache {
    $lastUpdated = $script:TskillCompletionCatalog.SessionCacheUpdated
    if ($null -ne $lastUpdated) {
        $cacheAge = (Get-Date) - $lastUpdated
        if ($cacheAge.TotalSeconds -lt $script:TskillCompletionCatalog.SessionCacheTtlSeconds) {
            return
        }
    }

    $lines = @()
    if (Get-Command -Name qwinsta.exe -ErrorAction SilentlyContinue) {
        $lines = @(& qwinsta.exe 2>$null)
    } elseif (Get-Command -Name query.exe -ErrorAction SilentlyContinue) {
        $lines = @(& query.exe session 2>$null)
    }

    $sessionIds = foreach ($line in $lines) {
        foreach ($match in [regex]::Matches(
                $line,
                '(?<=\s)(\d+)(?=\s+(?:Active|Disc|Conn|Listen|Idle|Down|Reset|Init|Disconnected)\b)'
            )) {
            $match.Groups[1].Value
        }
    }

    $script:TskillCompletionCatalog.SessionIds = @($sessionIds | Sort-Object -Unique)
    $script:TskillCompletionCatalog.SessionCacheUpdated = Get-Date
}

function Get-TskillExpectedInlineValueOption {
    param([string]$CurrentWord)

    if ([string]::IsNullOrEmpty($CurrentWord)) {
        return $null
    }

    if ($CurrentWord.StartsWith('/ID:', [System.StringComparison]::OrdinalIgnoreCase)) {
        return '/ID:'
    }

    if ($CurrentWord.StartsWith('/SERVER:', [System.StringComparison]::OrdinalIgnoreCase)) {
        return '/SERVER:'
    }

    $null
}

function Get-TskillProcessCompletions {
    param([string]$CurrentWord)

    Update-TskillProcessCache

    # The typed word is matched by its value; each name is inserted as one literal argument
    # (quoted when it holds whitespace or a metacharacter) and listed raw.
    $prefix = ConvertFrom-TskillTypedWord -Value $CurrentWord
    $quoteChar = if ($CurrentWord -match '^[''"\u2018-\u201E]') { $CurrentWord.Substring(0, 1) } else { '' }
    $script:TskillCompletionCatalog.ProcessEntries |
        Where-Object { $_.CompletionText -like ([System.Management.Automation.WildcardPattern]::Escape($prefix) + '*') } |
        ForEach-Object {
            New-TskillCompletionResult -CompletionText (ConvertTo-TskillQuotedValue -Value $_.CompletionText -QuoteChar $quoteChar) -ListItemText $_.CompletionText -ResultType $_.ResultType -ToolTip $_.ToolTip
        }
}

function Get-TskillSessionIdCompletions {
    param([string]$CurrentWord)

    Update-TskillSessionIdCache

    $typedValue = $CurrentWord.Substring(4)
    $script:TskillCompletionCatalog.SessionIds |
        Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($typedValue) + '*') } |
        ForEach-Object {
            $completionText = "/ID:$_"
            New-TskillCompletionResult -CompletionText $completionText -ResultType 'ParameterValue' -ToolTip "Session ID $_"
        }
}

function Update-TskillServerNameCache {
    $lastUpdated = $script:TskillCompletionCatalog.ServerCacheUpdated
    if ($null -ne $lastUpdated) {
        $cacheAge = (Get-Date) - $lastUpdated
        if ($cacheAge.TotalSeconds -lt $script:TskillCompletionCatalog.ServerCacheTtlSeconds) {
            return
        }
    }

    $nameSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $serverNames = [System.Collections.Generic.List[string]]::new()
    $candidates = @($env:COMPUTERNAME)
    $rdpServersKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Terminal Server Client\Servers')
    if ($null -ne $rdpServersKey) {
        try {
            $candidates += @($rdpServersKey.GetSubKeyNames())
        } finally {
            $rdpServersKey.Dispose()
        }
    }

    foreach ($candidate in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and $nameSet.Add($candidate)) {
            $serverNames.Add($candidate)
        }
    }

    $script:TskillCompletionCatalog.ServerNames = @($serverNames)
    $script:TskillCompletionCatalog.ServerCacheUpdated = Get-Date
}

function Get-TskillServerValueCompletions {
    param([string]$CurrentWord)

    Update-TskillServerNameCache

    $optionText = $CurrentWord.Substring(0, 8)
    $typedValue = $CurrentWord.Substring(8)
    $script:TskillCompletionCatalog.ServerNames |
        Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($typedValue) + '*') } |
        ForEach-Object {
            $toolTip = if ($_ -eq $env:COMPUTERNAME) { "Server $_ (this computer)" } else { "Server $_ (Remote Desktop history)" }
            New-TskillCompletionResult -CompletionText "$optionText$_" -ResultType 'ParameterValue' -ToolTip $toolTip
        }
}

function Complete-Tskill {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    if (-not (Test-TskillCommandAvailable)) {
        return @()
    }

    # The arguments are the command's own elements after the command name, so a leading '&'
    # or an earlier statement is never read as a target. The current word is the element under
    # the cursor cut at the cursor ('/I^junk' completes '/I').
    $tokensBeforeCurrent = @()
    $currentWord = ''
    $currentElement = ''
    $serverName = $null
    foreach ($element in ($commandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        $isCurrent = $extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $extent.EndOffset
        if ($isCurrent) {
            $currentWord = $extent.Text.Substring(0, $cursorPosition - $extent.StartOffset)
            $currentElement = $extent.Text
            continue
        }

        # The target server decides what a process or session ID means wherever /SERVER:
        # stands on the line, so it is read from both sides of the cursor.
        $value = Get-TskillElementValue -Element $element
        if ($value -match '^/SERVER:(?<name>.+)$') {
            $serverName = $Matches['name']
        }

        if ($extent.EndOffset -lt $cursorPosition) {
            $tokensBeforeCurrent += $value
        }
    }

    # Process names, process IDs and session IDs are host-specific: for another server the
    # local inventory would name unrelated tasks, and that server is never queried on Tab.
    # A typed word is kept as it is; an empty slot gets nothing (a null result, which
    # PowerShell 7.7+ reads as "no completions").
    $remoteServer = $null -ne $serverName -and
        -not ($serverName -in @($env:COMPUTERNAME, 'localhost', '.'))

    $expectedInlineValueOption = Get-TskillExpectedInlineValueOption -CurrentWord $currentWord
    if ($remoteServer -and ($expectedInlineValueOption -eq '/ID:' -or ($null -eq $expectedInlineValueOption -and -not $currentWord.StartsWith('/')))) {
        if ($currentWord.Length -gt 0) {
            return @(New-TskillCompletionResult -CompletionText $currentElement -ResultType 'ParameterValue' -ToolTip "Local processes and sessions are not offered for server $serverName.")
        }

        if ($PSVersionTable.PSVersion -ge [version]'7.7') {
            return $null
        }

        return @()
    }

    switch ($expectedInlineValueOption) {
        '/ID:' {
            return @(Get-TskillSessionIdCompletions -CurrentWord $currentWord)
        }
        '/SERVER:' {
            return @(Get-TskillServerValueCompletions -CurrentWord $currentWord)
        }
    }

    if (-not [string]::IsNullOrEmpty($currentWord) -and $currentWord.StartsWith('/')) {
        return @(
            $script:TskillCompletionCatalog.SwitchTokens |
                Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($currentWord) + '*') } |
                ForEach-Object {
                    New-TskillCompletionResult -CompletionText $_ -ResultType 'ParameterName' -ToolTip $_
                }
        )
    }

    $hasCompletedPositional = $false
    foreach ($token in $tokensBeforeCurrent) {
        if (-not [string]::IsNullOrWhiteSpace($token) -and -not $token.StartsWith('/')) {
            $hasCompletedPositional = $true
            break
        }
    }

    if (-not $hasCompletedPositional) {
        return @(Get-TskillProcessCompletions -CurrentWord $currentWord)
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName @('tskill', 'tskill.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tskill -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
