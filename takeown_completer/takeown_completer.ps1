<#
.SYNOPSIS
    Registers a native PowerShell argument completer for takeown.

.DESCRIPTION
    Provides a static-first native completer for `takeown` and `takeown.exe`.

    The completer covers:
    - slash-style switch completion
    - switch/value state transitions for `/S`, `/U`, `/P`, `/F`, and `/D`
    - local file and directory completion for `/F`
    - real values only: placeholders such as <user> are never inserted, a remote path is echoed
      as typed, and the password slot is never completed

    The script keeps its top level compatible with `Import-CompleterScript`.
#>

Set-StrictMode -Version 2.0

function New-TakeownCompletionResult {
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
        $ToolTip = $ListItemText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $ListItemText,
        $ResultType,
        $ToolTip
    )
}

function Remove-TakeownOuterQuotes {
    param([string]$Value)

    if ($null -eq $Value) {
        return ''
    }

    $Value.Trim([char[]]@([char]34, [char]39))
}

function ConvertFrom-TakeownTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]') {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    $tokens[0].Value
}

function ConvertTo-TakeownQuotedValue {
    # Renders a value as one PowerShell argument: bare when safe and no quote was typed,
    # otherwise in the quote the user typed (single by default). Whitespace or an argument-mode
    # metacharacter (hidden items such as C:\$Recycle.Bin and ~$name.docx lock files included)
    # would otherwise split or expand the path; a leading dash would read as a parameter.
    # PowerShell reads ' and U+2018-U+201B as single quotes and " and U+201C-U+201E as double.
    param(
        [string]$Value,
        [string]$QuoteChar = ''
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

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

function Get-TakeownArgumentState {
    # The words as the PowerShell parser split them. Settled words (ending before the cursor)
    # are read by the value takeown receives: a quoted or escaped constant by its value ('/S'
    # is /S), anything else by its text; nothing is evaluated. The active word is the element
    # under the cursor, cut at the cursor, so a space inside an open quote stays part of it.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $before = New-Object System.Collections.Generic.List[string]
    $current = ''
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.EndOffset -lt $CursorPosition) {
            $value = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $extent.Text }
            $before.Add($value)
            continue
        }

        if ($extent.StartOffset -lt $CursorPosition) {
            $current = $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }

        break
    }

    [pscustomobject]@{
        ArgumentsBeforeCurrent = @($before.ToArray())
        CurrentArgument        = $current
    }
}

function Get-TakeownCatalog {
    if (Get-Variable -Name TakeownCompletionCatalog -Scope Script -ErrorAction Ignore) {
        return $script:TakeownCompletionCatalog
    }

    $switches = @(
        [pscustomobject]@{ Token = '/S';       Description = 'Specifies the remote system to connect to.'; ValueKind = 'System'; OptionalValue = $false }
        [pscustomobject]@{ Token = '/U';       Description = 'Specifies the user context under which the command should execute. Documented after /S.'; ValueKind = 'User'; OptionalValue = $false }
        [pscustomobject]@{ Token = '/P';       Description = 'Specifies the password for the given user context. Prompts if omitted, so the value may be left out. Documented after /U.'; ValueKind = 'Password'; OptionalValue = $true }
        [pscustomobject]@{ Token = '/F';       Description = 'Specifies the file or directory name pattern; sharename\filename with /S.'; ValueKind = 'Path'; OptionalValue = $false }
        [pscustomobject]@{ Token = '/A';       Description = 'Gives ownership to the Administrators group instead of the current user.' }
        [pscustomobject]@{ Token = '/R';       Description = 'Operates on files in the specified directory and all subdirectories.' }
        [pscustomobject]@{ Token = '/D';       Description = 'Default answer (Y or N) used during recursive processing when list-folder permission is missing. Requires /R.'; ValueKind = 'Prompt'; OptionalValue = $false }
        [pscustomobject]@{ Token = '/SKIPSL';  Description = 'Do not follow symbolic links. Only applicable with /R.' }
        [pscustomobject]@{ Token = '/?';       Description = 'Displays takeown help.' }
    )

    $switchLookup = @{}
    foreach ($switch in $switches) {
        $switchLookup[$switch.Token.ToUpperInvariant()] = $switch
    }

    $systemSuggestions = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($env:COMPUTERNAME)) {
        $systemSuggestions.Add($env:COMPUTERNAME)
    }

    $userSuggestions = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($env:USERNAME)) {
        $userSuggestions.Add($env:USERNAME)
    }
    if (-not [string]::IsNullOrWhiteSpace($env:USERDOMAIN) -and -not [string]::IsNullOrWhiteSpace($env:USERNAME)) {
        $userSuggestions.Add($env:USERDOMAIN + '\' + $env:USERNAME)
    }

    $script:TakeownCompletionCatalog = [pscustomobject]@{
        Switches           = $switches
        SwitchLookup       = $switchLookup
        SystemSuggestions  = @($systemSuggestions | Select-Object -Unique)
        UserSuggestions    = @($userSuggestions | Select-Object -Unique)
        PromptSuggestions  = @('Y', 'N')
    }

    $script:TakeownCompletionCatalog
}

