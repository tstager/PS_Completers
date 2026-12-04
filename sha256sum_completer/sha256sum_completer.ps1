# sha256sum tab completion for PowerShell
# Static option completion for sha256sum.exe and sha256sum.

Set-StrictMode -Version 2.0

function Get-Sha256sumCompletionOptions {
    $cache = Get-Variable -Name 'Sha256sumCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-b', '--binary', '-c', '--check', '-w', '--warn', '--status', '--quiet', '--ignore-missing', '--strict', '-z', '--tag', '-t', '--text', '--zero', '-h', '--help', '-V', '--version')
    $commandCandidates = @('sha256sum.exe', 'sha256sum')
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
            Set-Variable -Name 'Sha256sumCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'Sha256sumCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'Sha256sumCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'Sha256sumCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'Sha256sumCompletionOptions' -Scope Script).Value
}


function New-Sha256sumCompletionResult {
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

function ConvertFrom-Sha256sumTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic), or a bare
    # word with backtick escapes (a` b, `/`/host), is read by the PowerShell tokenizer, which
    # drops the quotes and undoes the escapes without evaluating anything. A word that does not
    # read as one string is kept as typed.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]' -and -not ($Value.Contains('`') -and $Value -notmatch '^[-\u2013-\u2015]')) {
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

function ConvertTo-Sha256sumQuotedValue {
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

function Get-Sha256sumCurrentToken {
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

function Test-Sha256sumLocalDirectory {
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

function Get-Sha256sumPathCompletions {
    # InputPath is the word cut at the cursor; WholeWord is the whole element, which the
    # engine replaces.
    param(
        [string]$InputPath,
        [string]$WholeWord
    )

    $cleanInput = [string](ConvertFrom-Sha256sumTypedWord -Value $InputPath)
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # A UNC path in any spelling (\\host, //host, /\host\share), a bare host included, gets the
    # whole typed word back before the word is split, so neither this completer nor
    # PowerShell's own file completion reaches the share.
    if ($cleanInput -match '^[\\/]{2}') {
        return New-Sha256sumCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    # The typed directory text (up to the last separator) is kept verbatim, so a typed .\ or ../
    # prefix and the typed separator style survive.
    $separatorIndex = $cleanInput.LastIndexOfAny([char[]]@('\', '/'))
    $typedDirectory = if ($separatorIndex -ge 0) {
        $cleanInput.Substring(0, $separatorIndex + 1)
    } elseif ($cleanInput -match '^[A-Za-z]:') {
        $cleanInput.Substring(0, 2)
    } else {
        ''
    }
    $leaf = $cleanInput.Substring($typedDirectory.Length)
    $parent = if ($typedDirectory) { $typedDirectory } else { '.' }
    $separator = if ($separatorIndex -ge 0) { $cleanInput[$separatorIndex] } else { [System.IO.Path]::DirectorySeparatorChar }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-Sha256sumLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($WholeWord)) {
            return @()
        }

        return New-Sha256sumCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name

        # PowerShell reads a bare word starting with a dash as a parameter, so a dash-leading
        # name gets the current-directory prefix, as PowerShell's own file completion does.
        if (-not $typedDirectory -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + $separator + $pathText
        }

        if ($item.PSIsContainer) {
            $pathText += $separator
        }

        $quotedPath = ConvertTo-Sha256sumQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-Sha256sumCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-Sha256sumCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-Sha256sumOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'Sha256sumCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for sha256sum.'
}

function Test-Sha256sumCheckMode {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # True when another word on the line selects verify mode: -c, a short cluster containing c,
    # or --check and its unambiguous abbreviations (--c, --ch, ...). Words after '--' are files.
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($CursorPosition -ge $element.Extent.StartOffset -and $CursorPosition -le $element.Extent.EndOffset) {
            continue
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($text -ceq '--') {
            break
        }

        if (($text -cmatch '^-[A-Za-z]+$' -and $text.Contains('c')) -or ($text.Length -ge 3 -and '--check'.StartsWith($text, [System.StringComparison]::Ordinal))) {
            return $true
        }
    }

    $false
}

function Test-Sha256sumTerminated {
    # True when a committed '--' among the elements strictly left of the cursor word ended
    # option parsing (sha256sum has no option that takes a value).
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        # Read by the value sha256sum receives: '--', "--" and `-- are the bare spelling.
        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($text -ceq '--') {
            return $true
        }
    }

    $false
}

function Complete-Sha256sum {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-Sha256sumCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition

    if ([string]::IsNullOrEmpty($currentWord)) {
        return Get-Sha256sumPathCompletions -InputPath ''
    }

    # After a committed '--' every word is a FILE operand, never an option.
    if ($currentWord.StartsWith('-') -and -not (Test-Sha256sumTerminated -CommandAst $commandAst -CursorPosition $cursorPosition)) {
        # Verify mode rejects the hash-output options, so they are not offered there.
        $excluded = if (Test-Sha256sumCheckMode -CommandAst $commandAst -CursorPosition $cursorPosition) { @('-c', '--check', '--tag', '-z', '--zero', '-b', '--binary', '-t', '--text') } else { @() }
        return @(
            foreach ($option in Get-Sha256sumCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal) -and $option -cnotin $excluded) {
                    New-Sha256sumCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-Sha256sumOptionDescription -Option $option)
                }
            }
        )
    }

    $wholeWord = @($commandAst.CommandElements | Where-Object { $_.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $_.Extent.EndOffset })[0].Extent.Text
    Get-Sha256sumPathCompletions -InputPath $currentWord -WholeWord $wholeWord
}

Register-ArgumentCompleter -Native -CommandName 'sha256sum', 'sha256sum.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Sha256sum -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
