# accesschk tab completion for PowerShell
# Native completer for AccessChk with safe mode-aware values and local hints.

Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name AccessChkCompletionCatalog -Scope Script -ErrorAction Ignore)) {
    $script:AccessChkCompletionCatalog = @{
        Switches            = @(
            @{ Token = '-a'; Description = 'Treat the name as a Windows account right.' }
            @{ Token = '-c'; Description = 'Treat the name as a Windows service.' }
            @{ Token = '-d'; Description = 'Only process directories or top-level keys.' }
            @{ Token = '-e'; Description = 'Only show explicitly set integrity levels.' }
            @{ Token = '-f'; Description = 'After -p, show full token details; otherwise filter by comma-separated accounts.' }
            @{ Token = '-h'; Description = 'Treat the name as a file or printer share.' }
            @{ Token = '-i'; Description = 'Ignore inherited ACE-only objects when showing full descriptors.' }
            @{ Token = '-k'; Description = 'Treat the name as a registry key.' }
            @{ Token = '-l'; Description = 'Show the full security descriptor.' }
            @{ Token = '-L'; Description = 'Show the full security descriptor in SDDL format.' }
            @{ Token = '-m'; Description = 'Treat the name as an event log.' }
            @{ Token = '-n'; Description = 'Show only objects that have no access.' }
            @{ Token = '-o'; Description = 'Treat the name as an Object Manager namespace object.' }
            @{ Token = '-p'; Description = 'Treat the name as a process name or PID.' }
            @{ Token = '-nobanner'; Description = 'Do not display the startup banner.' }
            @{ Token = '-r'; Description = 'Show only objects that have read access.' }
            @{ Token = '-s'; Description = 'Recurse.' }
            @{ Token = '-t'; Description = 'After -o, filter by object type; after -p, show threads.' }
            @{ Token = '-u'; Description = 'Suppress errors.' }
            @{ Token = '-v'; Description = 'Verbose output.' }
            @{ Token = '-w'; Description = 'Show only objects that have write access.' }
            @{ Token = '-?'; Description = 'Show AccessChk help.' }
            @{ Token = '/?'; Description = 'Show AccessChk help.' }
        )
        ModeTokens          = @('-a', '-c', '-h', '-k', '-m', '-o', '-p')
        ProcessCache        = @()
        ProcessCacheUpdated = $null
        ProcessCacheTtl     = 5
        ServiceCache        = @()
        ServiceCacheUpdated = $null
        ServiceCacheTtl     = 30
        RegistryRoots       = @(
            @{ Token = 'HKLM\'; ProviderPath = 'Registry::HKEY_LOCAL_MACHINE'; Description = 'HKEY_LOCAL_MACHINE' }
            @{ Token = 'HKCU\'; ProviderPath = 'Registry::HKEY_CURRENT_USER'; Description = 'HKEY_CURRENT_USER' }
            @{ Token = 'HKCR\'; ProviderPath = 'Registry::HKEY_CLASSES_ROOT'; Description = 'HKEY_CLASSES_ROOT' }
            @{ Token = 'HKU\'; ProviderPath = 'Registry::HKEY_USERS'; Description = 'HKEY_USERS' }
            @{ Token = 'HKCC\'; ProviderPath = 'Registry::HKEY_CURRENT_CONFIG'; Description = 'HKEY_CURRENT_CONFIG' }
        )
        EventLogNames       = @('Application', 'System', 'Security', 'Setup', 'ForwardedEvents', '*')
        ShareNames          = @('*', 'ADMIN$', 'C$', 'IPC$', '<share>')
        AccountRights       = @('*', 'SeBackupPrivilege', 'SeDebugPrivilege', 'SeServiceLogonRight', 'SeShutdownPrivilege', '<account-right>')
        ObjectTypes         = @('Section', 'Directory', 'Event', 'File', 'Key', 'Mutant', 'Semaphore', 'SymbolicLink', 'Type', 'WindowStation')
        ObjectRoots         = @('\', '\BaseNamedObjects', '\KnownDlls', '\RPC Control', '\Sessions\', '<object-path>')
        AccountSamples      = @('Everyone', 'Users', 'Administrators', 'SYSTEM', '<username>')
    }
}

function New-AccessChkCompletionResult {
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

function Remove-AccessChkOuterQuotes {
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    if ($Value.Length -ge 2 -and $Value.StartsWith('"') -and $Value.EndsWith('"')) {
        return $Value.Substring(1, $Value.Length - 2)
    }

    $Value.TrimStart('"')
}

function ConvertFrom-AccessChkTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]') {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    # A quote closed mid-word ('sp ace'\s) is more than one string; keep the raw text so it
    # matches nothing rather than completing from the first part and dropping the rest.
    if ($tokens[0].Extent.EndOffset -lt $Value.Length) {
        return $Value
    }

    $tokens[0].Value
}

function ConvertTo-AccessChkQuotedValue {
    # Renders a value as one PowerShell argument: bare when safe and no quote was typed,
    # otherwise in the quote the user typed (single by default). PowerShell reads ' and
    # U+2018-U+201B as single quotes and " and U+201C-U+201E as double quotes.
    param(
        [string]$Value,
        [string]$QuoteChar = ''
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

    if (-not $QuoteChar) {
        if ($Value -notmatch '[\s{}();,|&<>''"`$@#\u2018-\u201E]|^[-\u2013-\u2015]') {
            return $Value
        }

        $QuoteChar = "'"
    }

    if ($QuoteChar -match '^[''\u2018-\u201B]$') {
        return $QuoteChar + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $QuoteChar
    }

    $QuoteChar + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $QuoteChar
}

function Get-AccessChkTokenState {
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
        # PowerShell reads ' and U+2018-U+201B as single quotes, " and U+201C-U+201E as double quotes.
        $quoteKind = if ($character -match '[''\u2018-\u201B]') { [char]39 } elseif ($character -match '["\u201C-\u201E]') { [char]34 } else { [char]0 }
        if ($quoteKind -ne [char]0) {
            if ($quoteChar -eq [char]0) {
                $quoteChar = $quoteKind
            } elseif ($quoteChar -eq $quoteKind) {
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

    $hasTrailingSpace = $prefix -match '\s$'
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

function Get-AccessChkArgumentsFromTokenState {
    param([pscustomobject]$TokenState)

    if (-not $TokenState) {
        return [pscustomobject]@{
            ArgumentsBeforeCurrent = @()
            CurrentArgument        = ''
        }
    }

    [pscustomobject]@{
        ArgumentsBeforeCurrent = @($TokenState.TokensBeforeCurrent | Select-Object -Skip 1)
        CurrentArgument        = $TokenState.CurrentToken
    }
}

function Get-AccessChkUniqueCompletions {
    param([object[]]$Results)

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $unique = New-Object System.Collections.Generic.List[object]

    foreach ($result in $Results) {
        if ($null -eq $result) {
            continue
        }

        if (-not $seen.Add($result.CompletionText)) {
            continue
        }

        [void]$unique.Add($result)
    }

    @($unique.ToArray())
}

function Get-AccessChkStaticValueResults {
    param(
        [string]$CurrentValue,
        [string[]]$Values,
        [string]$ToolTip
    )

    # Each value is inserted as one literal argument ('\RPC Control' is one object name), in
    # the quote the user typed; the raw value stays the list text.
    $typedValue = ConvertFrom-AccessChkTypedWord -Value $CurrentValue
    $quoteChar = if ($CurrentValue -match '^[''"\u2018-\u201E]') { $CurrentValue.Substring(0, 1) } else { '' }
    $results = New-Object System.Collections.Generic.List[object]

    foreach ($value in $Values) {
        if (-not [string]::IsNullOrWhiteSpace($typedValue) -and
            -not $value.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        [void]$results.Add((New-AccessChkCompletionResult -CompletionText (ConvertTo-AccessChkQuotedValue -Value $value -QuoteChar $quoteChar) -ListItemText $value -ResultType 'ParameterValue' -ToolTip $ToolTip))
    }

    if ($results.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($CurrentValue)) {
        [void]$results.Add((New-AccessChkCompletionResult -CompletionText $CurrentValue -ListItemText $CurrentValue -ResultType 'ParameterValue' -ToolTip $ToolTip))
    }

    @($results.ToArray())
}

function Get-AccessChkAccountListResults {
    # -f takes one comma-separated account list and only its last segment completes. PowerShell
    # replaces just that segment of a bare 'a,b' (an array literal) but the whole word when it
    # is quoted, so only a quoted candidate carries the earlier segments.
    param(
        [string]$CurrentWord,
        [string]$WordSuffix
    )

    $toolTip = 'Comma-separated account filter.'
    $quoteChar = if ($CurrentWord -match '^[''"\u2018-\u201E]') { $CurrentWord.Substring(0, 1) } else { '' }
    if ($quoteChar -and $WordSuffix -and $WordSuffix -notmatch '^[''"\u2018-\u201E]$') {
        # The cursor sits before more of the quoted list; a candidate would replace that text
        # too, so echo the whole word instead.
        $wholeWord = $CurrentWord + $WordSuffix
        return @(New-AccessChkCompletionResult -CompletionText $wholeWord -ListItemText $wholeWord -ResultType 'ParameterValue' -ToolTip $toolTip)
    }

    $typedValue = ConvertFrom-AccessChkTypedWord -Value $CurrentWord
    $separatorIndex = $typedValue.LastIndexOf(',')
    $head = if ($quoteChar) { $typedValue.Substring(0, $separatorIndex + 1) } else { '' }
    $segment = $typedValue.Substring($separatorIndex + 1)

    $results = @(
        foreach ($value in @('Everyone', 'Users', 'Administrators', 'SYSTEM', '<account[,account...]>')) {
            if ($value.StartsWith($segment, [System.StringComparison]::OrdinalIgnoreCase)) {
                New-AccessChkCompletionResult -CompletionText (ConvertTo-AccessChkQuotedValue -Value ($head + $value) -QuoteChar $quoteChar) -ListItemText $value -ResultType 'ParameterValue' -ToolTip $toolTip
            }
        }
    )

    if ($results.Count -eq 0 -and -not [string]::IsNullOrEmpty($CurrentWord)) {
        $echo = if ($quoteChar) { $CurrentWord } else { $segment }
        $results = @(New-AccessChkCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip $toolTip)
    }

    $results
}

function Test-AccessChkLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a
    # UNC path in either spelling (\\ or //), a mapped network drive, an unknown drive or a
    # non-FileSystem provider is ruled out before any provider call could reach it.
    param([string]$Path)

    if ($Path -match '^[\\/]{2}') {
        return $false
    }

    $provider = $null
    $drive = $null
    $errorCountBefore = $Error.Count
    try {
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
    } catch {
        # An unknown drive or provider is an expected miss while completing, not a fault to
        # leave behind in $Error.
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }

        return $false
    }

    if ($provider.Name -ne 'FileSystem' -or $resolved -match '^[\\/]{2}') {
        return $false
    }

    $root = [System.IO.Path]::GetPathRoot($resolved)
    if ([string]::IsNullOrEmpty($root)) {
        return $false
    }

    [System.IO.DriveInfo]::new($root).DriveType -ne [System.IO.DriveType]::Network
}

function Get-AccessChkPathCompletions {
    param(
        [string]$CurrentWord,
        [string]$ToolTip,
        [string]$Placeholder = '<path>'
    )

    $typedValue = ConvertFrom-AccessChkTypedWord -Value $CurrentWord
    $quoteChar = if ($CurrentWord -match '^[''"\u2018-\u201E]') { $CurrentWord.Substring(0, 1) } else { '' }
    $results = New-Object System.Collections.Generic.List[object]

    # Split the typed text at its last separator and keep the directory part exactly as typed
    # (.\, ./, ..\, C:/...), so accepting a candidate never deletes typed text.
    $separatorIndex = $typedValue.LastIndexOfAny([char[]]@('\', '/'))
    $typedDirectory = $typedValue.Substring(0, $separatorIndex + 1)
    $leaf = $typedValue.Substring($separatorIndex + 1)
    $parentPath = if ($typedDirectory) { $typedDirectory } else { '.' }

    # Only a local file system directory is enumerated; anything else gets the typed-text echo.
    $items = if (Test-AccessChkLocalDirectory -Path $parentPath) { @(Get-ChildItem -LiteralPath $parentPath -ErrorAction Ignore) } else { @() }

    foreach ($item in $items) {
        if (-not [string]::IsNullOrWhiteSpace($leaf) -and
            -not $item.Name.StartsWith($leaf, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $candidatePath = $typedDirectory + $item.Name
        # A bare relative name starting with a dash would be read as a parameter; anchor it
        # to the current directory the way PowerShell's own file completion does.
        if (-not $typedDirectory -and $item.Name -match '^[-\u2013-\u2015]') {
            $candidatePath = '.' + [System.IO.Path]::DirectorySeparatorChar + $candidatePath
        }

        if ($item.PSIsContainer) {
            $candidatePath += '\'
        }

        $completionText = ConvertTo-AccessChkQuotedValue -Value $candidatePath -QuoteChar $quoteChar
        $itemToolTip = if ($item.PSIsContainer) { 'Directory path.' } else { 'File path.' }
        [void]$results.Add((New-AccessChkCompletionResult -CompletionText $completionText -ListItemText $candidatePath -ResultType 'ParameterValue' -ToolTip $itemToolTip))
    }

    if ($results.Count -eq 0) {
        if ([string]::IsNullOrWhiteSpace($CurrentWord)) {
            [void]$results.Add((New-AccessChkCompletionResult -CompletionText $Placeholder -ListItemText $Placeholder -ResultType 'ParameterValue' -ToolTip $ToolTip))
        } else {
            [void]$results.Add((New-AccessChkCompletionResult -CompletionText $CurrentWord -ListItemText $CurrentWord -ResultType 'ParameterValue' -ToolTip $ToolTip))
        }
    }

    @($results.ToArray())
}

function Update-AccessChkProcessCache {
    $lastUpdated = $script:AccessChkCompletionCatalog.ProcessCacheUpdated
    if ($null -ne $lastUpdated -and $script:AccessChkCompletionCatalog.ProcessCache.Count -gt 0 -and ((Get-Date) - $lastUpdated).TotalSeconds -lt $script:AccessChkCompletionCatalog.ProcessCacheTtl) {
        return
    }

    try {
        $entries = New-Object System.Collections.Generic.List[string]
        foreach ($process in (Get-Process -ErrorAction Stop | Sort-Object -Property ProcessName)) {
            if (-not [string]::IsNullOrWhiteSpace($process.ProcessName)) {
                [void]$entries.Add($process.ProcessName)
            }
            [void]$entries.Add($process.Id.ToString())
        }

        $script:AccessChkCompletionCatalog.ProcessCache = @($entries | Sort-Object -Unique)
        $script:AccessChkCompletionCatalog.ProcessCacheUpdated = Get-Date
    } catch {
        $script:AccessChkCompletionCatalog.ProcessCache = @()
    }
}

function Update-AccessChkServiceCache {
    $lastUpdated = $script:AccessChkCompletionCatalog.ServiceCacheUpdated
    if ($null -ne $lastUpdated -and $script:AccessChkCompletionCatalog.ServiceCache.Count -gt 0 -and ((Get-Date) - $lastUpdated).TotalSeconds -lt $script:AccessChkCompletionCatalog.ServiceCacheTtl) {
        return
    }

    try {
        $script:AccessChkCompletionCatalog.ServiceCache = @(
            Get-Service -ErrorAction Stop |
                Select-Object -ExpandProperty Name |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                Sort-Object -Unique
        )
        $script:AccessChkCompletionCatalog.ServiceCacheUpdated = Get-Date
    } catch {
        $script:AccessChkCompletionCatalog.ServiceCache = @()
    }
}

function Get-AccessChkRegistryCompletions {
    param([string]$CurrentWord)

    $typedValue = ConvertFrom-AccessChkTypedWord -Value $CurrentWord
    $quoteChar = if ($CurrentWord -match '^[''"\u2018-\u201E]') { $CurrentWord.Substring(0, 1) } else { '' }
    $results = New-Object System.Collections.Generic.List[object]

    foreach ($root in $script:AccessChkCompletionCatalog.RegistryRoots) {
        if ([string]::IsNullOrWhiteSpace($typedValue) -or
            $root.Token.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            [void]$results.Add((New-AccessChkCompletionResult -CompletionText (ConvertTo-AccessChkQuotedValue -Value $root.Token -QuoteChar $quoteChar) -ListItemText $root.Token -ResultType 'ParameterValue' -ToolTip $root.Description))
        }
    }

    $rootMatch = $null
    foreach ($root in $script:AccessChkCompletionCatalog.RegistryRoots) {
        if ($typedValue.StartsWith($root.Token, [System.StringComparison]::OrdinalIgnoreCase)) {
            $rootMatch = $root
            break
        }
    }

    if ($rootMatch) {
        $relativePath = $typedValue.Substring($rootMatch.Token.Length)
        $relativeParent = ''
        $leaf = ''

        if (-not [string]::IsNullOrWhiteSpace($relativePath)) {
            if ($relativePath.EndsWith('\')) {
                $relativeParent = $relativePath.TrimEnd('\')
            } else {
                $candidateParent = Split-Path -Path $relativePath -Parent
                if ([string]::IsNullOrWhiteSpace($candidateParent)) {
                    $leaf = $relativePath
                } else {
                    $relativeParent = $candidateParent
                    $leaf = Split-Path -Path $relativePath -Leaf
                }
            }
        }

        $providerParent = $rootMatch.ProviderPath
        if (-not [string]::IsNullOrWhiteSpace($relativeParent)) {
            $providerParent = Join-Path -Path $providerParent -ChildPath $relativeParent
        }

        try {
            $children = @(Get-ChildItem -LiteralPath $providerParent -ErrorAction Ignore)
        } catch {
            $children = @()
        }

        foreach ($child in $children) {
            if (-not $child.PSIsContainer) {
                continue
            }

            if (-not [string]::IsNullOrWhiteSpace($leaf) -and
                -not $child.PSChildName.StartsWith($leaf, [System.StringComparison]::OrdinalIgnoreCase)) {
                continue
            }

            $baseToken = $rootMatch.Token
            if (-not [string]::IsNullOrWhiteSpace($relativeParent)) {
                $baseToken += ($relativeParent.TrimEnd('\') + '\')
            }

            $candidate = $baseToken + $child.PSChildName
            [void]$results.Add((New-AccessChkCompletionResult -CompletionText (ConvertTo-AccessChkQuotedValue -Value $candidate -QuoteChar $quoteChar) -ListItemText $candidate -ResultType 'ParameterValue' -ToolTip 'Registry key path.'))
        }
    }

    if ($results.Count -eq 0) {
        if ([string]::IsNullOrWhiteSpace($CurrentWord)) {
            [void]$results.Add((New-AccessChkCompletionResult -CompletionText 'HKLM\' -ListItemText 'HKLM\' -ResultType 'ParameterValue' -ToolTip 'Registry key path.'))
        } else {
            [void]$results.Add((New-AccessChkCompletionResult -CompletionText $CurrentWord -ListItemText $CurrentWord -ResultType 'ParameterValue' -ToolTip 'Registry key path.'))
        }
    }

    @($results.ToArray())
}

function Get-AccessChkCommandState {
    param([string[]]$ArgumentsBeforeCurrent)

    $usedTokens = @{}
    $positionals = New-Object System.Collections.Generic.List[string]
    $mode = $null
    $valueContext = $null

    for ($index = 0; $index -lt $ArgumentsBeforeCurrent.Count; $index++) {
        $token = $ArgumentsBeforeCurrent[$index]
        if ([string]::IsNullOrWhiteSpace($token)) {
            continue
        }

        $lookup = $token.ToLowerInvariant()
        $usedTokens[$lookup] = $true

        if ($lookup -in @('-?', '/?')) {
            continue
        }

        if ($lookup -in $script:AccessChkCompletionCatalog.ModeTokens -and -not $mode) {
            $mode = $lookup
            continue
        }

        if ($lookup -eq '-f') {
            if ($mode -ne '-p') {
                if ($index -eq ($ArgumentsBeforeCurrent.Count - 1)) {
                    $valueContext = '-f'
                    break
                }

                $index++
            }

            continue
        }

        if ($lookup -eq '-t') {
            if ($mode -ne '-p') {
                if ($index -eq ($ArgumentsBeforeCurrent.Count - 1)) {
                    $valueContext = '-t'
                    break
                }

                $index++
            }

            continue
        }

        if ($lookup.StartsWith('-') -or $lookup.StartsWith('/')) {
            continue
        }

        $positionals.Add($token)
    }

    [pscustomobject]@{
        UsedTokens   = $usedTokens
        Mode         = $mode
        ValueContext = $valueContext
        Positionals  = @($positionals.ToArray())
    }
}

function Test-AccessChkPathLikeValue {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    $trimmedValue = Remove-AccessChkOuterQuotes -Value $Value
    $trimmedValue -match '^[A-Za-z]:\\|^[.]{1,2}(\\|/)|^[\\/]|[*?]'
}

function Complete-AccessChk {
    param(
        [string]$WordToComplete,
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $line = if ($CommandAst.Extent -and $null -ne $CommandAst.Extent.Text) { $CommandAst.Extent.Text } else { $CommandAst.ToString() }
    $relativeCursor = $CursorPosition - $CommandAst.Extent.StartOffset
    if ($relativeCursor -gt $line.Length) {
        $line = $line.PadRight($relativeCursor)
    }
    $tokenState = Get-AccessChkTokenState -Line $line -CursorPosition $relativeCursor
    $argumentsState = Get-AccessChkArgumentsFromTokenState -TokenState $tokenState
    $state = Get-AccessChkCommandState -ArgumentsBeforeCurrent $argumentsState.ArgumentsBeforeCurrent
    $currentWord = $argumentsState.CurrentArgument
    $currentValue = Remove-AccessChkOuterQuotes -Value $currentWord

    if ($state.ValueContext -eq '-f') {
        $wordSuffix = ''
        foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
            $extent = $element.Extent
            if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -lt $extent.EndOffset) {
                $wordSuffix = $extent.Text.Substring($CursorPosition - $extent.StartOffset)
                break
            }
        }

        return Get-AccessChkAccountListResults -CurrentWord $currentWord -WordSuffix $wordSuffix
    }

    # Outside the -f list, a bare 'a,b' is still one argument to accesschk, but PowerShell
    # replaces only its last segment (an array literal element). No whole-argument candidate
    # fits that span, so echo the segment and accepting changes nothing.
    if ($currentWord -notmatch '^[-''"\u2018-\u201E]' -and $currentWord.Contains(',')) {
        $segment = $currentWord.Substring($currentWord.LastIndexOf(',') + 1)
        if (-not $segment) {
            return @()
        }

        return @(New-AccessChkCompletionResult -CompletionText $segment -ListItemText $segment -ResultType 'ParameterValue' -ToolTip 'One segment of a comma-separated argument.')
    }

    if ($state.ValueContext) {
        switch ($state.ValueContext) {
            '-t' { return Get-AccessChkStaticValueResults -CurrentValue $currentWord -Values $script:AccessChkCompletionCatalog.ObjectTypes -ToolTip 'Object Manager object type filter.' }
        }
    }

    $results = New-Object System.Collections.Generic.List[object]

    # '//host/share' is a UNC path, not a slash switch: it takes the path route, which echoes it
    # without enumeration so PowerShell's own file completion does not retry it either.
    $isSlashSwitch = $currentWord.StartsWith('/') -and -not $currentWord.StartsWith('//')
    if (-not $currentWord.StartsWith('-') -and -not $isSlashSwitch) {
        switch ($state.Mode) {
            '-a' {
                $results.AddRange(@(Get-AccessChkStaticValueResults -CurrentValue $currentWord -Values $script:AccessChkCompletionCatalog.AccountRights -ToolTip 'Account right name or * for all rights.'))
            }
            '-c' {
                Update-AccessChkServiceCache
                $serviceValues = @('*', 'scmanager') + $script:AccessChkCompletionCatalog.ServiceCache
                $results.AddRange(@(Get-AccessChkStaticValueResults -CurrentValue $currentWord -Values $serviceValues -ToolTip 'Service name, scmanager, or * for all services.'))
            }
            '-h' {
                $results.AddRange(@(Get-AccessChkStaticValueResults -CurrentValue $currentWord -Values $script:AccessChkCompletionCatalog.ShareNames -ToolTip 'Share name or * for all shares.'))
            }
            '-k' {
                $results.AddRange(@(Get-AccessChkRegistryCompletions -CurrentWord $currentWord))
            }
            '-m' {
                $results.AddRange(@(Get-AccessChkStaticValueResults -CurrentValue $currentWord -Values $script:AccessChkCompletionCatalog.EventLogNames -ToolTip 'Event log name or * for all event logs.'))
            }
            '-o' {
                $results.AddRange(@(Get-AccessChkStaticValueResults -CurrentValue $currentWord -Values $script:AccessChkCompletionCatalog.ObjectRoots -ToolTip 'Object Manager namespace path.'))
            }
            '-p' {
                Update-AccessChkProcessCache
                $processValues = @('*') + $script:AccessChkCompletionCatalog.ProcessCache + @('<process-or-pid>')
                $results.AddRange(@(Get-AccessChkStaticValueResults -CurrentValue $currentWord -Values $processValues -ToolTip 'Process name, PID, or * for all processes.'))
            }
            default {
                if ($state.Positionals.Count -eq 0) {
                    $results.AddRange(@(Get-AccessChkStaticValueResults -CurrentValue $currentWord -Values $script:AccessChkCompletionCatalog.AccountSamples -ToolTip 'User or group name for effective-permission calculation.'))
                    $results.AddRange(@(Get-AccessChkPathCompletions -CurrentWord $currentWord -ToolTip 'File system path, named pipe path, or other securable object path.' -Placeholder '<path>'))
                } elseif (($state.Positionals.Count -eq 1) -and -not (Test-AccessChkPathLikeValue -Value $state.Positionals[0])) {
                    $results.AddRange(@(Get-AccessChkPathCompletions -CurrentWord $currentWord -ToolTip 'File system path, named pipe path, or other securable object path.' -Placeholder '<path>'))
                } else {
                    $results.AddRange(@(Get-AccessChkPathCompletions -CurrentWord $currentWord -ToolTip 'File system path, named pipe path, or other securable object path.' -Placeholder '<path>'))
                }
            }
        }
    }

    # An empty word directly inside a mode value slot (-c, -p, ...) is a value, not an option.
    $wantsSwitches = $currentWord.StartsWith('-') -or $isSlashSwitch -or
        ([string]::IsNullOrEmpty($currentWord) -and -not $state.Mode)
    if ($wantsSwitches) {
        foreach ($switchSpec in $script:AccessChkCompletionCatalog.Switches) {
            if (-not $switchSpec.Token.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                continue
            }

            $lowerToken = $switchSpec.Token.ToLowerInvariant()
            if (($lowerToken -eq '-t') -and -not ($state.Mode -in @('-o', '-p'))) {
                continue
            }

            if (($lowerToken -eq '-f') -and $state.UsedTokens.ContainsKey('-f')) {
                continue
            }

            if (($lowerToken -eq '-?' -or $lowerToken -eq '/?') -and $state.UsedTokens.Count -gt 0 -and -not [string]::IsNullOrEmpty($currentWord)) {
                continue
            }

            [void]$results.Add((New-AccessChkCompletionResult -CompletionText $switchSpec.Token -ListItemText $switchSpec.Token -ResultType 'ParameterName' -ToolTip $switchSpec.Description))
        }
    }

    Get-AccessChkUniqueCompletions -Results @($results.ToArray())
}

Register-ArgumentCompleter -Native -CommandName @('accesschk', 'accesschk.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-AccessChk -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