function Get-TakeownPendingValueSwitch {
    param([string[]]$ArgumentsBeforeCurrent)

    if ($ArgumentsBeforeCurrent.Count -eq 0) {
        return $null
    }

    $lastArgument = $ArgumentsBeforeCurrent[$ArgumentsBeforeCurrent.Count - 1]
    Get-TakeownValueSwitchName -Argument $lastArgument
}

function Get-TakeownValueSwitchName {
    param([string]$Argument)

    if ([string]::IsNullOrWhiteSpace($Argument)) {
        return $null
    }

    switch ($Argument.ToUpperInvariant()) {
        '/S' { return '/S' }
        '/U' { return '/U' }
        '/P' { return '/P' }
        '/F' { return '/F' }
        '/D' { return '/D' }
    }

    $null
}

function Get-TakeownInlineValueSwitch {
    # The value switch of a run-together word such as /Sfixture or /FC:\Wind (switch plus its
    # value), or $null. A switch typed in full, or a prefix of a longer switch such as /SK for
    # /SKIPSL, is not an inline value.
    param([string]$Argument)

    if ([string]::IsNullOrEmpty($Argument) -or $Argument.Length -le 2) {
        return $null
    }

    $switchName = Get-TakeownValueSwitchName -Argument $Argument.Substring(0, 2)
    if ($null -eq $switchName) {
        return $null
    }

    foreach ($switch in (Get-TakeownCatalog).Switches) {
        if ($switch.Token.StartsWith($Argument, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $null
        }
    }

    $switchName
}

function Get-TakeownState {
    param([string[]]$Arguments)

    $state = [pscustomobject]@{
        HasSystemValue        = $false
        HasUserValue          = $false
        HasPasswordSwitch     = $false
        HasPasswordValue      = $false
        HasFileValue          = $false
        HasAdministrators     = $false
        HasRecurse            = $false
        HasDefaultAnswerValue = $false
        HasSkipSymbolicLinks  = $false
        HasHelp               = $false
        UsedSwitches          = (New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase))
    }

    $pendingValueSwitch = $null

    for ($index = 0; $index -lt $Arguments.Count; $index++) {
        $argument = $Arguments[$index]
        if ($argument.StartsWith('/')) {
            [void]$state.UsedSwitches.Add($argument)
        }

        if ($null -ne $pendingValueSwitch) {
            # A word led by // or /\ is a UNC value (/S //host), not the next switch.
            if (-not [string]::IsNullOrWhiteSpace($argument) -and (-not $argument.StartsWith('/') -or $argument -match '^/[\\/]')) {
                switch ($pendingValueSwitch) {
                    '/S' { $state.HasSystemValue = $true }
                    '/U' { $state.HasUserValue = $true }
                    '/P' { $state.HasPasswordValue = $true }
                    '/F' { $state.HasFileValue = $true }
                    '/D' { $state.HasDefaultAnswerValue = $true }
                }

                $pendingValueSwitch = $null
                continue
            }

            $pendingValueSwitch = $null
        }

        # A completed run-together switch and value (/Sfixture) counts like '/S fixture'.
        $inlineValueSwitch = Get-TakeownInlineValueSwitch -Argument $argument
        if ($null -ne $inlineValueSwitch) {
            [void]$state.UsedSwitches.Add($inlineValueSwitch)
            switch ($inlineValueSwitch) {
                '/S' { $state.HasSystemValue = $true }
                '/U' { $state.HasUserValue = $true }
                '/P' {
                    $state.HasPasswordSwitch = $true
                    $state.HasPasswordValue = $true
                }
                '/F' { $state.HasFileValue = $true }
                '/D' { $state.HasDefaultAnswerValue = $true }
            }

            continue
        }

        switch ($argument.ToUpperInvariant()) {
            '/S' { $pendingValueSwitch = '/S' }
            '/U' { $pendingValueSwitch = '/U' }
            '/P' {
                $state.HasPasswordSwitch = $true
                $pendingValueSwitch = '/P'
            }
            '/F' { $pendingValueSwitch = '/F' }
            '/A' { $state.HasAdministrators = $true }
            '/R' { $state.HasRecurse = $true }
            '/D' { $pendingValueSwitch = '/D' }
            '/SKIPSL' { $state.HasSkipSymbolicLinks = $true }
            '/?' { $state.HasHelp = $true }
        }
    }

    $state
}

