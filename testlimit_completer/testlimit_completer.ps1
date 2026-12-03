# Testlimit.exe tab completion for PowerShell
# Static native completer for Testlimit modelled on the v5.24 usage grammar:
#   testlimit [[-h [-u]] | [-p [-n]] | [-t [-n [KB]]] | [-u [-i]] | [-g [object size]]
#             | [-a|-d|-l|-m|-r|-s|-v [MB]] | [-w]] [-c [count]] [-e [seconds]]
# Every numeric value is optional, the primary mode groups are mutually
# exclusive, and -c must be the last option specified.

Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name TestlimitCompletionCatalog -Scope Script -ErrorAction Ignore)) {
    $script:TestlimitCompletionCatalog = @{
        SwitchOrder = @('-a', '-c', '-d', '-e', '-g', '-h', '-i', '-l', '-m', '-n', '-p', '-r', '-s', '-t', '-u', '-v', '-w', '-accepteula', '-?', '/?', '/accepteula')
        SwitchInfo  = @{
            '-a'           = 'Leak Address Windowing Extensions (AWE) memory in specified MBs (default is 1).'
            '-c'           = 'Count of objects to allocate (default is as many as possible). This must be the last option specified.'
            '-d'           = 'Leak and touch memory in specified MBs (default is 1).'
            '-e'           = 'Seconds elapsed between allocations (default is 0).'
            '-g'           = 'Create GDI handles of specified size (default 1 byte). A size of 0 causes GDI object exhaustion.'
            '-h'           = 'Create handles. Specify -u to also allocate file objects.'
            '-i'           = 'Exhaust USER desktop heap.'
            '-l'           = 'Allocate the specified amount of large pages.'
            '-m'           = 'Leak memory in specified MBs (default is 1).'
            '-n'           = 'With -p set min working set; with -t specify minimum stack reserve in KB.'
            '-p'           = 'Create processes. Add -n to set min working set.'
            '-r'           = 'Reserve memory in specified MBs (default is 1).'
            '-s'           = 'Leak shared memory in specified MBs (default is 1).'
            '-t'           = 'Create threads. Add -n to specify minimum stack reserve in KB.'
            '-u'           = 'Create USER handles to menus.'
            '-v'           = 'VirtualLock memory in specified MBs (default is 1).'
            '-w'           = 'Reset working set minimum to the highest possible value.'
            '-accepteula'  = 'Silently accept the Sysinternals EULA (required for unattended use).'
            '-?'           = 'Display Testlimit help.'
            '/?'           = 'Display Testlimit help.'
            '/accepteula'  = 'Slash form of -accepteula.'
        }
        # Exactly one primary mode may be chosen; the '|' groups of the usage line.
        ModeGroups     = @{
            handles    = @('-h')
            processes  = @('-p')
            threads    = @('-t')
            user       = @('-u')
            gdi        = @('-g')
            memory     = @('-a', '-d', '-l', '-m', '-r', '-s', '-v')
            workingset = @('-w')
        }
        # Sub-options each mode still accepts once it has been chosen.
        GroupModifiers = @{
            handles    = @('-u')
            processes  = @('-n')
            threads    = @('-n')
            user       = @('-i')
            gdi        = @()
            memory     = @()
            workingset = @()
        }
        # Legal alongside any mode.
        GlobalSwitches = @('-c', '-e', '-accepteula', '/accepteula')
        SlashSwitches  = @('/?', '/accepteula')
        HelpSwitches   = @('-?', '/?')
        ValueSpec      = @{
            '-a' = @{ Samples = @('1', '16', '64', '256'); Placeholder = '<mb>'; ToolTip = 'AWE memory MB (optional, default 1).' }
            '-d' = @{ Samples = @('1', '16', '64', '256'); Placeholder = '<mb>'; ToolTip = 'Memory MB (optional, default 1).' }
            '-l' = @{ Samples = @('1', '16', '64', '256'); Placeholder = '<mb>'; ToolTip = 'Large pages MB (optional, default 1).' }
            '-m' = @{ Samples = @('1', '16', '64', '256'); Placeholder = '<mb>'; ToolTip = 'Memory MB (optional, default 1).' }
            '-r' = @{ Samples = @('1', '16', '64', '256'); Placeholder = '<mb>'; ToolTip = 'Reserved memory MB (optional, default 1).' }
            '-s' = @{ Samples = @('1', '16', '64', '256'); Placeholder = '<mb>'; ToolTip = 'Shared memory MB (optional, default 1).' }
            '-v' = @{ Samples = @('1', '16', '64', '256'); Placeholder = '<mb>'; ToolTip = 'VirtualLock memory MB (optional, default 1).' }
            '-g' = @{ Samples = @('0', '1', '256', '4096'); Placeholder = '<object-size-bytes>'; ToolTip = 'GDI object size in bytes (optional, default 1).' }
            '-c' = @{ Samples = @('1', '10', '100', '1000'); Placeholder = '<count>'; ToolTip = 'Object allocation count (optional, default as many as possible).' }
            '-e' = @{ Samples = @('0', '1', '5', '10'); Placeholder = '<seconds>'; ToolTip = 'Seconds between allocations (optional, default 0).' }
            '-n' = @{ Samples = @('64', '128', '256', '1024'); Placeholder = '<stack-kb>'; ToolTip = 'Minimum stack reserve in KB for -t (optional).' }
        }
    }
}

