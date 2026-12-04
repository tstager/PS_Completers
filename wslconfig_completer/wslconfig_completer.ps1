<#
.SYNOPSIS
    Registers a native PowerShell argument completer for wslconfig.

.DESCRIPTION
    Provides a static-first native completer for the legacy `wslconfig` and
    `wslconfig.exe` command surface.

    The completer covers:
    - top-level slash switches
    - `/list` mode options
    - local distribution-name completion for setdefault, terminate, and unregister
    - terminal handling after help switches

    The script keeps its top level compatible with `Import-CompleterScript`.
#>

Set-StrictMode -Version Latest

function New-WslConfigCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType = 'ParameterValue',
        [string]$ToolTip,
        [string]$ListItemText
    )

    if ([string]::IsNullOrWhiteSpace($ListItemText)) {
        $ListItemText = $CompletionText
    }

    if ([string]::IsNullOrWhiteSpace($ToolTip)) {
        $ToolTip = $ListItemText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $ListItemText,
        $ResultType,
        $ToolTip
    )
}

function Get-WslConfigTokenState {
    param(
        [string]$Line,
        [int]$CursorPosition
    )

    if ($null -eq $Line) {
        $Line = ''
    }

    $safeCursor = [Math]::Min([Math]::Max($CursorPosition, 0), $Line.Length)
    $prefix = $Line.Substring(0, $safeCursor)
    $tokens = New-Object System.Collections.Generic.List[string]
    $builder = New-Object System.Text.StringBuilder
    $quoteChar = [char]0

    foreach ($character in $prefix.ToCharArray()) {
        if (($character -eq [char]34) -or ($character -eq [char]39)) {
            if ($quoteChar -eq [char]0) {
                $quoteChar = $character
            } elseif ($quoteChar -eq $character) {
                $quoteChar = [char]0
            }

            [void]$builder.Append($character)
            continue
        }

        if ([char]::IsWhiteSpace($character) -and $quoteChar -eq [char]0) {
            if ($builder.Length -gt 0) {
                $tokens.Add($builder.ToString())
                [void]$builder.Clear()
            }

            continue
        }

        [void]$builder.Append($character)
    }

    # A space inside an open quote belongs to the word being typed ("Build ), not a separator.
    $hasTrailingSpace = $quoteChar -eq [char]0 -and $prefix -match '\s$'
    if ($builder.Length -gt 0) {
        $tokens.Add($builder.ToString())
    }

    if ($hasTrailingSpace) {
        return [pscustomobject]@{
            TokensBeforeCurrent = @($tokens)
            CurrentToken        = ''
        }
    }

    if ($tokens.Count -gt 0) {
        return [pscustomobject]@{
            TokensBeforeCurrent = @($tokens | Select-Object -First ($tokens.Count - 1))
            CurrentToken        = $tokens[$tokens.Count - 1]
        }
    }

    [pscustomobject]@{
        TokensBeforeCurrent = @()
        CurrentToken        = ''
    }
}

function Get-WslConfigArgumentsFromTokenState {
    param([pscustomobject]$TokenState)

    $tokensBeforeCurrent = @($TokenState.TokensBeforeCurrent)
    $currentArgument = if ($null -eq $TokenState.CurrentToken) { '' } else { $TokenState.CurrentToken }

    if ($tokensBeforeCurrent.Count -gt 0) {
        $argumentsBeforeCurrent = @($tokensBeforeCurrent | Select-Object -Skip 1)
    } else {
        $argumentsBeforeCurrent = @()
    }

    if ($tokensBeforeCurrent.Count -eq 0 -and $currentArgument -match '^(?i)wslconfig(?:\.exe)?$') {
        $currentArgument = ''
    }

    [pscustomobject]@{
        ArgumentsBeforeCurrent = $argumentsBeforeCurrent
        CurrentArgument        = $currentArgument
    }
}

