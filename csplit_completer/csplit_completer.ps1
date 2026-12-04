# csplit tab completion for PowerShell
# Static option completion for csplit.exe and csplit.

Set-StrictMode -Version 2.0

function Get-CsplitCompletionOptions {
    $cache = Get-Variable -Name 'CsplitCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-b', '--suffix-format', '-f', '--prefix', '-n', '--digits', '-s', '--quiet', '--silent', '-z', '--elide-empty-files', '-x', '--suppress-matched', '-k', '--keep-files', '--help', '--version')
    $commandCandidates = @('csplit.exe', 'csplit')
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
        foreach ($line in ([regex]::Split($helpOutput, '\r?\n'))) {
            foreach ($match in [regex]::Matches($line, '(?<!\S)(--?[A-Za-z0-9][A-Za-z0-9-]*)(?=(\s|,|=|\[|\]|\)|$))')) {
                $rawOption = $match.Groups[1].Value
                $normalized = $rawOption.Trim()
                if ($normalized.StartsWith('--')) {
                    $normalized = $normalized -replace '\[.*$', ''
                    $normalized = $normalized -replace '=.*$', ''
                }
                if ($normalized -match '^-{1,2}[A-Za-z0-9][A-Za-z0-9-]*$') {
                    [void]$options.Add($normalized)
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
            Set-Variable -Name 'CsplitCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'CsplitCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'CsplitCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'CsplitCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'CsplitCompletionOptions' -Scope Script).Value
}

function New-CsplitCompletionResult {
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

function ConvertFrom-CsplitTypedWord {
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

function ConvertTo-CsplitQuotedValue {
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

function Get-CsplitCurrentToken {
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

function Get-CsplitCurrentTokenTail {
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

function Test-CsplitLocalDirectory {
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

function Get-CsplitPathCompletions {
    # $Tail is the part of the word right of the cursor, kept in the echo of a nonlocal word.
    param(
        [string]$InputPath,
        [string]$Tail = ''
    )

    $cleanInput = ConvertFrom-CsplitTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # Keep the typed directory part ('.\', './', 'sub/', 'C:\') exactly as typed; only the
    # leaf after the last separator is completed.
    $separatorIndex = $cleanInput.LastIndexOfAny([char[]]@('\', '/'))
    $directoryText = $cleanInput.Substring(0, $separatorIndex + 1)
    $leaf = $cleanInput.Substring($separatorIndex + 1)
    $parent = if ($directoryText) { $directoryText } else { '.' }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-CsplitLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        # PowerShell replaces the whole word, so the echo keeps the text right of the cursor.
        $echo = $InputPath + $Tail
        return New-CsplitCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip $echo
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $directoryText + $item.Name
        # PowerShell reads a word starting with a dash as a parameter: lead with '.\' as its
        # own file completion does.
        if (-not $directoryText -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-CsplitQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-CsplitCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-CsplitCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-CsplitOptionValueCompletions {
    param(
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [string]$CurrentWord,
        [int]$CursorPosition
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    if ($CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    } elseif (-not $CurrentWord.StartsWith('-')) {
        # The option owning the slot is the word that ends before the cursor, not the line's
        # last word, so a value slot followed by a later operand still completes its values.
        # A constant word is read as the value csplit receives, as in Get-CsplitArgumentState.
        $before = @($commandAst.CommandElements | Where-Object { $_.Extent.EndOffset -lt $CursorPosition } | ForEach-Object {
                if ($_ -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $_.Value } else { $_.Extent.Text }
            })
        if ($before.Count -gt 1) {
            $option = $before[-1]
        }
    }

    if ([string]::IsNullOrEmpty($option)) {
        return @()
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-b'] = @(
        @{ Text = '%02d'; Tip = 'Two-digit suffix.' }
        @{ Text = '%03d'; Tip = 'Three-digit suffix.' }
        @{ Text = '%d'; Tip = 'Unpadded suffix.' }
    )
    $table['--suffix-format'] = @(
        @{ Text = '%02d'; Tip = 'Two-digit suffix.' }
        @{ Text = '%03d'; Tip = 'Three-digit suffix.' }
        @{ Text = '%d'; Tip = 'Unpadded suffix.' }
    )
    # A bare metavariable such as <prefix> reparses as a redirection, so it is only ever the menu
    # label (Text) of an editable example (Insert).
    $table['-f'] = @(
        @{ Text = '<prefix>'; Insert = 'xx'; Tip = 'Output file prefix; inserts the default xx.' }
    )
    $table['--prefix'] = @(
        @{ Text = '<prefix>'; Insert = 'xx'; Tip = 'Output file prefix; inserts the default xx.' }
    )
    $table['-n'] = @(
        @{ Text = '<digits>'; Insert = '2'; Tip = 'Number of suffix digits; inserts the default 2.' }
    )
    $table['--digits'] = @(
        @{ Text = '<digits>'; Insert = '2'; Tip = 'Number of suffix digits; inserts the default 2.' }
    )
    if (-not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-CsplitPathCompletions -InputPath $prefix) {
                New-CsplitCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $insert = if ($entry.ContainsKey('Insert')) { $entry.Insert } else { $entry.Text }
                New-CsplitCompletionResult -CompletionText ($attached + $insert) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-CsplitArgumentState {
    param(
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    # Count the operands typed before the cursor: skip options, and the token that follows a
    # value-taking option in its separate form ('-f PREFIX', '--digits N'). The first '--'
    # that is not such a value ends option parsing; every later word is an operand.
    $valueOptions = @('-b', '--suffix-format', '-f', '--prefix', '-n', '--digits')
    $index = 0
    $skipNext = $false
    $optionsEnded = $false
    foreach ($element in ($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $cursorPosition) {
            break
        }

        # A constant word is classified by the value csplit receives, so '--' and "-f" count too.
        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($skipNext) {
            $skipNext = $false
            continue
        }

        if (-not $optionsEnded) {
            if ($text -ceq '--') {
                $optionsEnded = $true
                continue
            }

            if ($text.StartsWith('-') -and $text.Length -gt 1) {
                if ($text -cin $valueOptions) {
                    $skipNext = $true
                }

                continue
            }
        }

        $index++
    }

    [pscustomobject]@{ OperandIndex = $index; OptionsEnded = $optionsEnded }
}

function Complete-CsplitPattern {
    # $Tail is the part of the word right of the cursor, kept in the echo of a nonlocal word.
    param(
        [string]$CurrentWord,
        [string]$Tail = ''
    )

    # 'csplit [OPTION]... FILE PATTERN...': every operand after FILE is a pattern from the
    # grammar in the help text, never a path. Each placeholder is only the menu label: <INTEGER>
    # would reparse as a redirection, a bare {...} as a script block and REGEXP would reach csplit
    # as a literal regex, so each inserts an editable example or a quoted literal (Insert).
    $patterns = @(
        @{ Text = '<INTEGER>'; Insert = '10'; Tip = 'Copy up to but not including the specified line number; inserts the example 10.' }
        @{ Text = '/REGEXP/'; Insert = '/x/'; Tip = 'Copy up to but not including a matching line; an optional +N or -N line offset may follow; inserts the example /x/.' }
        @{ Text = '%REGEXP%'; Insert = '%x%'; Tip = 'Skip to, but not including, a matching line; an optional +N or -N line offset may follow; inserts the example %x%.' }
        @{ Text = '{INTEGER}'; Insert = "'{1}'"; Tip = "Repeat the previous pattern the specified number of times; inserts the example '{1}'." }
        @{ Text = '{*}'; Insert = "'{*}'"; Tip = 'Repeat the previous pattern as many times as possible.' }
    )

    $results = @(
        foreach ($pattern in $patterns) {
            if ($pattern.Text.StartsWith($CurrentWord, [System.StringComparison]::Ordinal)) {
                $insert = if ($pattern.ContainsKey('Insert')) { $pattern.Insert } else { $pattern.Text }
                New-CsplitCompletionResult -CompletionText $insert -ListItemText $pattern.Text -ResultType 'ParameterValue' -ToolTip $pattern.Tip
            }
        }
    )

    # A typed nonlocal word (UNC, mapped network drive) is echoed, so PowerShell's own file
    # completion does not enumerate that location in a pattern slot.
    # PowerShell replaces the whole word, so the echo keeps the text right of the cursor.
    if ($results.Count -eq 0 -and -not (Test-CsplitLocalDirectory -Path (ConvertFrom-CsplitTypedWord -Value $CurrentWord))) {
        $echo = $CurrentWord + $Tail
        return New-CsplitCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip $echo
    }

    $results
}

function Get-CsplitOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'CsplitCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for csplit.'
}

function Complete-Csplit {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-CsplitCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $tail = Get-CsplitCurrentTokenTail -CommandAst $commandAst -CursorPosition $cursorPosition
    $state = Get-CsplitArgumentState -commandAst $commandAst -cursorPosition $cursorPosition
    $operandIndex = $state.OperandIndex

    if ($state.OptionsEnded) {
        if ($operandIndex -ge 1) {
            return Complete-CsplitPattern -CurrentWord $currentWord -Tail $tail
        }

        return @(
            if ($currentWord -ceq '-') {
                New-CsplitCompletionResult -CompletionText '-' -ListItemText '-' -ResultType 'ParameterValue' -ToolTip 'Read standard input instead of a FILE.'
            }
            Get-CsplitPathCompletions -InputPath $currentWord -Tail $tail
        )
    }

    $optionValues = @(Get-CsplitOptionValueCompletions -commandAst $commandAst -CurrentWord $currentWord -CursorPosition $cursorPosition)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        if ($operandIndex -ge 1) {
            return Complete-CsplitPattern -CurrentWord ''
        }

        return @()
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            # A bare '-' in the FILE slot is also the documented stdin operand.
            if ($currentWord -ceq '-' -and $operandIndex -eq 0) {
                New-CsplitCompletionResult -CompletionText '-' -ListItemText '-' -ResultType 'ParameterValue' -ToolTip 'Read standard input instead of a FILE.'
            }
            foreach ($option in Get-CsplitCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-CsplitCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-CsplitOptionDescription -Option $option)
                }
            }
        )
    }

    if ($operandIndex -ge 1) {
        return Complete-CsplitPattern -CurrentWord $currentWord -Tail $tail
    }

    Get-CsplitPathCompletions -InputPath $currentWord -Tail $tail
}

Register-ArgumentCompleter -Native -CommandName 'csplit', 'csplit.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Csplit -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