function Get-TakeownSwitchCompletions {
    param(
        [string]$CurrentWord,
        [pscustomobject]$State
    )

    # takeown accepts its switches in any order, so every switch not yet on the line is
    # offered; the documented ordering constraints are surfaced as list-item hints instead.
    $catalog = Get-TakeownCatalog
    $hints = @{
        '/U'      = if (-not $State.HasSystemValue) { '(documented after /S)' } else { '' }
        '/P'      = if (-not $State.HasUserValue) { '(documented after /U)' } else { '' }
        '/D'      = if (-not $State.HasRecurse) { '(requires /R)' } else { '' }
        '/SKIPSL' = if (-not $State.HasRecurse) { '(only with /R)' } else { '' }
    }

    foreach ($switch in $catalog.Switches) {
        $token = $switch.Token
        if ($State.UsedSwitches.Contains($token)) {
            continue
        }

        if (-not [string]::IsNullOrWhiteSpace($CurrentWord) -and
            -not $token.StartsWith($CurrentWord, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $listItemText = $token
        if ($hints.ContainsKey($token) -and $hints[$token]) {
            $listItemText = '{0}  {1}' -f $token, $hints[$token]
        }

        New-TakeownCompletionResult -CompletionText $token -ResultType 'ParameterName' -ToolTip $switch.Description -ListItemText $listItemText
    }
}

function Get-TakeownValueCompletions {
    # The suggestions matching the typed prefix; on a miss the typed word is echoed. An empty
    # slot with no suggestion yields nothing (no placeholder is inserted).
    param(
        [string]$CurrentWord,
        [string[]]$Suggestions,
        [string]$ToolTip
    )

    $typedValue = if ($null -eq $CurrentWord) { '' } else { Remove-TakeownOuterQuotes -Value $CurrentWord }
    $results = New-Object System.Collections.Generic.List[object]

    foreach ($suggestion in $Suggestions) {
        if (-not [string]::IsNullOrWhiteSpace($typedValue) -and
            -not $suggestion.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        [void]$results.Add((New-TakeownCompletionResult -CompletionText $suggestion -ResultType 'ParameterValue' -ToolTip $ToolTip -ListItemText $suggestion))
    }

    if ($results.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($CurrentWord)) {
        [void]$results.Add((New-TakeownCompletionResult -CompletionText $CurrentWord -ResultType 'ParameterValue' -ToolTip $ToolTip -ListItemText $CurrentWord))
    }

    @($results.ToArray())
}

function Get-TakeownEchoCompletion {
    # The typed word as the only result, so PowerShell's own file completion does not look it
    # up (a remote path is never enumerated). The expected shape is in the tooltip only.
    param(
        [string]$CurrentValue,
        [string]$ToolTip
    )

    if ([string]::IsNullOrEmpty($CurrentValue)) {
        return
    }

    New-TakeownCompletionResult -CompletionText $CurrentValue -ResultType 'ParameterValue' -ToolTip $ToolTip -ListItemText $CurrentValue
}

function Test-TakeownLocalDirectory {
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

function Get-TakeownPathCompletions {
    param(
        [string]$CurrentValue,
        [string]$ToolTip
    )

    $typedValue = if ($null -eq $CurrentValue) { '' } else { $CurrentValue }
    $cleanValue = ConvertFrom-TakeownTypedWord -Value $typedValue
    $quoteChar = if ($typedValue -match '^[''"\u2018-\u201E]') { $typedValue.Substring(0, 1) } else { '' }
    $results = New-Object System.Collections.Generic.List[object]

    # Windows reads //host/share like \\host\share, so both spellings are remote.
    if ($cleanValue -match '^[\\/]{2}') {
        return @(Get-TakeownEchoCompletion -CurrentValue $typedValue -ToolTip 'UNC path (\\computer\share\path). Remote shares are not enumerated during completion.')
    }

    # The directory part is kept exactly as typed ('.\', '../', 'C:\x/', 'C:'), so no typed text is lost.
    if ($cleanValue -match '^[A-Za-z]:$') {
        $typedDirectory = $cleanValue + '\'
    } else {
        $separatorIndex = $cleanValue.LastIndexOfAny([char[]]@('\', '/'))
        if ($separatorIndex -lt 0 -and $cleanValue -match '^[A-Za-z]:') {
            $separatorIndex = 1
        }

        $typedDirectory = $cleanValue.Substring(0, $separatorIndex + 1)
    }

    $leaf = $cleanValue.Substring([Math]::Min($typedDirectory.Length, $cleanValue.Length))
    $parentPath = if ($typedDirectory) { $typedDirectory } else { '.' }

    # Only a local file system directory is enumerated (a mapped network drive or another
    # provider is not); anything else gets the typed-text echo below.
    $items = @()
    if (Test-TakeownLocalDirectory -Path $parentPath) {
        try {
            # -Force: hidden and system folders (ProgramData, WindowsApps, AppData) are typical takeown targets.
            $items = @(Get-ChildItem -LiteralPath $parentPath -Force -ErrorAction Ignore)
        } catch {
            $items = @()
        }
    }

    foreach ($item in $items) {
        if (-not [string]::IsNullOrWhiteSpace($leaf) -and
            -not $item.Name.StartsWith($leaf, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $candidate = $typedDirectory + $item.Name
        # A bare word led by a dash parses as a parameter; lead it with '.\' as PowerShell does.
        if (-not $typedDirectory -and $candidate -match '^[-\u2013-\u2015]') {
            $candidate = '.' + [System.IO.Path]::DirectorySeparatorChar + $candidate
        }

        if ($item.PSIsContainer) {
            $candidate += '\'
        }

        $completionText = ConvertTo-TakeownQuotedValue -Value $candidate -QuoteChar $quoteChar
        [void]$results.Add((New-TakeownCompletionResult -CompletionText $completionText -ResultType 'ParameterValue' -ToolTip $item.FullName -ListItemText $completionText))
    }

    if ($results.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($typedValue)) {
        [void]$results.Add((New-TakeownCompletionResult -CompletionText $typedValue -ResultType 'ParameterValue' -ToolTip $ToolTip -ListItemText $typedValue))
    }

    @($results.ToArray())
}

function Get-TakeownTerminalCompletions {
    param([string]$CurrentWord)

    $completionText = if ([string]::IsNullOrEmpty($CurrentWord)) { ' ' } else { $CurrentWord }
    $listItemText = '[terminal] /? already ends the command'
    $toolTip = 'No further arguments are valid after /?.'
    @(
        New-TakeownCompletionResult -CompletionText $completionText -ResultType 'ParameterValue' -ToolTip $toolTip -ListItemText $listItemText
    )
}

function Get-TakeownRequiresRecurseCompletions {
    param([string]$CurrentWord)

    $completionText = if ([string]::IsNullOrEmpty($CurrentWord)) { ' ' } else { $CurrentWord }
    $listItemText = '[requires /R] /D only accepts Y or N with /R'
    $toolTip = 'takeown only accepts /D values when /R is present.'
    @(
        New-TakeownCompletionResult -CompletionText $completionText -ResultType 'ParameterValue' -ToolTip $toolTip -ListItemText $listItemText
    )
}

function Complete-Takeown {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $argumentState = Get-TakeownArgumentState -CommandAst $commandAst -CursorPosition $cursorPosition
    $currentWord = $argumentState.CurrentArgument
    $argumentsBeforeCurrent = @($argumentState.ArgumentsBeforeCurrent)

    $state = Get-TakeownState -Arguments $argumentsBeforeCurrent
    if ($state.HasHelp) {
        return @(Get-TakeownTerminalCompletions -CurrentWord $currentWord)
    }

    $catalog = Get-TakeownCatalog
    $expectedValueSwitch = Get-TakeownPendingValueSwitch -ArgumentsBeforeCurrent $argumentsBeforeCurrent
    $valuePrefix = ''

    # A switch whose value is optional (/P) yields to the next switch typed in its slot.
    if ($null -ne $expectedValueSwitch -and $catalog.SwitchLookup[$expectedValueSwitch].OptionalValue -and $currentWord.StartsWith('/')) {
        $expectedValueSwitch = $null
    }

    # A run-together word such as /FC:\Wind is switch plus partial value; the switch itself
    # typed in full (or a prefix of a longer switch such as /SK) stays a switch completion.
    if ($null -eq $expectedValueSwitch) {
        $inlineValueSwitch = Get-TakeownInlineValueSwitch -Argument $currentWord
        if ($null -ne $inlineValueSwitch) {
            $expectedValueSwitch = $inlineValueSwitch
            $valuePrefix = $currentWord.Substring(0, 2)
            $currentWord = $currentWord.Substring(2)
        }
    }

    if ($null -ne $expectedValueSwitch) {
        $valueResults = @(switch ($expectedValueSwitch) {
            '/S' {
                Get-TakeownValueCompletions -CurrentWord $currentWord -Suggestions $catalog.SystemSuggestions -ToolTip $catalog.SwitchLookup['/S'].Description
            }
            '/U' {
                Get-TakeownValueCompletions -CurrentWord $currentWord -Suggestions $catalog.UserSuggestions -ToolTip ($catalog.SwitchLookup['/U'].Description + ' Form: user or domain\user.')
            }
            '/P' {
                # A typed password is never inspected, echoed or replaced.
            }
            '/F' {
                if ($state.HasSystemValue -and (ConvertFrom-TakeownTypedWord -Value $currentWord) -notmatch '^[\\/]{2}') {
                    # With /S the help documents share-relative operands (MyShare\Acme*.doc).
                    Get-TakeownEchoCompletion -CurrentValue $currentWord -ToolTip 'Share-relative path on the /S system (share\file). Remote shares are not enumerated during completion.'
                } else {
                    Get-TakeownPathCompletions -CurrentValue $currentWord -ToolTip $catalog.SwitchLookup['/F'].Description
                }
            }
            '/D' {
                if (-not $state.HasRecurse) {
                    Get-TakeownRequiresRecurseCompletions -CurrentWord $currentWord
                } else {
                    Get-TakeownValueCompletions -CurrentWord $currentWord -Suggestions $catalog.PromptSuggestions -ToolTip $catalog.SwitchLookup['/D'].Description
                }
            }
        })

        # A value slot with nothing to offer returns $null, which PowerShell reads as handled
        # with no completions, so its filename fallback does not run.
        if ($valueResults.Count -eq 0) {
            return $null
        }

        if ([string]::IsNullOrEmpty($valuePrefix)) {
            return $valueResults
        }

        return @(
            foreach ($result in $valueResults) {
                New-TakeownCompletionResult -CompletionText ($valuePrefix + $result.CompletionText) -ResultType $result.ResultType -ToolTip $result.ToolTip -ListItemText ($valuePrefix + $result.ListItemText)
            }
        )
    }

    # takeown has no operand outside a value switch: a word that is not a switch (a path in any
    # spelling, quoted or provider-qualified, a // or /\ UNC path included) is echoed, so
    # PowerShell's own file completion never looks it up.
    if ([string]::IsNullOrWhiteSpace($currentWord) -or ($currentWord.StartsWith('/') -and $currentWord -notmatch '^/[\\/]')) {
        return @(Get-TakeownSwitchCompletions -CurrentWord $currentWord -State $state)
    }

    @(Get-TakeownEchoCompletion -CurrentValue $currentWord -ToolTip 'takeown takes no operand here; a file or directory goes after /F. Remote paths are not enumerated during completion.')
}

Register-ArgumentCompleter -Native -CommandName @('takeown', 'takeown.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Takeown -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
