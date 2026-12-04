# listdlls.exe tab completion for PowerShell
# Static-first native completer for Sysinternals Listdlls with safe help parsing and local process hints.

Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name ListdllsCompletionCatalog -Scope Script -ErrorAction Ignore)) {
    $script:ListdllsCompletionCatalog = @{
        Initialized             = $false
        SwitchOrder             = @('-r', '-v', '-u', '-d', '-accepteula', '-nobanner', '-?', '/?', '--help')
        SwitchInfo              = @{}
        ProcessEntries          = @()
        ProcessCacheUpdated     = $null
        ProcessCacheTtlSeconds  = 15
        DllPlaceholder          = '<dll-name>'
        DllEntries              = @()
        DllCacheUpdated         = $null
        DllCacheTtlSeconds      = 300
        QuotePattern            = '[\s{}();,|&<>''"`$\u2018-\u201E]|^[@#\u2013-\u2015-]'
    }
}

function New-ListdllsCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType,
        [string]$ToolTip,
        [string]$ListItemText
    )

    if ([string]::IsNullOrWhiteSpace($ToolTip)) {
        $ToolTip = $CompletionText
    }

    if ([string]::IsNullOrEmpty($ListItemText)) {
        $ListItemText = $CompletionText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $ListItemText,
        $ResultType,
        $ToolTip
    )
}

function Remove-ListdllsOuterQuotes {
    # The value of a typed word: the tokenizer drops either quote style, an unterminated
    # opening quote included, and undoes backtick escapes, without evaluating anything.
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    if ($tokens.Count -gt 0 -and $tokens[0] -is [System.Management.Automation.Language.StringToken]) {
        return $tokens[0].Value
    }

    $Value
}

function Get-ListdllsTypedQuote {
    # The ASCII quote of the style a typed word opens with; PowerShell reads the typographic
    # single and double quotes as ' and ".
    param([string]$Word)

    if ($Word -match "^['$([char]0x2018)-$([char]0x201B)]") {
        return "'"
    }

    if ($Word -match "^[`"$([char]0x201C)-$([char]0x201E)]") {
        return '"'
    }

    ''
}

function Get-ListdllsElementValue {
    param([System.Management.Automation.Language.Ast]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Element.Value
    }

    $Element.Extent.Text
}

function Get-ListdllsStaticSwitchCatalog {
    [ordered]@{
        '-r'     = 'Flag relocated DLLs.'
        '-v'     = 'Show DLL version information.'
        '-u'     = 'Only list unsigned DLLs.'
        '-d'     = 'Show only processes that loaded the specified DLL.'
        '-accepteula' = 'Accept the Sysinternals EULA (suppresses the first-run dialog).'
        '-nobanner'   = 'Do not display the startup banner and copyright message.'
        '-?'     = 'Display listdlls help.'
        '/?'     = 'Display listdlls help.'
        '--help' = 'Display listdlls help.'
    }
}

function Initialize-ListdllsCompletionCatalog {
    # The catalog is static: running listdlls for its help means either passing -accepteula,
    # which accepts the Sysinternals EULA on the user's behalf, or meeting the first-run EULA
    # prompt, so completion never starts it.
    if ($script:ListdllsCompletionCatalog.Initialized) {
        return
    }

    $script:ListdllsCompletionCatalog.SwitchInfo = @{}
    foreach ($entry in (Get-ListdllsStaticSwitchCatalog).GetEnumerator()) {
        $script:ListdllsCompletionCatalog.SwitchInfo[$entry.Key] = $entry.Value
    }

    $script:ListdllsCompletionCatalog.Initialized = $true
}

function Update-ListdllsProcessCache {
    $lastUpdated = $script:ListdllsCompletionCatalog.ProcessCacheUpdated
    if ($null -ne $lastUpdated) {
        $cacheAge = (Get-Date) - $lastUpdated
        if ($cacheAge.TotalSeconds -lt $script:ListdllsCompletionCatalog.ProcessCacheTtlSeconds) {
            return
        }
    }

    $nameSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $nameEntries = [System.Collections.Generic.List[object]]::new()
    $idEntries = [System.Collections.Generic.List[object]]::new()

    foreach ($process in @(Get-Process -ErrorAction Ignore)) {
        if ($process.ProcessName -and $nameSet.Add($process.ProcessName)) {
            $nameEntries.Add([pscustomobject]@{
                    CompletionText = $process.ProcessName
                    Kind           = 'Name'
                    ToolTip        = "Process name $($process.ProcessName)"
                })
        }

        # PIDs 0 (Idle) and 4 (System) cannot be opened by listdlls.
        if ($process.Id -gt 4) {
            $idEntries.Add([pscustomobject]@{
                    CompletionText = [string]$process.Id
                    Kind           = 'Pid'
                    SortKey        = [int]$process.Id
                    ToolTip        = "Process ID $($process.Id) ($($process.ProcessName))"
                })
        }
    }

    $script:ListdllsCompletionCatalog.ProcessEntries = @(
        @($nameEntries | Sort-Object -Property CompletionText) +
        @($idEntries | Sort-Object -Property SortKey)
    )
    $script:ListdllsCompletionCatalog.ProcessCacheUpdated = Get-Date
}

