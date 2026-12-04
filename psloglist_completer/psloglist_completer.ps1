# psloglist tab completion for PowerShell
# Static syntax completer with cached local-only event log and provider hints when not targeting a remote system.

Set-StrictMode -Version 2.0

function Initialize-PsLogListCompletionCatalog {
    if (-not (Get-Variable -Name PsLogListCompletionCatalog -Scope Script -ErrorAction Ignore)) {
        $script:PsLogListCompletionCatalog = @{
            Switches = @(
                [pscustomobject]@{ Token = '-u'; Description = 'Optional user name for remote login.'; TakesValue = $true; ValueKind = 'User' }
                [pscustomobject]@{ Token = '-p'; Description = 'Optional password for remote login.'; TakesValue = $true; ValueKind = 'Password' }
                [pscustomobject]@{ Token = '-a'; Description = 'Dump records timestamped after the specified date.'; TakesValue = $true; ValueKind = 'Date' }
                [pscustomobject]@{ Token = '-b'; Description = 'Dump records timestamped before the specified date.'; TakesValue = $true; ValueKind = 'Date' }
                [pscustomobject]@{ Token = '-c'; Description = 'Clear event log after displaying it.'; TakesValue = $false }
                [pscustomobject]@{ Token = '-d'; Description = 'Display only records from the previous n days.'; TakesValue = $true; ValueKind = 'Number' }
                [pscustomobject]@{ Token = '-e'; Description = 'Exclude the specified event IDs (up to 10; not combinable with -i).'; TakesValue = $true; ValueKind = 'Ids' }
                [pscustomobject]@{ Token = '-f'; Description = 'Filter event types by starting letter.'; TakesValue = $true; ValueKind = 'Filter' }
                [pscustomobject]@{ Token = '-g'; Description = 'Export an event log as an evt file.'; TakesValue = $true; ValueKind = 'ExportPath' }
                [pscustomobject]@{ Token = '-h'; Description = 'Display only records from the previous n hours.'; TakesValue = $true; ValueKind = 'Number' }
                [pscustomobject]@{ Token = '-i'; Description = 'Show only the specified event IDs (up to 10; not combinable with -e).'; TakesValue = $true; ValueKind = 'Ids' }
                [pscustomobject]@{ Token = '-l'; Description = 'Dump the contents of the specified saved event log file.'; TakesValue = $true; ValueKind = 'SavedLogPath' }
                [pscustomobject]@{ Token = '-m'; Description = 'Display only records from the previous n minutes.'; TakesValue = $true; ValueKind = 'Number' }
                [pscustomobject]@{ Token = '-n'; Description = 'Display only the n most recent records.'; TakesValue = $true; ValueKind = 'Number' }
                [pscustomobject]@{ Token = '-o'; Description = 'Show only records from the specified event sources. Append * for a substring match.'; TakesValue = $true; ValueKind = 'Sources' }
                [pscustomobject]@{ Token = '-q'; Description = 'Omit records from the specified event sources. Append * for a substring match.'; TakesValue = $true; ValueKind = 'Sources' }
                [pscustomobject]@{ Token = '-r'; Description = 'Dump from least recent to most recent.'; TakesValue = $false }
                [pscustomobject]@{ Token = '-s'; Description = 'List records on one line each with delimited fields.'; TakesValue = $false }
                [pscustomobject]@{ Token = '-t'; Description = 'Delimiter used with -s. Use "\t" for tab.'; TakesValue = $true; ValueKind = 'Delimiter' }
                [pscustomobject]@{ Token = '-w'; Description = 'Wait for new events and dump them as they are generated (local only).'; TakesValue = $false }
                [pscustomobject]@{ Token = '-x'; Description = 'Dump extended data.'; TakesValue = $false }
                [pscustomobject]@{ Token = '-z'; Description = 'List event logs registered on the specified system.'; TakesValue = $false }
                [pscustomobject]@{ Token = '-nobanner'; Description = 'Do not display the startup banner and copyright message.'; TakesValue = $false }
                [pscustomobject]@{ Token = '-?'; Description = 'Display PsLogList help.'; TakesValue = $false; Terminal = $true }
                [pscustomobject]@{ Token = '/?'; Description = 'Display PsLogList help.'; TakesValue = $false; Terminal = $true }
            )
            NumberHints    = @('1', '5', '10', '30', '60', '100')
            DateHints      = @('<mm/dd/yy>', '01/01/24', '12/31/24')
            FilterHints    = @('e', 'w', 'we', 'i', 's', 'se')
            DelimiterHints = @(',', ';', '|', ':', '\t')
            EventIdHints   = @('1000', '4624', '4625', '6005', '6006', '<event-id>')
            StaticLogHints = @('System', 'Application', 'Security')
            StaticSourceHints = @('Service Control Manager', 'Application Error')
            DynamicCache   = @{
                TtlSeconds      = 120
                LogNames        = @()
                LogNamesUpdated = [datetime]::MinValue
                SourcesByLog    = @{}
            }
        }
    }
}