function New-TestlimitCompletionResult {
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

function ConvertFrom-TestlimitTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes without evaluating anything.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]') {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    if ($tokens[0] -isnot [System.Management.Automation.Language.StringToken]) {
        return $Value
    }

    $tokens[0].Value
}

function Get-TestlimitNoCompletion {
    # Testlimit takes no operand, so no slot holds a file name. PowerShell 7.7+ reads a null
    # result as "no completions"; older versions cannot be stopped without inserting text.
    if ($PSVersionTable.PSVersion -ge [version]'7.7') {
        return $null
    }

    @()
}

function Get-TestlimitSwitchGroup {
    param([string]$Token)

    $groups = $script:TestlimitCompletionCatalog.ModeGroups
    foreach ($name in @($groups.Keys)) {
        if (@($groups[$name]) -contains $Token) {
            return $name
        }
    }

    $null
}

function Get-TestlimitCommandState {
    param([object[]]$TokensBeforeCurrent)

    $catalog = $script:TestlimitCompletionCatalog
    $tokens = @(@($TokensBeforeCurrent) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })

    $usedSwitchLookup = @{}
    $valueContext = $null
    $helpRequested = $false
    $activeGroup = $null

    for ($index = 0; $index -lt $tokens.Count; $index++) {
        $lookup = ([string]$tokens[$index]).ToLowerInvariant()
        if (-not ($lookup.StartsWith('-') -or $lookup.StartsWith('/'))) {
            continue
        }

        $usedSwitchLookup[$lookup] = $true
        if ($catalog.HelpSwitches -contains $lookup) {
            $helpRequested = $true
            continue
        }

        if ($null -eq $activeGroup) {
            $group = Get-TestlimitSwitchGroup -Token $lookup
            if ($group) {
                $activeGroup = $group
            }
        }

        # -n only carries a stack-reserve value after -t.
        $takesValue = $catalog.ValueSpec.ContainsKey($lookup)
        if ($lookup -eq '-n' -and -not $usedSwitchLookup.ContainsKey('-t')) {
            $takesValue = $false
        }

        if (-not $takesValue) {
            continue
        }

        if ($index -eq ($tokens.Count - 1)) {
            $valueContext = $lookup
            break
        }

        # The value is optional, so only an actual number consumes the slot.
        if (([string]$tokens[$index + 1]) -match '^\d+$') {
            $index++
        }
    }

    [pscustomobject]@{
        UsedSwitchLookup = $usedSwitchLookup
        ValueContext     = $valueContext
        HelpRequested    = $helpRequested
        ActiveGroup      = $activeGroup
    }
}

function Test-TestlimitSwitchAllowed {
    param(
        [string]$Token,
        [pscustomobject]$State,
        [bool]$NoArgumentsYet
    )

    $catalog = $script:TestlimitCompletionCatalog
    if ($State.UsedSwitchLookup.ContainsKey($Token)) {
        return $false
    }

    if ($catalog.HelpSwitches -contains $Token) {
        return $NoArgumentsYet
    }

    # '-c ... must be the last option specified.'
    if ($State.UsedSwitchLookup.ContainsKey('-c')) {
        return $false
    }

    if ($Token -in @('-accepteula', '/accepteula')) {
        return -not ($State.UsedSwitchLookup.ContainsKey('-accepteula') -or $State.UsedSwitchLookup.ContainsKey('/accepteula'))
    }

    if ($catalog.GlobalSwitches -contains $Token) {
        return $true
    }

    if ($null -eq $State.ActiveGroup) {
        # No primary mode chosen yet, so only a mode switch is legal.
        return ($null -ne (Get-TestlimitSwitchGroup -Token $Token))
    }

    @($catalog.GroupModifiers[$State.ActiveGroup]) -contains $Token
}

