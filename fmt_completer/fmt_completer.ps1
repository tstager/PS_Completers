# fmt tab completion for PowerShell
# Static option completion for fmt.exe and fmt.

Set-StrictMode -Version 2.0

function Get-FmtCompletionOptions {
    $cache = Get-Variable -Name 'FmtCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-c', '--crown-margin', '-s', '--split-only', '-t', '--tagged-paragraph', '-u', '--uniform-spacing', '-w', '--width', '-h', '--help', '-V', '--version')
    $commandCandidates = @('fmt.exe', 'fmt')
    foreach ($candidate in $commandCandidates) {
        $command = Get-Command -Name $candidate -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if ($null -eq $command) {
            continue
        }

        try {
            $helpOutput = $null | & $command.Source --help 2>&1 | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' } | Out-String
        } catch {
            continue
        }

        if ([string]::IsNullOrWhiteSpace($helpOutput)) {
            continue
        }

        $options = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $descriptions = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        $valueKinds = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)
        foreach ($line in ([regex]::Split($helpOutput, '\r?\n'))) {
            # Only option-table rows are harvested; GNU's prose 'The option -WIDTH is an
            # abbreviated form of --width=DIGITS.' otherwise yields a bogus '-WIDTH' option.
            if ($line -notmatch '^\s+-') {
                continue
            }

            # The row's metavariable ('--width=WIDTH', '--width <WIDTH>') tells which options take
            # a value and what kind, so builds with options the static table does not know still
            # get a typed hint instead of filename noise.
            $metavariable = $null
            if ($line -match '(?:^|\s|,)--?[A-Za-z0-9][A-Za-z0-9-]*(?:=| )<?(?<meta>[A-Z][A-Z0-9_-]+)>?(?=\s|$|,)') {
                $metavariable = $Matches['meta']
            }

            foreach ($match in [regex]::Matches($line, '(?<!\S)(--?[A-Za-z0-9][A-Za-z0-9-]*)(?=(\s|,|=|\[|$))')) {
                $rawOption = $match.Groups[1].Value
                $normalized = $rawOption.Trim()
                if ($normalized.StartsWith('--')) {
                    $normalized = $normalized -replace '\[.*$', ''
                    $normalized = $normalized -replace '=.*$', ''
                }
                if ($normalized -cmatch '^-[A-Z]{2,}$') {
                    continue
                }
                if ($normalized -match '^-{1,2}[A-Za-z0-9][A-Za-z0-9-]*$') {
                    [void]$options.Add($normalized)
                    if ($metavariable -and -not $valueKinds.ContainsKey($normalized)) {
                        $valueKinds[$normalized] = $metavariable
                    }
                if (-not $descriptions.ContainsKey($normalized)) {
                    $description = ($line -replace '^\s*(?:-{1,2}[A-Za-z0-9][A-Za-z0-9-]*(?:[=\[]\S*)?[,\s]+)+', '').Trim()
                    if ($description -and $description -ne $line.Trim()) {
                        $descriptions[$normalized] = $description
                    }
                }
                }
            }
        }

        if ($options.Count -gt 0) {
            Set-Variable -Name 'FmtCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'FmtCompletionDescriptions' -Value $descriptions -Scope Script
            Set-Variable -Name 'FmtCompletionValueKinds' -Value $valueKinds -Scope Script
            return (Get-Variable -Name 'FmtCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'FmtCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'FmtCompletionOptions' -Scope Script).Value
}

function Get-FmtOptionValueKind {
    param([string]$Option)

    [void](Get-FmtCompletionOptions)
    $cache = Get-Variable -Name 'FmtCompletionValueKinds' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    $null
}

function New-FmtCompletionResult {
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

function ConvertFrom-FmtTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) or holding a
    # backtick is read by the PowerShell tokenizer, which drops the quotes and undoes the
    # escapes, so `\\host\share reads as the UNC path PowerShell passes on.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]|`') {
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

function ConvertTo-FmtQuotedValue {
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

function Get-FmtCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The parser keeps an unterminated quoted word as one element running to the cursor.
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Get-FmtArgumentState {
    # Settled state from the elements strictly left of the word at the cursor: whether a
    # committed '--' ended option parsing, and the option still waiting for its value.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $valueOptions = @('-p', '--prefix', '-w', '--width', '-g', '--goal')
    $terminated = $false
    $pendingOption = $null
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        # Read a settled word by the value fmt receives: '--', "-w" and `-- are the bare spellings.
        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($pendingOption) {
            $pendingOption = $null
        } elseif (-not $terminated) {
            if ($text -ceq '--') {
                $terminated = $true
            } elseif ($text -cin $valueOptions -or ($text -match '^--?[A-Za-z]' -and -not [string]::IsNullOrEmpty((Get-FmtOptionValueKind -Option $text)))) {
                $pendingOption = $text
            }
        }
    }

    [pscustomobject]@{
        Terminated    = $terminated
        PendingOption = $pendingOption
    }
}