function New-PsLogListCompletionResult {
    param([string]$CompletionText, [string]$ResultType, [string]$ToolTip, [string]$ListItemText)
    if ([string]::IsNullOrWhiteSpace($ListItemText)) { $ListItemText = $CompletionText }
    if ([string]::IsNullOrWhiteSpace($ToolTip)) { $ToolTip = $CompletionText }
    [System.Management.Automation.CompletionResult]::new($CompletionText, $ListItemText, $ResultType, $ToolTip)
}

function Remove-PsLogListOuterQuotes {
    # An opening quote may be ASCII or typographic (U+2018-U+201E, which PowerShell reads as quotes), single or double;
    # it is dropped with its closing quote, so a quoted path is classified by its text and not as a relative name.
    param([string]$Value)
    if ([string]::IsNullOrEmpty($Value)) { return '' }
    if ($Value -notmatch '^[''"\u2018-\u201E]') { return $Value }
    $Value = $Value.Substring(1)
    if ($Value -match '[''"\u2018-\u201E]$') { $Value = $Value.Substring(0, $Value.Length - 1) }
    $Value
}

function ConvertTo-PsLogListQuotedValue {
    param([string]$Value, [bool]$AlwaysQuote = $false)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $Value }
    if (($AlwaysQuote -or $Value -match '[\s{}();,|&<>''"`$@#\u2018-\u201E]') -and -not ($Value.StartsWith('"') -and $Value.EndsWith('"'))) {
        return '"' + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + '"'
    }
    $Value
}

function Get-PsLogListArgumentState {
    param([System.Management.Automation.Language.CommandAst]$CommandAst, [string]$WordToComplete, [int]$CursorPosition)
    # Tokens that end before the cursor are "before"; the element under the cursor is the current word, truncated at
    # the cursor; anything to the right of the cursor is ignored.
    # Settled tokens are read by the value PsLogList receives, so a quoted '@hosts.txt' or "-u" counts like the
    # bare word. SpanText is the whole element the engine replaces, so an echo of it changes nothing.
    # A bare '@' is an unrecognized token, so '@\\host\share\x' parses as '@' and the path: StrandedAt marks a word
    # right after such an '@', which stays in the line, and that '@' is not counted as a settled token. The engine's
    # word says what it replaces: when it keeps the '@' ('@\\host\x', '@//host/x') the span is the whole '@path'
    # word, so the current word and span keep the '@' too and nothing is stranded. AtOnly marks a cursor right after
    # such an '@', where the engine replaces only the '@'.
    $tokensBeforeCurrent = New-Object System.Collections.Generic.List[string]
    $currentWord = ''
    $spanText = ''
    $strandedAt = $false
    $atOnly = $false
    $listItem = $null
    $previous = $null
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.EndOffset -lt $CursorPosition) {
            [void]$tokensBeforeCurrent.Add((Get-PsLogListElementValue -Element $element))
            $previous = $extent
            continue
        }
        if ($extent.StartOffset -le $CursorPosition) {
            $currentWord = $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
            $spanText = $extent.Text
            # In an unquoted comma list ('\\a,\\b') the engine replaces only the item under the cursor: ListItem is
            # that item cut at the cursor and ListItemSpan the whole item, so an echo of it changes nothing.
            if ($element -is [System.Management.Automation.Language.ArrayLiteralAst]) {
                $item = @($element.Elements | Where-Object { $_.Extent.StartOffset -le $CursorPosition -and $_.Extent.EndOffset -ge $CursorPosition }) | Select-Object -Last 1
                if ($item) {
                    $listItem = [pscustomobject]@{ Word = $item.Extent.Text.Substring(0, $CursorPosition - $item.Extent.StartOffset); Span = $item.Extent.Text }
                }
            } elseif ($element -is [System.Management.Automation.Language.ErrorExpressionAst] -and $currentWord.EndsWith(',')) {
                # A trailing comma ('\\a,') starts an empty item.
                $listItem = [pscustomobject]@{ Word = ''; Span = '' }
            }
            $atOnly = $extent.Text -eq '@' -and $extent.EndOffset -eq $CursorPosition -and @($CommandAst.CommandElements | Where-Object { $_.Extent.StartOffset -eq $CursorPosition }).Count -gt 0
            $strandedAt = $null -ne $previous -and $previous.Text -eq '@' -and $previous.EndOffset -eq $extent.StartOffset -and $extent.StartOffset -lt $CursorPosition
            if ($strandedAt) {
                $tokensBeforeCurrent.RemoveAt($tokensBeforeCurrent.Count - 1)
                if ($WordToComplete.StartsWith('@')) {
                    $currentWord = '@' + $currentWord
                    $spanText = '@' + $spanText
                    $strandedAt = $false
                }
            }
        }
        break
    }
    if ([string]::IsNullOrEmpty($currentWord) -and -not [string]::IsNullOrEmpty($WordToComplete)) { $currentWord = $WordToComplete }
    if ([string]::IsNullOrEmpty($spanText)) { $spanText = $currentWord }
    [pscustomobject]@{
        CurrentWord         = $currentWord
        SpanText            = $spanText
        StrandedAt          = $strandedAt
        AtOnly              = $atOnly
        ListItem            = $listItem
        TokensBeforeCurrent = @($tokensBeforeCurrent.ToArray())
    }
}