function Get-TestlimitSwitchCompletions {
    param(
        [string]$CurrentWord,
        [pscustomobject]$State,
        [bool]$NoArgumentsYet
    )

    $catalog = $script:TestlimitCompletionCatalog
    $prefix = if ([string]::IsNullOrWhiteSpace($CurrentWord)) { '' } else { $CurrentWord }
    $results = [System.Collections.Generic.List[object]]::new()

    foreach ($token in $catalog.SwitchOrder) {
        if ($catalog.SlashSwitches -contains $token) {
            if (-not $prefix.StartsWith('/')) {
                continue
            }
        }

        if ($prefix -and -not $token.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        if (-not (Test-TestlimitSwitchAllowed -Token $token -State $State -NoArgumentsYet $NoArgumentsYet)) {
            continue
        }

        $results.Add((New-TestlimitCompletionResult -CompletionText $token -ResultType 'ParameterName' -ToolTip $catalog.SwitchInfo[$token]))
    }

    @($results.ToArray())
}

function Get-TestlimitValueCompletions {
    # CurrentValue is the decoded word cut at the cursor and filters the samples; WholeValue is
    # the decoded whole word, which the engine replaces.
    param(
        [string]$ValueContext,
        [string]$CurrentValue,
        [string]$WholeValue,
        [pscustomobject]$State,
        [bool]$NoArgumentsYet
    )

    $spec = $script:TestlimitCompletionCatalog.ValueSpec[$ValueContext]
    $typedValue = if ([string]::IsNullOrWhiteSpace($CurrentValue)) { '' } else { $CurrentValue }
    $toolTip = $spec.Placeholder + ': ' + $spec.ToolTip
    $results = [System.Collections.Generic.List[object]]::new()

    foreach ($sample in $spec.Samples) {
        if ($typedValue -and -not $sample.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $results.Add((New-TestlimitCompletionResult -CompletionText $sample -ResultType 'ParameterValue' -ToolTip $toolTip))
    }

    # The placeholder ('<count>') is notation for the tooltip only; it is never inserted.
    if ($WholeValue -match '^\d+$' -and @($spec.Samples) -notcontains $WholeValue) {
        # A number the sample ladder does not list is still a valid value, kept whole.
        $results.Add((New-TestlimitCompletionResult -CompletionText $WholeValue -ResultType 'ParameterValue' -ToolTip $toolTip))
    }

    # Every value is optional, so the still-legal switches remain reachable -
    # except after -c, which the tool requires to be the last option.
    if ($ValueContext -ne '-c') {
        foreach ($result in Get-TestlimitSwitchCompletions -CurrentWord $CurrentValue -State $State -NoArgumentsYet $NoArgumentsYet) {
            $results.Add($result)
        }
    }

    @($results.ToArray())
}

function Complete-Testlimit {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    # Settled arguments are the elements that end before the cursor, read by the argument
    # Testlimit receives ('-c' quoted is -c). The current word is the element under the
    # cursor cut at the cursor, so text right of it ('-^accepteula') does not filter; it is
    # read by value too, so an open quote ('-) is still a switch prefix.
    $tokensBeforeCurrent = @()
    $currentWord = ''
    $wholeWord = ''
    foreach ($element in ($commandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.EndOffset -lt $cursorPosition) {
            $tokensBeforeCurrent += if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $extent.Text }
        } elseif ($extent.StartOffset -lt $cursorPosition) {
            $currentWord = ConvertFrom-TestlimitTypedWord -Value $extent.Text.Substring(0, $cursorPosition - $extent.StartOffset)
            $wholeWord = ConvertFrom-TestlimitTypedWord -Value $extent.Text
        }
    }

    $state = Get-TestlimitCommandState -TokensBeforeCurrent $tokensBeforeCurrent
    $noArgumentsYet = ($tokensBeforeCurrent.Count -eq 0)

    # Help is terminal: nothing may follow it.
    if ($state.HelpRequested) {
        return Get-TestlimitNoCompletion
    }

    # A dash or slash always means a switch, even inside an optional value slot. Wherever no
    # sample or legal switch is left, the slot still holds no file name.
    $results = @(
        if ($currentWord -and ($currentWord.StartsWith('-') -or $currentWord.StartsWith('/'))) {
            Get-TestlimitSwitchCompletions -CurrentWord $currentWord -State $state -NoArgumentsYet $noArgumentsYet
        } elseif ($state.ValueContext) {
            Get-TestlimitValueCompletions -ValueContext $state.ValueContext -CurrentValue $currentWord -WholeValue $wholeWord -State $state -NoArgumentsYet $noArgumentsYet
        } elseif ([string]::IsNullOrWhiteSpace($currentWord)) {
            Get-TestlimitSwitchCompletions -CurrentWord $currentWord -State $state -NoArgumentsYet $noArgumentsYet
        }
    )

    if ($results.Count -eq 0) {
        return Get-TestlimitNoCompletion
    }

    $results
}

Register-ArgumentCompleter -Native -CommandName @('testlimit', 'testlimit.exe', 'Testlimit', 'Testlimit.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Testlimit -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