function Update-ListdllsDllCache {
    $lastUpdated = $script:ListdllsCompletionCatalog.DllCacheUpdated
    if ($null -ne $lastUpdated) {
        $cacheAge = (Get-Date) - $lastUpdated
        if ($cacheAge.TotalSeconds -lt $script:ListdllsCompletionCatalog.DllCacheTtlSeconds) {
            return
        }
    }

    # System32 file names are a passive, cheap source; walking (Get-Process).Modules takes seconds.
    $names = [System.Collections.Generic.SortedSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $systemDirectory = [System.Environment]::SystemDirectory
    if (-not [string]::IsNullOrEmpty($systemDirectory) -and [System.IO.Directory]::Exists($systemDirectory)) {
        try {
            foreach ($path in [System.IO.Directory]::EnumerateFiles($systemDirectory, '*.dll')) {
                [void]$names.Add([System.IO.Path]::GetFileName($path))
            }
        } catch {
            Write-Debug "listdlls DLL enumeration failed: $($_.Exception.Message)"
        }
    }

    # Prebuilt unquoted results keep a warm Tab over the 3700+ names cheap; ListItemText holds the bare name.
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($name in $names) {
        $completionText = $name
        if ($name -match $script:ListdllsCompletionCatalog.QuotePattern) {
            $completionText = ConvertTo-ListdllsQuotedValue -Value $name -Quote ''
        }

        $entries.Add([System.Management.Automation.CompletionResult]::new(
                $completionText,
                $name,
                'ParameterValue',
                [System.IO.Path]::Combine($systemDirectory, $name)
            ))
    }

    $script:ListdllsCompletionCatalog.DllEntries = @($entries.ToArray())
    $script:ListdllsCompletionCatalog.DllCacheUpdated = Get-Date
}

function ConvertTo-ListdllsQuotedValue {
    param(
        [string]$Value,
        [string]$Quote
    )

    # Inside double quotes backtick, $ and every double-quote character are escaped; inside
    # single quotes ' and the typographic single quotes are doubled.
    if ($Quote -eq '"') {
        return '"' + ($Value -replace "([``$`"$([char]0x201C)-$([char]0x201E)])", '`$1') + '"'
    }

    if ($Quote -eq "'" -or $Value -match $script:ListdllsCompletionCatalog.QuotePattern) {
        return "'" + ($Value -replace "(['$([char]0x2018)-$([char]0x201B)])", '$1$1') + "'"
    }

    $Value
}

function Get-ListdllsDllCompletions {
    param([string]$CurrentWord)

    Update-ListdllsDllCache

    $quote = Get-ListdllsTypedQuote -Word $CurrentWord
    $typedValue = Remove-ListdllsOuterQuotes -Value $CurrentWord

    $results = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $script:ListdllsCompletionCatalog.DllEntries) {
        if (-not $entry.ListItemText.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        if ([string]::IsNullOrEmpty($quote)) {
            $results.Add($entry)
        } else {
            $results.Add([System.Management.Automation.CompletionResult]::new(
                    (ConvertTo-ListdllsQuotedValue -Value $entry.ListItemText -Quote $quote),
                    $entry.ListItemText,
                    'ParameterValue',
                    $entry.ToolTip
                ))
        }
    }

    if ($results.Count -gt 0) {
        return @($results.ToArray())
    }

    @(New-ListdllsLiteralValueResults -CurrentValue $CurrentWord -Placeholder $script:ListdllsCompletionCatalog.DllPlaceholder -ToolTip 'DLL name to search for.')
}

function New-ListdllsLiteralValueResults {
    param(
        [string]$CurrentValue,
        [string]$Placeholder,
        [string]$ToolTip
    )

    if ([string]::IsNullOrWhiteSpace($CurrentValue)) {
        return @(
            New-ListdllsCompletionResult -CompletionText $Placeholder -ResultType 'ParameterValue' -ToolTip $ToolTip
        )
    }

    @(
        New-ListdllsCompletionResult -CompletionText $CurrentValue -ResultType 'ParameterValue' -ToolTip $ToolTip
    )
}

function Get-ListdllsProcessCompletions {
    param([string]$CurrentWord)

    Update-ListdllsProcessCache

    $typedValue = Remove-ListdllsOuterQuotes -Value $CurrentWord
    $quote = Get-ListdllsTypedQuote -Word $CurrentWord
    # PIDs are only useful once the user starts typing digits; otherwise they bury the process names.
    $wantsPids = $typedValue -match '^\d+$'
    $results = $script:ListdllsCompletionCatalog.ProcessEntries |
        Where-Object {
            ($_.Kind -eq 'Name' -or $wantsPids) -and
            ([string]::IsNullOrWhiteSpace($typedValue) -or $_.CompletionText.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase))
        } |
        ForEach-Object {
            # A process name is inserted as one literal argument; the menu shows the raw name.
            New-ListdllsCompletionResult -CompletionText (ConvertTo-ListdllsQuotedValue -Value $_.CompletionText -Quote $quote) -ListItemText $_.CompletionText -ResultType 'ParameterValue' -ToolTip $_.ToolTip
        }

    if (@($results).Count -gt 0) {
        return @($results)
    }

    @(New-ListdllsLiteralValueResults -CurrentValue $CurrentWord -Placeholder '<process-or-pid>' -ToolTip 'Process name or PID.')
}

