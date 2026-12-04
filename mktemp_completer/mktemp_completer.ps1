# mktemp tab completion for PowerShell
# Static option completion for mktemp.exe and mktemp.

Set-StrictMode -Version 2.0

function Get-MktempCompletionOptions {
    $cache = Get-Variable -Name 'MktempCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-d', '--directory', '-u', '--dry-run', '-q', '--quiet', '--suffix', '-p', '--tmpdir', '-t', '-h', '--help', '-V', '--version')
    $commandCandidates = @('mktemp.exe', 'mktemp')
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
            foreach ($match in [regex]::Matches($line, '(?<!\S)(--?[A-Za-z0-9][A-Za-z0-9-]*)(?=(\s|,|=|\[|$))')) {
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
            Set-Variable -Name 'MktempCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'MktempCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'MktempCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'MktempCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'MktempCompletionOptions' -Scope Script).Value
}


function New-MktempCompletionResult {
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

function ConvertFrom-MktempTypedWord {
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

function ConvertTo-MktempQuotedValue {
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

function Get-MktempCurrentToken {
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

function Get-MktempWordTail {
    # The text of the word under the cursor that lies right of the cursor. PowerShell replaces
    # the whole word with the accepted result, so an echo of the typed word carries it too.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -lt $extent.EndOffset) {
            return $extent.Text.Substring($CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Test-MktempLocalDirectory {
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

function Get-MktempPathCompletions {
    param(
        [string]$InputPath,
        [switch]$DirectoriesOnly,
        [string]$Tail = ''
    )

    $cleanInput = ConvertFrom-MktempTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # The directory part is kept exactly as typed ('.\', '../', 'C:\x/'), so no typed text is lost.
    $separatorIndex = $cleanInput.LastIndexOfAny([char[]]@('\', '/'))
    $typedDirectory = $cleanInput.Substring(0, $separatorIndex + 1)
    $leaf = $cleanInput.Substring($separatorIndex + 1)
    $parent = if ($typedDirectory) { $typedDirectory } else { '.' }

    # Only a local file system directory is looked up. Anything else echoes the whole typed word
    # (Tail is the text right of the cursor, which PowerShell replaces too), so PowerShell's own
    # file completion does not retry the same location.
    if (-not (Test-MktempLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        $typedWord = $InputPath + $Tail
        return New-MktempCompletionResult -CompletionText $typedWord -ListItemText $typedWord -ResultType 'ParameterValue' -ToolTip $typedWord
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') -and (-not $DirectoriesOnly -or $_.PSIsContainer) } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name
        # A bare word led by a dash parses as a parameter; lead it with '.\' as PowerShell does.
        if (-not $typedDirectory -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-MktempQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-MktempCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-MktempCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Complete-MktempTemplate {
    param(
        [string]$Prefix,
        [string]$Tail = ''
    )

    # TEMPLATE names a file that does not exist yet and must end in at least three X's, so the
    # operand slot offers template shapes (and extends a typed prefix) rather than existing files.
    # The <prefix> shape is metasyntax: it is listed as written but inserted as a quoted literal.
    $templates = @(
        @{ Text = 'tmp.XXXXXXXXXX'; Tip = 'The default template used when none is given.' }
        @{ Text = 'XXXXXXXXXX'; Tip = 'Ten random characters in the current directory.' }
        @{ Text = '<prefix>XXXXXX'; Tip = 'TEMPLATE must contain at least 3 consecutive X''s in its last component.' }
    )

    # A quoted or half-quoted prefix is extended on its bare text and re-quoted the same way.
    $quote = if ($Prefix -match '^[''"\u2018-\u201E]') { $Prefix.Substring(0, 1) } else { '' }
    $bare = ConvertFrom-MktempTypedWord -Value $Prefix

    # mktemp needs a run of at least three uppercase X's (lowercase x does not count), so a
    # shorter trailing run is padded to the six X's mktemp replaces.
    $results = [System.Collections.Generic.List[object]]::new()
    $null = $bare -cmatch 'X*$'
    $xRun = $Matches[0].Length
    if (-not [string]::IsNullOrEmpty($bare) -and $xRun -lt 3) {
        $extended = $bare + ('X' * (6 - $xRun))
        $results.Add((New-MktempCompletionResult -CompletionText (ConvertTo-MktempQuotedValue -Value $extended -QuoteChar $quote) -ListItemText $extended -ResultType 'ParameterValue' -ToolTip 'Typed prefix padded to the six X''s mktemp replaces.'))
    }

    foreach ($template in $templates) {
        if ($template.Text.StartsWith($bare, [System.StringComparison]::Ordinal)) {
            $results.Add((New-MktempCompletionResult -CompletionText (ConvertTo-MktempQuotedValue -Value $template.Text -QuoteChar $quote) -ListItemText $template.Text -ResultType 'ParameterValue' -ToolTip $template.Tip))
        }
    }

    # A template may carry a directory part ('--tmpdir' allows slashes), so complete that part.
    if ($Prefix -match '[\\/]') {
        foreach ($result in Get-MktempPathCompletions -InputPath $Prefix -DirectoriesOnly -Tail $Tail) {
            $results.Add($result)
        }
    }

    @($results.ToArray())
}

function Get-MktempSettledState {
    # Reads only the elements that end before the cursor, by literal value: the option still
    # waiting for its value (-p DIR, --suffix SUFF) and how many TEMPLATE operands are given.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $pendingOption = $null
    $terminated = $false
    $operandCount = 0
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $value = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($pendingOption) {
            $pendingOption = $null
            continue
        }

        if (-not $terminated -and $value.StartsWith('-') -and $value -ne '-') {
            if ($value -ceq '--') {
                $terminated = $true
            } elseif ($value -cin @('-p', '--suffix')) {
                $pendingOption = $value
            } elseif ($value -cmatch '^-[dqut]+p$') {
                $pendingOption = '-p'
            }
            continue
        }

        $operandCount++
    }

    [pscustomobject]@{
        PendingOption = $pendingOption
        OperandCount  = $operandCount
        Terminated    = $terminated
    }
}

function Get-MktempNoCompletion {
    # PowerShell 7.7+ reads a null result as "no completions" and skips its filename fallback.
    # Older versions cannot be stopped at an empty position without inserting text there.
    if ($PSVersionTable.PSVersion -ge [version]'7.7') {
        return $null
    }

    @()
}

function Get-MktempOptionValueCompletions {
    param(
        [string]$PendingOption,
        [string]$CurrentWord,
        [string]$Tail = ''
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    if ($CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    } elseif ($CurrentWord -cmatch '^(?<option>-p)(?<value>.+)$') {
        # getopt accepts the DIR directly appended to -p ('-pC:\Temp').
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option
    } elseif (-not $CurrentWord.StartsWith('-')) {
        # --tmpdir[=DIR] takes its DIR only attached, so the word after a bare --tmpdir is the
        # TEMPLATE operand; only -p and --suffix own the next word.
        $option = $PendingOption
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['--suffix'] = @(
        @{ Text = '<suffix>'; Tip = 'Suffix appended to the template.' }
    )
    $table['-p'] = 'path'
    $table['--tmpdir'] = 'path'
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        # -p DIR / --tmpdir[=DIR] take a directory, so files are filtered out and the container
        # result type is kept.
        return @(
            foreach ($result in Get-MktempPathCompletions -InputPath $prefix -DirectoriesOnly -Tail $Tail) {
                New-MktempCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType $result.ResultType -ToolTip $result.ToolTip
            }
        )
    }

    # A value such as the <suffix> placeholder is inserted as one quoted literal, in the quote
    # the user typed, so its angle brackets are never read as redirection.
    $quote = if ($prefix -match '^[''"\u2018-\u201E]') { $prefix.Substring(0, 1) } else { '' }
    $bare = ConvertFrom-MktempTypedWord -Value $prefix
    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($bare, [System.StringComparison]::Ordinal)) {
                New-MktempCompletionResult -CompletionText ($attached + (ConvertTo-MktempQuotedValue -Value $entry.Text -QuoteChar $quote)) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-MktempOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'MktempCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for mktemp.'
}

function Complete-Mktemp {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-MktempCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $tail = Get-MktempWordTail -CommandAst $commandAst -CursorPosition $cursorPosition
    # The whole word PowerShell replaces, text right of the cursor included.
    $typedWord = $currentWord + $tail
    $state = Get-MktempSettledState -CommandAst $commandAst -CursorPosition $cursorPosition

    # A value slot ('-p DIR', '--suffix SUFF', '--tmpdir=DIR', '-pDIR') owns its word even when
    # nothing matches ('mktemp -p sub' with no such directory): the typed word is echoed so it
    # never falls through to the TEMPLATE shapes or to PowerShell's filename fallback. After a
    # settled '--' every word is the TEMPLATE operand.
    $ownsValue = -not $state.Terminated -and (
        $currentWord -match '^(?:--?[A-Za-z0-9][A-Za-z0-9-]*=|-p.)' -or
        ((-not $currentWord.StartsWith('-')) -and $state.PendingOption))
    $optionValues = @()
    if ($ownsValue) {
        $optionValues = @(Get-MktempOptionValueCompletions -PendingOption $state.PendingOption -CurrentWord $currentWord -Tail $tail)
        if ($optionValues.Count -eq 0 -and -not [string]::IsNullOrEmpty($currentWord)) {
            $optionValues = @(New-MktempCompletionResult -CompletionText $typedWord -ListItemText $typedWord -ResultType 'ParameterValue' -ToolTip 'Nothing listed matches; the typed value is kept.')
        }
    }

    if ($optionValues.Count -gt 0) {
        # PowerShell splits '-pC:\Temp' at the colon and only replaces the text after '-pC:', so
        # when its word is a suffix of the token this completer derived, the part it will not
        # replace is trimmed from every result.
        if (-not [string]::IsNullOrEmpty($wordToComplete) -and $typedWord.Length -gt $wordToComplete.Length -and $typedWord.EndsWith($wordToComplete, [System.StringComparison]::Ordinal)) {
            $head = $typedWord.Substring(0, $typedWord.Length - $wordToComplete.Length)
            $optionValues = @(
                foreach ($result in $optionValues) {
                    if ($result.CompletionText.StartsWith($head, [System.StringComparison]::OrdinalIgnoreCase)) {
                        New-MktempCompletionResult -CompletionText $result.CompletionText.Substring($head.Length) -ListItemText $result.ListItemText -ResultType $result.ResultType -ToolTip $result.ToolTip
                    }
                }
            )
        }

        return $optionValues
    }

    if ($ownsValue) {
        return Get-MktempNoCompletion
    }

    if (-not $state.Terminated -and -not [string]::IsNullOrEmpty($currentWord) -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-MktempCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-MktempCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-MktempOptionDescription -Option $option)
                }
            }
        )
    }

    # mktemp takes at most one TEMPLATE: once it is given, a typed word is kept as it is.
    if ($state.OperandCount -ge 1) {
        if ([string]::IsNullOrEmpty($currentWord)) {
            return Get-MktempNoCompletion
        }

        return @(New-MktempCompletionResult -CompletionText $typedWord -ListItemText $typedWord -ResultType 'ParameterValue' -ToolTip 'mktemp takes at most one TEMPLATE.')
    }

    Complete-MktempTemplate -Prefix $currentWord -Tail $tail
}

Register-ArgumentCompleter -Native -CommandName 'mktemp', 'mktemp.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Mktemp -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