function Get-WslConfigCatalog {
    if (Get-Variable -Name WslConfigCompletionCatalog -Scope Script -ErrorAction Ignore) {
        return $script:WslConfigCompletionCatalog
    }

    $switches = @(
        [pscustomobject]@{ Token = '/l';          Description = 'List registered distributions.'; ValueKind = 'ListMode' }
        [pscustomobject]@{ Token = '/list';       Description = 'List registered distributions.'; ValueKind = 'ListMode' }
        [pscustomobject]@{ Token = '/all';        Description = 'List all distributions, including installing or uninstalling ones.'; ValueKind = $null }
        [pscustomobject]@{ Token = '/running';    Description = 'List only running distributions.'; ValueKind = $null }
        [pscustomobject]@{ Token = '/s';          Description = 'Set the default distribution.'; ValueKind = 'DistributionName' }
        [pscustomobject]@{ Token = '/setdefault'; Description = 'Set the default distribution.'; ValueKind = 'DistributionName' }
        [pscustomobject]@{ Token = '/t';          Description = 'Terminate the distribution.'; ValueKind = 'DistributionName' }
        [pscustomobject]@{ Token = '/terminate';  Description = 'Terminate the distribution.'; ValueKind = 'DistributionName' }
        [pscustomobject]@{ Token = '/u';          Description = 'Unregister the distribution and delete its root filesystem.'; ValueKind = 'DistributionName' }
        [pscustomobject]@{ Token = '/unregister'; Description = 'Unregister the distribution and delete its root filesystem.'; ValueKind = 'DistributionName' }
        [pscustomobject]@{ Token = '/?';          Description = 'Show help for wslconfig.'; ValueKind = $null }
        [pscustomobject]@{ Token = '-?';          Description = 'Show help for wslconfig.'; ValueKind = $null }
        [pscustomobject]@{ Token = '--help';      Description = 'Show help for wslconfig.'; ValueKind = $null }
    )

    $switchLookup = @{}
    foreach ($switch in $switches) {
        $switchLookup[$switch.Token.ToLowerInvariant()] = $switch
    }

    $script:WslConfigCompletionCatalog = [pscustomobject]@{
        Switches        = $switches
        SwitchLookup    = $switchLookup
        ListModeOptions = @('/all', '/running')
    }

    $script:WslConfigCompletionCatalog
}

function Invoke-WslConfigList {
    $command = Get-Command -Name 'wslconfig.exe' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if ($null -eq $command) {
        return ''
    }

    # WSL_UTF8 makes wslconfig.exe write UTF-8 instead of UTF-16. Stdin is closed, and one 2 second
    # deadline bounds the wait; output that fills either buffer counts as a failure.
    $process = [System.Diagnostics.Process]::new()
    try {
        $process.StartInfo = [System.Diagnostics.ProcessStartInfo]::new($command.Source)
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardInput = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $process.StartInfo.Environment['WSL_UTF8'] = '1'
        [void]$process.StartInfo.ArgumentList.Add('/l')

        $deadline = [datetime]::UtcNow.AddMilliseconds(2000)
        [void]$process.Start()
        $process.StandardInput.Close()
        $buffer = [char[]]::new(65536)
        $read = $process.StandardOutput.ReadBlockAsync($buffer, 0, $buffer.Length)
        $errorBuffer = [char[]]::new(4096)
        [void]$process.StandardError.ReadBlockAsync($errorBuffer, 0, $errorBuffer.Length)

        $exited = $process.WaitForExit([int][Math]::Max(0, ($deadline - [datetime]::UtcNow).TotalMilliseconds))
        if (-not $exited -or -not $read.Wait([int][Math]::Max(0, ($deadline - [datetime]::UtcNow).TotalMilliseconds)) -or $read.Result -ge $buffer.Length) {
            try { $process.Kill($true) } catch { }
            return ''
        }

        if ($process.ExitCode -ne 0) {
            return ''
        }

        return [string]::new($buffer, 0, $read.Result)
    }
    catch {
        return ''
    }
    finally {
        $process.Dispose()
    }
}