function Get-PsLogListElementValue {
    # The value PsLogList receives for a settled element: a quoted or backtick-escaped constant reads like the bare
    # word. Anything that would need evaluating keeps its source text and is never run.
    param([System.Management.Automation.Language.Ast]$Element)
    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $Element.Value }
    if ($Element -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -and $Element.NestedExpressions.Count -eq 0) { return $Element.Value }
    $Element.Extent.Text
}

function Test-PsLogListLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a UNC path in either
    # spelling (\\ or //), a mapped network drive, an unknown drive or a non-FileSystem provider is ruled out before
    # any provider call could reach it.
    param([string]$Path)
    if ($Path -match '^[\\/]{2}') { return $false }
    $provider = $null
    $drive = $null
    $errorCountBefore = $Error.Count
    try {
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
    } catch {
        # An unknown drive or provider is an expected miss while completing, not a fault to leave behind in $Error.
        while ($Error.Count -gt $errorCountBefore) { $Error.RemoveAt(0) }
        return $false
    }
    if ($provider.Name -ne 'FileSystem' -or $resolved -match '^[\\/]{2}') { return $false }
    $root = [System.IO.Path]::GetPathRoot($resolved)
    if ([string]::IsNullOrEmpty($root)) { return $false }
    [System.IO.DriveInfo]::new($root).DriveType -ne [System.IO.DriveType]::Network
}

function Invoke-PsLogListCapture {
    param([string[]]$Arguments, [int]$TimeoutMilliseconds = 1500)
    # Only run the tool when its EULA has already been accepted, so completion can never pop the licence dialog.
    $eula = Get-ItemProperty -Path 'HKCU:\Software\Sysinternals\PsLoglist' -Name 'EulaAccepted' -ErrorAction Ignore
    if (-not $eula -or [int]$eula.EulaAccepted -ne 1) { return @() }
    $command = Get-Command -Name 'psloglist.exe', 'psloglist' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $command) { return @() }
    try {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $command.Source
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.CreateNoWindow = $true
        foreach ($argument in @($Arguments)) { [void]$startInfo.ArgumentList.Add($argument) }
        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        [void]$process.Start()
        $process.StandardInput.Close()
        $outputTask = $process.StandardOutput.ReadToEndAsync()
        $errorTask = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutMilliseconds)) {
            try { $process.Kill($true) } catch { Write-Debug -Message $_.Exception.Message }
            return @()
        }
        # A child can exit while a process it started still holds the output pipes open, so the reads share the same
        # deadline and are abandoned when it passes.
        $remaining = [Math]::Max(0, $TimeoutMilliseconds - [int]$clock.ElapsedMilliseconds)
        if (-not [System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($outputTask, $errorTask), $remaining)) {
            return @()
        }
        @(($outputTask.Result -replace '\e\[[0-9;?]*[ -/]*[@-~]', '') -split '\r?\n')
    } catch {
        @()
    }
}