function Get-ListdllsCommandState {
    param([object[]]$TokensBeforeCurrent)

    $TokensBeforeCurrent = @($TokensBeforeCurrent)

    $usedSwitchLookup = @{}
    $valueContext = $null
    $dllMode = $false
    $verboseUsed = $false
    $unsignedUsed = $false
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

        if ($lookup -eq '-d') {
            $dllMode = $true
            $usedSwitchLookup[$lookup] = $true
            if ($index -eq ($TokensBeforeCurrent.Count - 1)) {
                $valueContext = '-d'
                break
            }

            $index++
            continue
        }

        if ($lookup.StartsWith('-')) {
            $usedSwitchLookup[$lookup] = $true
            if ($lookup -eq '-v') { $verboseUsed = $true }
            if ($lookup -eq '-u') { $unsignedUsed = $true }
            continue
        }

        if (-not $processTarget) {
            $processTarget = $token
        }
    }

    [pscustomobject]@{
        UsedSwitchLookup = $usedSwitchLookup
        ValueContext     = $valueContext
        DllMode          = $dllMode
        VerboseUsed      = $verboseUsed
        UnsignedUsed     = $unsignedUsed
        ProcessTarget    = $processTarget
        HelpRequested    = $helpRequested
    }
}

function Get-ListdllsSwitchCompletions {
    param(
        [string]$CurrentWord,
        [pscustomobject]$State,
        [bool]$NoArgumentsYet
    )

    $prefix = if ([string]::IsNullOrWhiteSpace($CurrentWord)) { '' } else { $CurrentWord }
    $results = [System.Collections.Generic.List[object]]::new()

    foreach ($token in $script:ListdllsCompletionCatalog.SwitchOrder) {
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

        # usage: listdlls [-r] [-v | -u] [processname|pid]
        # usage: listdlls [-r] [-v] [-d dllname]
        if ($token -eq '-u' -and ($State.DllMode -or $State.VerboseUsed)) {
            continue
        }

        if ($token -eq '-v' -and $State.UnsignedUsed) {
            continue
        }

        if ($token -eq '-d' -and ($State.ProcessTarget -or $State.UnsignedUsed)) {
            continue
        }

        $results.Add((New-ListdllsCompletionResult -CompletionText $token -ResultType 'ParameterName' -ToolTip $script:ListdllsCompletionCatalog.SwitchInfo[$token]))
    }

    @($results.ToArray())
}

function Complete-Listdlls {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    Initialize-ListdllsCompletionCatalog

    # Settled arguments are the parser's elements that end before the cursor, read by their
    # literal value; the element under the cursor, cut at the cursor, is the current word, so
    # a space inside an open quote ('-d "paper a') stays part of it.
    $tokensBeforeCurrent = [System.Collections.Generic.List[string]]::new()
    $currentWord = ''
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.EndOffset -lt $cursorPosition) {
            $tokensBeforeCurrent.Add((Get-ListdllsElementValue -Element $element))
        } elseif ($extent.StartOffset -lt $cursorPosition) {
            $currentWord = $extent.Text.Substring(0, $cursorPosition - $extent.StartOffset)
        }
    }

    $state = Get-ListdllsCommandState -TokensBeforeCurrent $tokensBeforeCurrent

    if ($state.HelpRequested) {
        return @(
            New-ListdllsCompletionResult -CompletionText '-?' -ResultType 'ParameterName' -ToolTip 'Display listdlls help.'
        )
    }

    if ($state.ValueContext -eq '-d') {
        return @(Get-ListdllsDllCompletions -CurrentWord $currentWord)
    }

    if (-not [string]::IsNullOrWhiteSpace($currentWord) -and ($currentWord.StartsWith('-') -or $currentWord.StartsWith('/'))) {
        return @(Get-ListdllsSwitchCompletions -CurrentWord $currentWord -State $state -NoArgumentsYet:($tokensBeforeCurrent.Count -eq 0))
    }

    if ([string]::IsNullOrWhiteSpace($currentWord)) {
        $results = [System.Collections.Generic.List[object]]::new()
        foreach ($item in @(Get-ListdllsSwitchCompletions -CurrentWord $currentWord -State $state -NoArgumentsYet:($tokensBeforeCurrent.Count -eq 0))) {
            $results.Add($item)
        }

        if (-not $state.DllMode -and -not $state.ProcessTarget) {
            foreach ($item in @(Get-ListdllsProcessCompletions -CurrentWord '')) {
                $results.Add($item)
            }
        }

        return @($results.ToArray())
    }

    if (-not $state.DllMode -and -not $state.ProcessTarget) {
        return @(Get-ListdllsProcessCompletions -CurrentWord $currentWord)
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName @('listdlls', 'listdlls.exe', 'Listdlls', 'Listdlls.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Listdlls -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