function ConvertTo-WslConfigLiteralArgument {
    # Renders a value as one literal PowerShell argument: bare only when every character is
    # inert, otherwise in the quote the user typed (single by default). PowerShell reads ' and
    # U+2018-U+201B as single quotes and " and U+201C-U+201E as double quotes.
    param(
        [string]$Value,
        [string]$Quote
    )

    if (-not $Quote) {
        if ($Value -match '^[\w.\\:+=-]+$' -and -not $Value.StartsWith('-')) {
            return $Value
        }

        $Quote = "'"
    }

    if ($Quote -match "^['$([char]0x2018)-$([char]0x201B)]$") {
        return $Quote + ($Value -replace "['$([char]0x2018)-$([char]0x201B)]", '$0$0') + $Quote
    }

    $Quote + ($Value -replace "[```"`$$([char]0x201C)-$([char]0x201E)]", '`$0') + $Quote
}

function Get-WslConfigDistributionNames {
    if (Get-Variable -Name WslConfigDistributionCache -Scope Script -ErrorAction Ignore) {
        $cache = $script:WslConfigDistributionCache
        if (((Get-Date) - $cache.UpdatedAt).TotalSeconds -lt 15) {
            return $cache.Values
        }
    }

    $values = @()
    $output = Invoke-WslConfigList
    if (-not [string]::IsNullOrEmpty($output)) {
        $values = @(
            $output -split '\r?\n' |
                ForEach-Object { $_.Trim() } |
                Where-Object {
                    $_ -and
                    $_ -notmatch '^Windows Subsystem for Linux Distributions' -and
                    $_ -notmatch '^The following distributions' -and
                    $_ -notmatch '^\*'
                } |
                ForEach-Object {
                    ($_ -replace '\s*\(Default\)\s*$', '').Trim()
                } |
                Where-Object { $_ }
        ) | Sort-Object -Unique
    }

    $script:WslConfigDistributionCache = [pscustomobject]@{
        UpdatedAt = Get-Date
        Values    = @($values)
    }

    @($values)
}

function Get-WslConfigSwitchCompletions {
    param(
        [string]$CurrentWord,
        [bool]$ListMode = $false
    )

    $catalog = Get-WslConfigCatalog
    $source = if ($ListMode) {
        foreach ($token in $catalog.ListModeOptions) {
            $catalog.SwitchLookup[$token.ToLowerInvariant()]
        }
    } else {
        $catalog.Switches | Where-Object { $_.Token -notin $catalog.ListModeOptions }
    }

    foreach ($switch in $source) {
        if (-not [string]::IsNullOrWhiteSpace($CurrentWord) -and
            -not $switch.Token.StartsWith($CurrentWord, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        New-WslConfigCompletionResult -CompletionText $switch.Token -ResultType 'ParameterName' -ToolTip $switch.Description
    }
}

function Get-WslConfigDistributionCompletions {
    param([string]$CurrentWord)

    # A word opened with a quote is decoded by the PowerShell tokenizer for the lookup, and the
    # name is inserted in that quote.
    $prefix = $CurrentWord
    $quote = ''
    if ($CurrentWord -match "^['`"$([char]0x2018)-$([char]0x201E)]") {
        $quote = $CurrentWord.Substring(0, 1)
        $parsedTokens = $null
        $parseErrors = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($CurrentWord, [ref]$parsedTokens, [ref]$parseErrors)
        $prefix = $parsedTokens[0].Value
    }

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($distribution in @(Get-WslConfigDistributionNames)) {
        if (-not [string]::IsNullOrEmpty($prefix) -and
            -not $distribution.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $completionText = ConvertTo-WslConfigLiteralArgument -Value $distribution -Quote $quote
        [void]$results.Add((New-WslConfigCompletionResult -CompletionText $completionText -ResultType 'ParameterValue' -ToolTip 'WSL distribution name.' -ListItemText $distribution))
    }

    if ($results.Count -eq 0) {
        # '<distribution-name>' is menu text only: '<' is a redirection, so an empty slot inserts ''
        # to fill in.
        if ([string]::IsNullOrWhiteSpace($CurrentWord)) {
            [void]$results.Add((New-WslConfigCompletionResult -CompletionText "''" -ResultType 'ParameterValue' -ToolTip 'WSL distribution name.' -ListItemText '<distribution-name>'))
        }
        else {
            [void]$results.Add((New-WslConfigCompletionResult -CompletionText $CurrentWord -ResultType 'ParameterValue' -ToolTip 'WSL distribution name.'))
        }
    }

    @($results.ToArray())
}

function Get-WslConfigTerminalCompletions {
    param([string]$CurrentWord)

    $completionText = if ([string]::IsNullOrEmpty($CurrentWord)) { ' ' } else { $CurrentWord }
    @(
        New-WslConfigCompletionResult -CompletionText $completionText -ResultType 'ParameterValue' -ToolTip 'No further arguments are valid here.'
    )
}

function Complete-WslConfig {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    # $cursorPosition is absolute on the input line; the command text starts at the command's own offset.
    $tokenState = Get-WslConfigTokenState -Line $commandAst.ToString() -CursorPosition ($cursorPosition - $commandAst.Extent.StartOffset)
    $argumentState = Get-WslConfigArgumentsFromTokenState -TokenState $tokenState
    $hasTrailingSpace = [string]::IsNullOrEmpty($wordToComplete)

    if ($hasTrailingSpace -and -not [string]::IsNullOrEmpty($argumentState.CurrentArgument)) {
        $currentWord = ''
        $argumentsBeforeCurrent = @($argumentState.ArgumentsBeforeCurrent + $argumentState.CurrentArgument)
    } else {
        $currentWord = if ($null -eq $argumentState.CurrentArgument) { '' } else { $argumentState.CurrentArgument }
        $argumentsBeforeCurrent = @($argumentState.ArgumentsBeforeCurrent)
    }

    $catalog = Get-WslConfigCatalog

    $helpRequested = $false
    $valueContext = $null
    $listMode = $false
    $listOptionGiven = $false

    if ($argumentsBeforeCurrent.Count -gt 0) {
        foreach ($token in $argumentsBeforeCurrent) {
            $key = $token.ToLowerInvariant()
            if ($key -in @('/?', '-?', '--help')) {
                $helpRequested = $true
                break
            }
        }

        if (-not $helpRequested) {
            $lastToken = $argumentsBeforeCurrent[-1].ToLowerInvariant()
            if ($lastToken -in @('/s', '/setdefault', '/t', '/terminate', '/u', '/unregister')) {
                $valueContext = 'DistributionName'
            } elseif ($lastToken -in @('/l', '/list')) {
                $listMode = $true
            } else {
                $earlierTokens = @($argumentsBeforeCurrent | Select-Object -First ($argumentsBeforeCurrent.Count - 1))
                $listOptionGiven = ($earlierTokens -contains '/l') -or ($earlierTokens -contains '/list')
            }
        }
    }

    # /l takes one option; after it nothing else is valid, as after help. The whole typed element
    # is echoed, so text right of the cursor is kept.
    if ($helpRequested -or $listOptionGiven) {
        return @(Get-WslConfigTerminalCompletions -CurrentWord $wordToComplete)
    }

    if ($valueContext -eq 'DistributionName') {
        return @(Get-WslConfigDistributionCompletions -CurrentWord $currentWord)
    }

    if (-not [string]::IsNullOrEmpty($currentWord) -and ($currentWord.StartsWith('/') -or $currentWord.StartsWith('-'))) {
        return @(Get-WslConfigSwitchCompletions -CurrentWord $currentWord -ListMode:$listMode)
    }

    if ($listMode) {
        return @(Get-WslConfigSwitchCompletions -CurrentWord $currentWord -ListMode $true)
    }

    if ([string]::IsNullOrWhiteSpace($currentWord)) {
        return @(Get-WslConfigSwitchCompletions -CurrentWord $currentWord)
    }

    @()
}

Register-ArgumentCompleter -Native -CommandName @('wslconfig', 'wslconfig.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-WslConfig -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