function Get-PsLogListLogNameList {
    # Local log names from the tool's own -z listing (about 40 ms, no elevation needed), cached behind a TTL that is
    # armed on every path so a failed harvest is not retried per keystroke.
    Initialize-PsLogListCompletionCatalog
    $cache = $script:PsLogListCompletionCatalog.DynamicCache
    $age = (Get-Date) - $cache.LogNamesUpdated
    if ($age.TotalSeconds -lt $cache.TtlSeconds) { return @($cache.LogNames) }

    $names = New-Object System.Collections.Generic.List[string]
    foreach ($line in @(Invoke-PsLogListCapture -Arguments @('-nobanner', '-z'))) {
        if ($line -match '^\s+(\S.*?)\s*$') { [void]$names.Add($matches[1]) }
    }
    if ($names.Count -eq 0) {
        foreach ($log in @(Get-WinEvent -ListLog * -ErrorAction Ignore)) {
            if (-not [string]::IsNullOrWhiteSpace($log.LogName)) { [void]$names.Add($log.LogName) }
        }
    }
    $cache.LogNames = @($names | Sort-Object -Unique)
    $cache.LogNamesUpdated = Get-Date
    @($cache.LogNames)
}

function Get-PsLogListSourceNameList {
    param([string]$LogName)
    # Provider names of the one log named on the line (default System) instead of a whole-machine sweep.
    Initialize-PsLogListCompletionCatalog
    $log = if ([string]::IsNullOrWhiteSpace($LogName)) { 'System' } else { $LogName }
    $key = $log.ToLowerInvariant()
    $cache = $script:PsLogListCompletionCatalog.DynamicCache
    if ($cache.SourcesByLog.ContainsKey($key)) { return @($cache.SourcesByLog[$key]) }

    $providers = @()
    try {
        $info = Get-WinEvent -ListLog $log -ErrorAction Ignore
        if ($info) {
            $providers = @($info.ProviderNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object -Unique)
        }
    } catch {
        $providers = @()
    }
    $cache.SourcesByLog[$key] = $providers
    @($providers)
}

function Select-PsLogListPrefixMatch {
    param([string[]]$Values, [string]$CurrentWord)
    $typed = Remove-PsLogListOuterQuotes -Value $CurrentWord
    if ([string]::IsNullOrEmpty($typed)) { return @($Values) }
    @($Values | Where-Object { $_.StartsWith($typed, [System.StringComparison]::OrdinalIgnoreCase) })
}

