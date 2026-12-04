# sha512sum tab completion for PowerShell
# Static option completion for sha512sum.exe and sha512sum.

Set-StrictMode -Version 2.0

function Get-Sha512sumCompletionOptions {
    $cache = Get-Variable -Name 'Sha512sumCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-b', '--binary', '-c', '--check', '-w', '--warn', '--status', '--quiet', '--strict', '--ignore-missing', '--tag', '-t', '--text', '-z', '--zero', '-h', '--help', '-V', '--version')
    $commandCandidates = @('sha512sum.exe', 'sha512sum')
    foreach ($candidate in $commandCandidates) {
        $command = Get-Command -Name $candidate -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if ($null -eq $command) {
            continue
        }

        # The status is reset first: a command that sets none (a script on PATH) must not leave
        # it unset under StrictMode or carry a failure from the user's previous command.
        try {
            $global:LASTEXITCODE = 0
            $helpLines = @($null | & $command.Source --help 2>$null | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' })
        } catch {
            continue
        }

        # Only a successful run is trusted, and only its option declaration column is read: an
        # indented line that starts with the option spellings ('  -b, --binary   read in ...'),
        # each of which may carry a value placeholder after one space ('--opt <VALUE>', '-o N').
        # Diagnostics and prose that mention an option never become candidates.
        if ($LASTEXITCODE -ne 0) {
            continue
        }

        $options = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $descriptions = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        $spellingPattern = '--?[A-Za-z0-9][^\s,]*(?: (?:<[^<>\s]+>|\[[^\[\]\s]+\]|[A-Z][A-Z0-9_-]*))?'
        foreach ($line in $helpLines) {
            if ($line -cnotmatch ('^\s+(?<declaration>' + $spellingPattern + '(?:,\s*' + $spellingPattern + ')*)(?:\s{2,}(?<description>\S.*?))?\s*$')) {
                continue
            }

            $description = $Matches['description']
            foreach ($spelling in ($Matches['declaration'] -split ',\s*')) {
                $option = $spelling -replace '[=\[\s].*$', ''
                if ($option -notmatch '^-{1,2}[A-Za-z0-9][A-Za-z0-9-]*$') {
                    continue
                }

                [void]$options.Add($option)
                if ($description -and -not $descriptions.ContainsKey($option)) {
                    $descriptions[$option] = $description
                }
            }
        }

        if ($options.Count -gt 0) {
            Set-Variable -Name 'Sha512sumCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'Sha512sumCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'Sha512sumCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'Sha512sumCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'Sha512sumCompletionOptions' -Scope Script).Value
}

function New-Sha512sumCompletionResult {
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

function ConvertFrom-Sha512sumTypedWord {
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

function ConvertTo-Sha512sumQuotedValue {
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

function Get-Sha512sumCurrentToken {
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

function Test-Sha512sumLocalDirectory {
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

function Get-Sha512sumPathCompletions {
    # InputPath is the word cut at the cursor; WholeWord is the whole element, which the
    # engine replaces.
    param(
        [string]$InputPath,
        [string]$WholeWord
    )

    $cleanInput = ConvertFrom-Sha512sumTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # A UNC path in any spelling (\\host, //host, /\host\share), a bare host included, gets the
    # whole typed word back before Split-Path sees it (Split-Path turns //host into \), so
    # neither this completer nor PowerShell's own file completion reaches the share.
    if ($cleanInput -match '^[\\/]{2}') {
        return New-Sha512sumCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
    } elseif ($cleanInput -match '[\\/]+$') {
        $parent = $cleanInput
        $leaf = ''
    } else {
        $parent = Split-Path -Path $cleanInput -Parent
        if ([string]::IsNullOrWhiteSpace($parent)) {
            $parent = '.'
        }

        $leaf = Split-Path -Path $cleanInput -Leaf
    }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-Sha512sumLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($WholeWord)) {
            return @()
        }

        return New-Sha512sumCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -Force -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    # Candidates keep the directory part exactly as typed (including a leading .\ or ./).
    $typedDirectory = $cleanInput.Substring(0, $cleanInput.LastIndexOfAny([char[]]'\/:') + 1)
    $separator = if ($typedDirectory -match '[\\/]$') { $typedDirectory[-1] } else { [System.IO.Path]::DirectorySeparatorChar }

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name

        # A bare word starting with a dash parses as a parameter; anchor it to the current directory.
        if (-not $typedDirectory -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + $separator + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith($separator)) {
            $pathText += $separator
        }

        $quotedPath = ConvertTo-Sha512sumQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-Sha512sumCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-Sha512sumCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Complete-Sha512sumOperand {
    param(
        [string]$CurrentWord,
        [string]$WholeWord,
        [string[]]$TokensBeforeCurrent
    )

    # The word is completed on its own: an unquoted path with spaces is already several
    # arguments, and PowerShell replaces only the last one, so it is never re-joined.
    $results = @(Get-Sha512sumPathCompletions -InputPath $CurrentWord -WholeWord $WholeWord)

    # After -c/--check (or a cluster containing c) the operand is a checksum manifest, so
    # manifest-shaped files are listed first.
    $checking = $false
    foreach ($token in $TokensBeforeCurrent) {
        if ($token -ceq '--check' -or ($token -cmatch '^-[A-Za-z]+$' -and $token.Contains('c'))) {
            $checking = $true
        }
    }

    if (-not $checking) {
        return $results
    }

    $manifests = [System.Collections.Generic.List[object]]::new()
    $others = [System.Collections.Generic.List[object]]::new()
    foreach ($result in $results) {
        if ($result.ResultType -eq 'ProviderItem' -and $result.ListItemText -match '(?i)(^|[\\/])(SHA512SUMS?|CHECKSUMS?(\.txt)?|[^\\/]*\.(sha512|sha512sum|sha|sum|sums|txt))$') {
            $manifests.Add((New-Sha512sumCompletionResult -CompletionText $result.CompletionText -ListItemText $result.ListItemText -ResultType $result.ResultType -ToolTip ('Checksum manifest to verify: ' + $result.ToolTip)))
        } else {
            $others.Add($result)
        }
    }

    @($manifests.ToArray() + $others.ToArray())
}

function Complete-Sha512sumShortFlagCluster {
    param([string]$CurrentWord)

    # Every sha512sum option is a boolean switch, so '-cw' is '-c -w'; extend a cluster of known
    # short flags with each flag not yet in it.
    if ($CurrentWord -notmatch '^-[A-Za-z]{2,}$') {
        return @()
    }

    $shortFlags = @(Get-Sha512sumCompletionOptions | Where-Object { $_ -cmatch '^-[A-Za-z]$' })
    $usedLetters = @($CurrentWord.Substring(1).ToCharArray() | ForEach-Object { [string]$_ })
    foreach ($letter in $usedLetters) {
        if (('-' + $letter) -cnotin $shortFlags) {
            return @()
        }
    }

    @(
        foreach ($flag in $shortFlags) {
            $letter = $flag.Substring(1)
            if ($letter -cin $usedLetters) {
                continue
            }

            $clustered = $CurrentWord + $letter
            New-Sha512sumCompletionResult -CompletionText $clustered -ListItemText $clustered -ResultType 'ParameterName' -ToolTip ('{0}: {1}' -f $flag, (Get-Sha512sumOptionDescription -Option $flag))
        }
    )
}

function Get-Sha512sumOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'Sha512sumCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for sha512sum.'
}

function Complete-Sha512sum {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-Sha512sumCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition

    # Option words settled left of the cursor word; a committed '--' ends option parsing, so
    # later words are files and neither options nor verify-mode switches.
    $terminated = $false
    $tokensBeforeCurrent = @(
        foreach ($element in ($commandAst.CommandElements | Select-Object -Skip 1)) {
            if ($element.Extent.EndOffset -ge $cursorPosition) {
                break
            }

            $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
            if ($text -ceq '--') {
                $terminated = $true
                break
            }

            $text
        }
    )

    if ([string]::IsNullOrEmpty($currentWord)) {
        $checking = @($tokensBeforeCurrent | Where-Object { $_ -ceq '--check' -or ($_ -cmatch '^-[A-Za-z]+$' -and $_.Contains('c')) }).Count -gt 0
        if ($checking) {
            return Complete-Sha512sumOperand -CurrentWord '' -TokensBeforeCurrent $tokensBeforeCurrent
        }

        return @()
    }

    if (-not $terminated -and $currentWord.StartsWith('-')) {
        $optionMatches = @(
            foreach ($option in Get-Sha512sumCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-Sha512sumCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-Sha512sumOptionDescription -Option $option)
                }
            }
        )
        if ($optionMatches.Count -gt 0) {
            return $optionMatches
        }

        return Complete-Sha512sumShortFlagCluster -CurrentWord $currentWord
    }

    $wholeWord = @($commandAst.CommandElements | Where-Object { $_.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $_.Extent.EndOffset })[0].Extent.Text
    Complete-Sha512sumOperand -CurrentWord $currentWord -WholeWord $wholeWord -TokensBeforeCurrent $tokensBeforeCurrent
}

Register-ArgumentCompleter -Native -CommandName 'sha512sum', 'sha512sum.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Sha512sum -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