function Get-FmtCurrentTokenTail {
    # The part of the word under the cursor that lies right of it. PowerShell replaces the whole
    # word with a completion, so an echo that leaves the line unchanged ends with this text.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring($CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Test-FmtLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a
    # UNC path in either spelling (\\ or //), a mapped network drive, an unknown drive or a
    # non-FileSystem provider is ruled out before any provider call could reach it.
    param([string]$Path)

    # Two leading separators make a UNC path on Windows only; elsewhere //usr is the path /usr.
    if ($IsWindows -and $Path -match '^[\\/]{2}') {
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

    if ($provider.Name -ne 'FileSystem' -or ($IsWindows -and $resolved -match '^[\\/]{2}')) {
        return $false
    }

    $root = [System.IO.Path]::GetPathRoot($resolved)
    if ([string]::IsNullOrEmpty($root)) {
        return $false
    }

    [System.IO.DriveInfo]::new($root).DriveType -ne [System.IO.DriveType]::Network
}

function Get-FmtPathCompletions {
    # $Tail is the part of the word right of the cursor, kept in the echo of a nonlocal word.
    param(
        [string]$InputPath,
        [string]$Tail = ''
    )

    $cleanInput = ConvertFrom-FmtTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
    } elseif ($cleanInput -match '[\\/]+$' -or ($IsWindows -and $cleanInput -match '^[\\/]{2}')) {
        # A UNC word (\\host, //host/share/x) is its own parent: Split-Path reads //host as the
        # local root \.
        $parent = $cleanInput
        $leaf = ''
    } else {
        $parent = Split-Path -Path $cleanInput -Parent
        if ([string]::IsNullOrWhiteSpace($parent)) {
            $parent = '.'
        }

        $leaf = Split-Path -Path $cleanInput -Leaf
    }

    # The directory part exactly as typed ('.\', '../', 'dir/'), kept on every candidate.
    $typedDir = if ([string]::IsNullOrWhiteSpace($cleanInput)) { '' } else { $cleanInput.Substring(0, $cleanInput.Length - $leaf.Length) }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-FmtLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        # PowerShell replaces the whole word, so the echo keeps the text right of the cursor.
        $echo = $InputPath + $Tail
        return New-FmtCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip $echo
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $typedDir + $item.Name
        # A bare name opening with a dash parses as a parameter; anchor it as PowerShell does.
        if (-not $typedDir -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-FmtQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-FmtCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-FmtCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-FmtOptionValueCompletions {
    param(
        [string]$PendingOption,
        [string]$CurrentWord
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    if ($CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    } elseif (-not $CurrentWord.StartsWith('-')) {
        $option = $PendingOption
    }

    # A bare metavariable such as <string> reparses as a redirection, so it is only ever the menu
    # label (Text) of an editable example (Insert); width slots offer example widths alone.
    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-p'] = @(
        @{ Text = '<string>'; Insert = "'#'"; Tip = "Line prefix to reformat; inserts the example '#'." }
    )
    $table['--prefix'] = @(
        @{ Text = '<string>'; Insert = "'#'"; Tip = "Line prefix to reformat; inserts the example '#'." }
    )
    $table['-w'] = @(
        @{ Text = '72'; Tip = 'Column width: 72 columns.' }
        @{ Text = '80'; Tip = 'Column width: 80 columns.' }
    )
    $table['--width'] = @(
        @{ Text = '72'; Tip = 'Column width: 72 columns.' }
        @{ Text = '80'; Tip = 'Column width: 80 columns.' }
    )
    $table['-g'] = @(
        @{ Text = '72'; Tip = 'Goal width: 72 columns.' }
        @{ Text = '80'; Tip = 'Goal width: 80 columns.' }
    )
    $table['--goal'] = @(
        @{ Text = '72'; Tip = 'Goal width: 72 columns.' }
        @{ Text = '80'; Tip = 'Goal width: 80 columns.' }
    )
    if ([string]::IsNullOrEmpty($option)) {
        return @()
    }

    if (-not $table.ContainsKey($option)) {
        # Fall back to the metavariable the live help printed for this option.
        $kind = Get-FmtOptionValueKind -Option $option
        if ([string]::IsNullOrEmpty($kind)) {
            return @()
        }

        # No safe example exists for an unknown metavariable: no value is offered for it.
        if ($kind -notmatch '^(WIDTH|GOAL|DIGITS|TABWIDTH|PREFIX|PSKIP|STRING|FILE)$') {
            return @()
        }

        $placeholder = '<' + $kind.ToLowerInvariant() + '>'
        $table[$option] = switch -Regex ($kind) {
            '^(WIDTH|GOAL|DIGITS)$' { @(@{ Text = '72'; Tip = '72 columns.' }, @{ Text = '80'; Tip = '80 columns.' }) }
            '^TABWIDTH$' { @(@{ Text = '4'; Tip = 'Tabs count as 4 columns.' }, @{ Text = '8'; Tip = 'Tabs count as 8 columns (default).' }) }
            '^(PREFIX|PSKIP|STRING)$' { @(@{ Text = $placeholder; Insert = "'#'"; Tip = ('Line prefix for {0}; inserts the example ''#''.' -f $option) }) }
            '^FILE$' { 'path' }
        }
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-FmtPathCompletions -InputPath $prefix) {
                New-FmtCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $insert = if ($entry.ContainsKey('Insert')) { $entry.Insert } else { $entry.Text }
                New-FmtCompletionResult -CompletionText ($attached + $insert) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Complete-FmtShortFlagCluster {
    param([string]$CurrentWord)

    # GNU fmt accepts clustered boolean flags ('-csu'); extend a cluster of known value-less short
    # flags with each remaining one.
    if ($CurrentWord -notmatch '^-[A-Za-z]{2,}$') {
        return @()
    }

    $booleanFlags = @(Get-FmtCompletionOptions | Where-Object { $_ -cmatch '^-[A-Za-z]$' -and $_ -cnotin @('-p', '-w', '-g') -and [string]::IsNullOrEmpty((Get-FmtOptionValueKind -Option $_)) })
    $usedLetters = @($CurrentWord.Substring(1).ToCharArray() | ForEach-Object { [string]$_ })
    foreach ($letter in $usedLetters) {
        if (('-' + $letter) -cnotin $booleanFlags) {
            return @()
        }
    }

    @(
        foreach ($flag in $booleanFlags) {
            $letter = $flag.Substring(1)
            if ($letter -cin $usedLetters) {
                continue
            }

            $clustered = $CurrentWord + $letter
            New-FmtCompletionResult -CompletionText $clustered -ListItemText $clustered -ResultType 'ParameterName' -ToolTip ('{0}: {1}' -f $flag, (Get-FmtOptionDescription -Option $flag))
        }
    )
}

function Get-FmtOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'FmtCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for fmt.'
}

function Complete-Fmt {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-FmtCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $tail = Get-FmtCurrentTokenTail -CommandAst $commandAst -CursorPosition $cursorPosition
    $state = Get-FmtArgumentState -CommandAst $commandAst -CursorPosition $cursorPosition

    # After a committed '--' every word is a FILE operand, dash-leading ones included.
    if ($state.Terminated) {
        return Get-FmtPathCompletions -InputPath $currentWord -Tail $tail
    }

    $optionValues = @(Get-FmtOptionValueCompletions -PendingOption $state.PendingOption -CurrentWord $currentWord)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return Get-FmtPathCompletions -InputPath ''
    }

    if ($currentWord.StartsWith('-')) {
        # '-72' is the legacy abbreviation of --width=72 ('Usage: fmt [-WIDTH] [OPTION]...').
        if ($currentWord -match '^-[0-9]+$') {
            return @(New-FmtCompletionResult -CompletionText $currentWord -ListItemText $currentWord -ResultType 'ParameterValue' -ToolTip ('Legacy width abbreviation, same as --width=' + $currentWord.Substring(1) + '.'))
        }

        $optionMatches = @(
            foreach ($option in Get-FmtCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-FmtCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-FmtOptionDescription -Option $option)
                }
            }
            if ('-<width>'.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                New-FmtCompletionResult -CompletionText '-72' -ListItemText '-<width>' -ResultType 'ParameterValue' -ToolTip 'Legacy numeric abbreviation of --width=N; inserts the example -72.'
            }
        )
        if ($optionMatches.Count -gt 0) {
            return $optionMatches
        }

        return Complete-FmtShortFlagCluster -CurrentWord $currentWord
    }

    Get-FmtPathCompletions -InputPath $currentWord -Tail $tail
}

Register-ArgumentCompleter -Native -CommandName 'fmt', 'fmt.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Fmt -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