function Get-PsLogListPathCompletions {
    param([string]$CurrentWord, [string]$SpanText, [string[]]$Extensions, [string]$ToolTip, [string]$Prefix = '', [string]$Placeholder = '<path>', [switch]$StrandedAt)
    $trimmed = Remove-PsLogListOuterQuotes -Value $CurrentWord
    if ($Prefix -and $trimmed.StartsWith($Prefix)) { $trimmed = $trimmed.Substring($Prefix.Length) }

    # Split on the last separator instead of Split-Path: '' and '.\' must list the current directory, not throw or
    # resolve to the directory's own name.
    $separatorIndex = $trimmed.LastIndexOfAny([char[]]@('\', '/'))
    if ($separatorIndex -ge 0) {
        $parentText = $trimmed.Substring(0, $separatorIndex + 1)
        $leaf = $trimmed.Substring($separatorIndex + 1)
    } else {
        $parentText = ''
        $leaf = $trimmed
    }
    $parent = if ([string]::IsNullOrEmpty($parentText)) { '.' } else { $parentText }
    # Only a local file system directory is listed; anything else keeps the typed word, so PowerShell's own file
    # fallback does not go to the network either.
    if (-not (Test-PsLogListLocalDirectory -Path $parent)) {
        return @(New-PsLogListCompletionResult -CompletionText $SpanText -ResultType 'ParameterValue' -ToolTip $ToolTip)
    }
    $pattern = [System.Management.Automation.WildcardPattern]::Escape($leaf) + '*'
    $alwaysQuote = -not [string]::IsNullOrEmpty($CurrentWord) -and $CurrentWord.StartsWith('"')
    $allowedExtensions = @($Extensions | ForEach-Object { $_.ToLowerInvariant() })

    $results = foreach ($item in @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore | Where-Object { $_.Name -like $pattern } | Sort-Object -Property Name)) {
        if (-not $item.PSIsContainer -and $allowedExtensions.Count -gt 0 -and ($item.Extension.ToLowerInvariant() -notin $allowedExtensions)) { continue }
        $completionPath = $parentText + $item.Name
        if ($item.PSIsContainer) { $completionPath += [System.IO.Path]::DirectorySeparatorChar }
        $completionText = ConvertTo-PsLogListQuotedValue -Value ($Prefix + $completionPath) -AlwaysQuote:$alwaysQuote
        # A stranded '@' stays in the line, and only '@(' keeps it valid: it passes the quoted '@path' as one argument.
        if ($StrandedAt) { $completionText = '(' + $completionText + ')' }
        New-PsLogListCompletionResult -CompletionText $completionText -ListItemText ($Prefix + $item.Name) -ResultType $(if ($item.PSIsContainer) { 'ProviderContainer' } else { 'ParameterValue' }) -ToolTip $(if ($ToolTip) { $ToolTip } else { $item.FullName })
    }

    if (@($results).Count -eq 0) {
        if ([string]::IsNullOrWhiteSpace($trimmed)) {
            # The placeholder is menu text only ('<' is a redirection, a bare '@file' a splat): an empty
            # quoted value, or the quoted start of a local @file path, is inserted instead.
            $placeholderText = if ($Prefix) { "'" + $Prefix + '.\' + "'" } else { "''" }
            return @(New-PsLogListCompletionResult -CompletionText $placeholderText -ListItemText ($Prefix + $Placeholder) -ResultType 'ParameterValue' -ToolTip $ToolTip)
        }
        return @()
    }

    @($results)
}

function Get-PsLogListAtFileCompletions {
    param([string]$CurrentWord, [string]$SpanText, [switch]$StrandedAt)
    $trimmed = Remove-PsLogListOuterQuotes -Value $CurrentWord
    if (-not $trimmed.StartsWith('@')) { return @() }
    # A UNC list file (\\ or //) is never enumerated; the test reads the whole span, so a cursor between its two
    # separators counts too.
    if ($trimmed -match '^@[\\/]{2}' -or (Remove-PsLogListOuterQuotes -Value $SpanText) -match '^@?[\\/]{2}') {
        return @(New-PsLogListCompletionResult -CompletionText $SpanText -ResultType 'ParameterValue' -ToolTip 'File containing remote computer names for @file syntax; UNC paths are not enumerated during completion.')
    }
    Get-PsLogListPathCompletions -CurrentWord $CurrentWord -SpanText $SpanText -Extensions @() -ToolTip 'File containing remote computer names for @file syntax.' -Prefix '@' -Placeholder 'file' -StrandedAt:$StrandedAt
}

function Get-PsLogListCsvValueCompletions {
    param([string]$CurrentWord, [string[]]$Values, [string]$ToolTip)
    # After a top-level comma PowerShell parses an array literal: it replaces only the last segment, and it hands a
    # native command the literal's raw text, so a,b arrives as one argument but any quote in it arrives literally. Such a
    # segment is completed bare, and names that would need quoting there are withheld (quote the whole list instead).
    # Otherwise the whole word is replaced: the user's opening quote is kept, and unquoted text that PowerShell would
    # split or interpret gets single quotes.
    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput("x $CurrentWord", [ref]$tokens, [ref]$parseErrors)
    $comma = @($tokens | Where-Object { $_.Kind -eq 'Comma' }) | Select-Object -Last 1
    $inList = $null -ne $comma
    $word = if ($inList) { $CurrentWord.Substring($comma.Extent.EndOffset - 2) } else { $CurrentWord }
    $quote = if ($word -match '^[''"\u2018-\u201E]') { $word.Substring(0, 1) } else { '' }
    $typed = $word
    if ($quote) {
        [void][System.Management.Automation.Language.Parser]::ParseInput("x $word", [ref]$tokens, [ref]$parseErrors)
        $typed = if ($tokens.Count -gt 1 -and $tokens[1] -is [System.Management.Automation.Language.StringToken]) { $tokens[1].Value } else { $word.Substring(1) }
    }
    $commaIndex = if ($inList) { -1 } else { $typed.LastIndexOf(',') }
    $prefix = if ($commaIndex -ge 0) { $typed.Substring(0, $commaIndex + 1) } else { '' }
    $currentSegment = if ($commaIndex -ge 0) { $typed.Substring($commaIndex + 1) } else { $typed }
    $results = foreach ($value in @($Values)) {
        if (-not [string]::IsNullOrWhiteSpace($currentSegment) -and -not $value.StartsWith($currentSegment, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        $text = $prefix + $value
        # A placeholder such as <source>* is menu text only: it inserts an empty quoted value for a whole
        # word and is not offered for a list item, where nothing valid can stand in for it.
        $isPlaceholder = $value.StartsWith('<')
        if ($isPlaceholder -and ($inList -or $prefix)) { continue }
        $needsQuote = -not $isPlaceholder -and $value -match '[\s{}();,|&<>''"`$@#\u2018-\u201E]'
        if ($inList -and $needsQuote) { continue }
        $completionText = if ($isPlaceholder) {
            "''"
        } elseif ($inList) {
            $value
        } elseif ($quote -match '["\u201C-\u201E]') {
            $quote + ($text -replace '([`"$\u201C-\u201E])', '`$1') + $quote
        } elseif ($quote -or $needsQuote) {
            $open = if ($quote) { $quote } else { "'" }
            $open + ($text -replace '([''\u2018-\u201B])', '$1$1') + $open
        } else {
            $text
        }
        New-PsLogListCompletionResult -CompletionText $completionText -ListItemText $value -ResultType 'ParameterValue' -ToolTip $ToolTip
    }
    @($results)
}

function Complete-PsLogList {
    param(
        [string]$WordToComplete,
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    Initialize-PsLogListCompletionCatalog

    $state = Get-PsLogListArgumentState -CommandAst $CommandAst -WordToComplete $WordToComplete -CursorPosition $CursorPosition
    $currentWord = $state.CurrentWord
    $spanText = $state.SpanText
    $tokensBeforeCurrent = @($state.TokensBeforeCurrent)
    $switchLookup = @{}
    foreach ($spec in $script:PsLogListCompletionCatalog.Switches) { $switchLookup[$spec.Token.ToLowerInvariant()] = $spec }

    $used = @{}
    $valueContext = $null
    $remoteTarget = $null
    $eventLog = $null
    for ($i = 0; $i -lt $tokensBeforeCurrent.Count; $i++) {
        $token = $tokensBeforeCurrent[$i]
        # PsLogList reads '/u' like '-u'; '//host' is a computer, not a switch.
        $key = $token.ToLowerInvariant() -replace '^/(?=[a-z])', '-'
        if ($switchLookup.ContainsKey($key)) {
            $used[$key] = $true
            $spec = $switchLookup[$key]
            if ($spec.TakesValue) {
                if ($i -eq ($tokensBeforeCurrent.Count - 1)) { $valueContext = $spec.ValueKind; break }
                $i++
            }
            continue
        }

        if (-not $remoteTarget -and ($token -match '^[\\/]{2}' -or $token.StartsWith('@'))) {
            $remoteTarget = $token
            continue
        }

        if (-not $eventLog) { $eventLog = $token }
    }

    $remoteMode = [bool]$remoteTarget

    # Help ends the command line: PsLogList prints usage and ignores the rest. $null is a handled answer with no
    # completions, so PowerShell's file fallback does not run either.
    if ($used.ContainsKey('-?') -or $used.ContainsKey('/?')) {
        return $null
    }

    # Tab between a bare '@' and the path after it replaces only the '@': anything else would fuse with the typed
    # path, so keep the line as it is. A password slot still answers $null below, so nothing of it is echoed.
    if ($state.AtOnly -and $valueContext -ne 'Password') {
        return @(New-PsLogListCompletionResult -CompletionText '@' -ResultType 'ParameterValue' -ToolTip 'File containing remote computer names for @file syntax.')
    }

    # A '<name>' placeholder is menu text only: '<' is a redirection, so an empty quoted value is inserted to fill in.
    switch ($valueContext) {
        'User' {
            # A typed user name is echoed whole, never replaced by a placeholder.
            if (-not [string]::IsNullOrWhiteSpace($spanText)) {
                return @(New-PsLogListCompletionResult -CompletionText $spanText -ResultType 'ParameterValue' -ToolTip 'Remote user name.')
            }
            return @(
                New-PsLogListCompletionResult -CompletionText "''" -ListItemText '<username>' -ResultType 'ParameterValue' -ToolTip 'Remote user name.'
                New-PsLogListCompletionResult -CompletionText "''" -ListItemText '<domain\user>' -ResultType 'ParameterValue' -ToolTip 'Remote user name in Domain\User syntax.'
            )
        }
        'Password' {
            # A password is never offered, inserted or echoed, typed or not; $null is a handled answer with no
            # completions, so PowerShell's file fallback does not run either.
            return $null
        }
        'Date' {
            return @(Select-PsLogListPrefixMatch -Values $script:PsLogListCompletionCatalog.DateHints -CurrentWord $currentWord | ForEach-Object { New-PsLogListCompletionResult -CompletionText $(if ($_.StartsWith('<')) { "''" } else { $_ }) -ListItemText $_ -ResultType 'ParameterValue' -ToolTip 'Date in mm/dd/yy form.' })
        }
        'Number' {
            return @(Select-PsLogListPrefixMatch -Values $script:PsLogListCompletionCatalog.NumberHints -CurrentWord $currentWord | ForEach-Object { New-PsLogListCompletionResult -CompletionText $_ -ResultType 'ParameterValue' -ToolTip 'Numeric PsLogList value.' })
        }
        'Ids' {
            return Get-PsLogListCsvValueCompletions -CurrentWord $currentWord -Values $script:PsLogListCompletionCatalog.EventIdHints -ToolTip 'Comma-separated event IDs (up to 10).'
        }
        'Filter' {
            return @(Select-PsLogListPrefixMatch -Values $script:PsLogListCompletionCatalog.FilterHints -CurrentWord $currentWord | ForEach-Object { New-PsLogListCompletionResult -CompletionText $_ -ResultType 'ParameterValue' -ToolTip 'Event type filter letters, for example "we" for warning and error.' })
        }
        'ExportPath' {
            return Get-PsLogListPathCompletions -CurrentWord $currentWord -SpanText $spanText -Extensions @('.evt', '.evtx') -ToolTip 'Path for exported event log output.'
        }
        'SavedLogPath' {
            return Get-PsLogListPathCompletions -CurrentWord $currentWord -SpanText $spanText -Extensions @('.evt', '.evtx') -ToolTip 'Saved event log file path.'
        }
        'Delimiter' {
            return @(Select-PsLogListPrefixMatch -Values $script:PsLogListCompletionCatalog.DelimiterHints -CurrentWord $currentWord | ForEach-Object { New-PsLogListCompletionResult -CompletionText $(if ($_ -match '[,;|]') { "'$_'" } else { $_ }) -ListItemText $_ -ResultType 'ParameterValue' -ToolTip 'Delimiter used with -s.' })
        }
        'Sources' {
            $sourceValues = if ($remoteMode) {
                @('<event-source>') + $script:PsLogListCompletionCatalog.StaticSourceHints
            } else {
                @(@(Get-PsLogListSourceNameList -LogName $eventLog) + $script:PsLogListCompletionCatalog.StaticSourceHints | Sort-Object -Unique)
            }
            $sourceValues = @($sourceValues) + @('<source>*')
            return Get-PsLogListCsvValueCompletions -CurrentWord $currentWord -Values $sourceValues -ToolTip 'Comma-separated event source or publisher names; append * for a substring match.'
        }
    }

    if ($state.StrandedAt) {
        return Get-PsLogListAtFileCompletions -CurrentWord ('@' + $currentWord) -SpanText $spanText -StrandedAt
    }

    $typedWord = Remove-PsLogListOuterQuotes -Value $currentWord
    if ($typedWord.StartsWith('@')) {
        return Get-PsLogListAtFileCompletions -CurrentWord $currentWord -SpanText $spanText
    }

    $results = New-Object System.Collections.Generic.List[object]

    # An item of a computer list ('\\a,\\b') is another computer: the item under the cursor is completed or echoed,
    # never the whole list, and no switch, log name or @file joins the list.
    if ($state.ListItem) {
        foreach ($target in @('\\<computer>', '\\localhost', '\\*')) {
            if ([string]::IsNullOrEmpty($state.ListItem.Word) -or $target.StartsWith($state.ListItem.Word, [System.StringComparison]::OrdinalIgnoreCase)) {
                $targetText = if ($target -eq '\\<computer>') { '\\' } else { $target }
                [void]$results.Add((New-PsLogListCompletionResult -CompletionText $targetText -ListItemText $target -ResultType 'ParameterValue' -ToolTip 'Remote target for PsLogList (comma-separated list allowed).'))
            }
        }

        if ($results.Count -eq 0) {
            if ([string]::IsNullOrEmpty($state.ListItem.Span)) { return $null }
            [void]$results.Add((New-PsLogListCompletionResult -CompletionText $state.ListItem.Span -ResultType 'ParameterValue' -ToolTip 'Remote computer name.'))
        }

        return @($results.ToArray())
    }

    if (-not $remoteTarget) {
        foreach ($target in @('\\<computer>', '\\localhost', '\\*', '@file')) {
            if ([string]::IsNullOrWhiteSpace($currentWord) -or $target.StartsWith((Remove-PsLogListOuterQuotes -Value $currentWord), [System.StringComparison]::OrdinalIgnoreCase)) {
                # Metasyntax stays the menu label: '\\<computer>' inserts the '\\' to type the name after, and a bare
                # '@file' would be a splat, so the quoted start of a local @file path is inserted, which a second Tab
                # completes.
                $targetText = switch ($target) { '\\<computer>' { '\\' } '@file' { "'@.\'" } default { $target } }
                [void]$results.Add((New-PsLogListCompletionResult -CompletionText $targetText -ListItemText $target -ResultType 'ParameterValue' -ToolTip 'Remote target placeholder for PsLogList (comma-separated list allowed).'))
            }
        }
    }

    # A UNC-shaped word (\\ or //) is a computer name or a network path, never a switch or log name. When no target
    # matches it is echoed, so PowerShell's own file fallback does not go to the network.
    if ($typedWord -match '^[\\/]{2}') {
        if ($results.Count -eq 0) {
            [void]$results.Add((New-PsLogListCompletionResult -CompletionText $spanText -ResultType 'ParameterValue' -ToolTip 'Remote computer name.'))
        }
        return @($results.ToArray())
    }

    foreach ($spec in $script:PsLogListCompletionCatalog.Switches) {
        $key = $spec.Token.ToLowerInvariant()
        if ($used.ContainsKey($key)) { continue }
        if (($key -in @('-u', '-p')) -and -not $remoteTarget) { continue }
        if ($key -eq '-t' -and -not $used.ContainsKey('-s')) { continue }
        if ($key -eq '-e' -and $used.ContainsKey('-i')) { continue }
        if ($key -eq '-i' -and $used.ContainsKey('-e')) { continue }
        # -w waits for new events on the local system only.
        if ($key -eq '-w' -and $remoteMode) { continue }
        $isTerminal = [bool]($spec.PSObject.Properties['Terminal'] -and $spec.Terminal)
        if ($isTerminal -and $tokensBeforeCurrent.Count -gt 0) { continue }
        if (-not [string]::IsNullOrWhiteSpace($currentWord) -and -not $spec.Token.StartsWith($currentWord, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        [void]$results.Add((New-PsLogListCompletionResult -CompletionText $spec.Token -ResultType 'ParameterName' -ToolTip $spec.Description))
    }

    # A switch-shaped word is complete here: no log name starts with '-' or '/', so the log-name catalog is not read.
    if ($currentWord -match '^[-/]') {
        return @($results.ToArray())
    }

    if (-not $eventLog) {
        $logHints = @($script:PsLogListCompletionCatalog.StaticLogHints)
        if (-not $remoteMode) { $logHints += Get-PsLogListLogNameList }
        $logToolTip = if ($used.ContainsKey('-l')) {
            'Event log name that tells PsLogList how to interpret the saved log file.'
        } elseif ($remoteMode) {
            'Event log name hint.'
        } else {
            'Local event log name.'
        }
        $typedLog = Remove-PsLogListOuterQuotes -Value $currentWord
        foreach ($log in ($logHints | Sort-Object -Unique)) {
            if ([string]::IsNullOrWhiteSpace($typedLog) -or $log.StartsWith($typedLog, [System.StringComparison]::OrdinalIgnoreCase)) {
                [void]$results.Add((New-PsLogListCompletionResult -CompletionText (ConvertTo-PsLogListQuotedValue -Value $log) -ListItemText $log -ResultType 'ParameterValue' -ToolTip $logToolTip))
            }
        }
    }

    @($results.ToArray())
}


Register-ArgumentCompleter -Native -CommandName @('psloglist', 'psloglist.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $results = @(Complete-PsLogList -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition)
    # An empty answer hands the word to PowerShell's file completion, which enumerates a UNC word
    # (\\host\share or //host/share, bare or FileSystem::-qualified) on the network; $null is a
    # handled answer that stops it.
    if ($results.Count -eq 0 -and [string]$wordToComplete -match '^[''"]?@?((Microsoft\.PowerShell\.Core\\)?FileSystem::)?[\\/]{2}') {
        return $null
    }

    $results
}
