# sha1sum tab completion for PowerShell
# Static option completion for sha1sum.exe and sha1sum.

Set-StrictMode -Version 2.0

function Get-Sha1sumCompletionOptions {
    $cache = Get-Variable -Name 'Sha1sumCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-b', '--binary', '-c', '--check', '-w', '--warn', '--status', '--quiet', '--strict', '--ignore-missing', '--tag', '-t', '--text', '-z', '--zero', '-h', '--help', '-V', '--version')
    $commandCandidates = @('sha1sum.exe', 'sha1sum')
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
            Set-Variable -Name 'Sha1sumCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'Sha1sumCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'Sha1sumCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'Sha1sumCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'Sha1sumCompletionOptions' -Scope Script).Value
}

function New-Sha1sumCompletionResult {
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

function Get-Sha1sumTypedQuote {
    # The quote style the user opened the word with ('' when bare). PowerShell treats the
    # typographic quotes U+2018-U+201B as single quotes and U+201C-U+201E as double quotes.
    param([string]$Value)

    if ($Value -match '^[''\u2018-\u201B]') {
        return "'"
    }

    if ($Value -match '^["\u201C-\u201E]') {
        return '"'
    }

    ''
}

function ConvertFrom-Sha1sumTypedWord {
    # The value of a typed word without its quotes and that quote style's escapes. The parser
    # undoes every doubled quote and backtick escape, typographic quotes included; an
    # unterminated quote is closed first. A bare word's backtick escapes (a` b, .`\x) are
    # undone the same way; a bare word that is not one constant string is kept as typed.
    param([string]$Value)

    $quote = Get-Sha1sumTypedQuote -Value $Value
    if (-not $quote) {
        if ($Value.Contains('`')) {
            $command = [System.Management.Automation.Language.Parser]::ParseInput('sha1sum ' + $Value, [ref]$null, [ref]$null).Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
            if ($null -ne $command -and $command.CommandElements.Count -eq 2 -and $command.CommandElements[1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                return $command.CommandElements[1].Value
            }
        }

        return $Value
    }

    foreach ($candidate in @($Value, ($Value + $quote))) {
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput('sha1sum ' + $candidate, [ref]$null, [ref]$parseErrors)
        if ($parseErrors.Count -gt 0) {
            continue
        }

        $command = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
        if ($null -ne $command -and $command.CommandElements.Count -eq 2 -and $command.CommandElements[1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
            return $command.CommandElements[1].Value
        }

        break
    }

    $Value.Substring(1)
}

function ConvertTo-Sha1sumQuotedValue {
    # Renders a value as one PowerShell argument: bare when safe and no quote was typed,
    # otherwise in the typed quote style (single by default). Whitespace and argument-mode
    # metacharacters (including the typographic quotes) end or split a bare word, a leading
    # '@' or '#' would start a splat or a comment, and a leading dash a parameter.
    param(
        [string]$Value,
        [string]$QuoteChar = ''
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

    if (-not $QuoteChar) {
        if ($Value -notmatch '[\s{}();,|&<>''"`$\u2018-\u201E]' -and $Value -notmatch '^[@#\-\u2013-\u2015]') {
            return $Value
        }

        $QuoteChar = "'"
    }

    if ($QuoteChar -ceq "'") {
        return "'" + ($Value -replace '([''\u2018-\u201B])', '$1$1') + "'"
    }

    '"' + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + '"'
}

function Get-Sha1sumCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The word under the cursor is the parser element that contains it, cut at the cursor. An
    # unterminated quote is one element running to the end, so '"my d' stays one word.
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($CursorPosition -gt $element.Extent.StartOffset -and $CursorPosition -le $element.Extent.EndOffset) {
            return $element.Extent.Text.Substring(0, $CursorPosition - $element.Extent.StartOffset)
        }
    }

    ''
}

function Test-Sha1sumLocalDirectory {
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

function Get-Sha1sumPathCompletions {
    # InputPath is the word cut at the cursor; WholeWord is the whole element, which the
    # engine replaces.
    param(
        [string]$InputPath,
        [string]$WholeWord
    )

    $cleanInput = ConvertFrom-Sha1sumTypedWord -Value $InputPath
    $quoteChar = Get-Sha1sumTypedQuote -Value $InputPath

    # A UNC path in any spelling (\\host, //host, /\host\share), a bare host included, gets the
    # whole typed word back before the word is split, so neither this completer nor
    # PowerShell's own file completion reaches the share.
    if ($cleanInput -match '^[\\/]{2}') {
        return New-Sha1sumCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    # The typed directory part (separators and any .\ or ./ kept exactly as typed) is reused as
    # the candidate prefix, so completion never rewrites or drops typed text.
    $null = $cleanInput -match '(?s)^(?<prefix>.*[\\/:])?(?<leaf>[^\\/:]*)$'
    $prefix = if ($Matches.ContainsKey('prefix')) { $Matches['prefix'] } else { '' }
    $leaf = $Matches['leaf']
    $parent = if ($prefix) { $prefix } else { '.' }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-Sha1sumLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($WholeWord)) {
            return @()
        }

        return New-Sha1sumCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $prefix + $item.Name

        # A bare relative name starting with a dash would parse as a parameter; PowerShell's own
        # file completion prefixes the current directory instead.
        if (-not $prefix -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-Sha1sumQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-Sha1sumCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-Sha1sumCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-Sha1sumOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'Sha1sumCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for sha1sum.'
}

function Test-Sha1sumCheckMode {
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

function Test-Sha1sumTerminated {
    # True when a committed '--' among the elements strictly left of the cursor word ended
    # option parsing (sha1sum has no option that takes a value).
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        # Read by the value sha1sum receives: '--', "--" and `-- are the bare spelling.
        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($text -ceq '--') {
            return $true
        }
    }

    $false
}

function Get-Sha1sumExcludedOptionSet {
    param([bool]$Checking)

    # The tool rejects verify-only options when hashing, and hash-output options when verifying.
    if ($Checking) {
        return @('-c', '--check', '--tag', '-z', '--zero', '-b', '--binary', '-t', '--text')
    }

    @('-w', '--warn', '--status', '--quiet', '--strict', '--ignore-missing')
}

function Complete-Sha1sumShortFlagCluster {
    param(
        [string]$CurrentWord,
        [bool]$Checking
    )

    # Every sha1sum option is a boolean switch, so '-cw' is '-c -w'; extend a cluster of known
    # short flags with each flag not yet in it.
    if ($CurrentWord -notmatch '^-[A-Za-z]{2,}$') {
        return @()
    }

    $shortFlags = @(Get-Sha1sumCompletionOptions | Where-Object { $_ -cmatch '^-[A-Za-z]$' })
    $usedLetters = @($CurrentWord.Substring(1).ToCharArray() | ForEach-Object { [string]$_ })
    foreach ($letter in $usedLetters) {
        if (('-' + $letter) -cnotin $shortFlags) {
            return @()
        }
    }

    # A cluster that already mixes modes ('-bc', '-w' without verify mode) is invalid; offer
    # nothing rather than extend it.
    $excluded = Get-Sha1sumExcludedOptionSet -Checking ($Checking -or 'c' -cin $usedLetters)
    foreach ($letter in $usedLetters) {
        if ($letter -cne 'c' -and ('-' + $letter) -cin $excluded) {
            return @()
        }
    }

    @(
        foreach ($flag in $shortFlags) {
            $letter = $flag.Substring(1)
            if ($letter -cin $usedLetters -or $flag -cin $excluded) {
                continue
            }

            $clustered = $CurrentWord + $letter
            New-Sha1sumCompletionResult -CompletionText $clustered -ListItemText $clustered -ResultType 'ParameterName' -ToolTip ('{0}: {1}' -f $flag, (Get-Sha1sumOptionDescription -Option $flag))
        }
    )
}

function Complete-Sha1sum {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete closes an open quote and spans past the cursor.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-Sha1sumCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    # After a committed '--' every word is a FILE operand, never an option.
    if ($currentWord.StartsWith('-') -and -not (Test-Sha1sumTerminated -CommandAst $commandAst -CursorPosition $cursorPosition)) {
        $checking = Test-Sha1sumCheckMode -CommandAst $commandAst -CursorPosition $cursorPosition
        $excluded = Get-Sha1sumExcludedOptionSet -Checking $checking
        $optionMatches = @(
            foreach ($option in Get-Sha1sumCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal) -and $option -cnotin $excluded) {
                    New-Sha1sumCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-Sha1sumOptionDescription -Option $option)
                }
            }
        )
        if ($optionMatches.Count -gt 0) {
            return $optionMatches
        }

        return Complete-Sha1sumShortFlagCluster -CurrentWord $currentWord -Checking $checking
    }

    $wholeWord = @($commandAst.CommandElements | Where-Object { $_.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $_.Extent.EndOffset })[0].Extent.Text
    Get-Sha1sumPathCompletions -InputPath $currentWord -WholeWord $wholeWord
}

Register-ArgumentCompleter -Native -CommandName 'sha1sum', 'sha1sum.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Sha1sum -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
