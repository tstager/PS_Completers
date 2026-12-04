# sha384sum tab completion for PowerShell
# Static option completion for sha384sum.exe and sha384sum.

Set-StrictMode -Version 2.0

function Get-Sha384sumCompletionOptions {
    $cache = Get-Variable -Name 'Sha384sumCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-b', '--binary', '-c', '--check', '-w', '--warn', '--status', '--quiet', '--strict', '--ignore-missing', '--tag', '-t', '--text', '-z', '--zero', '-h', '--help', '-V', '--version')
    $commandCandidates = @('sha384sum.exe', 'sha384sum')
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
            Set-Variable -Name 'Sha384sumCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'Sha384sumCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'Sha384sumCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'Sha384sumCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'Sha384sumCompletionOptions' -Scope Script).Value
}

function New-Sha384sumCompletionResult {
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

function ConvertFrom-Sha384sumTypedWord {
    # Splits the word typed so far into its value and the kind of opening quote the user
    # typed ('' when bare, else ' or "). PowerShell reads U+2018-U+201B as single quotes and
    # U+201C-U+201E as double quotes, so the tokenizer drops either kind and undoes its escapes.
    # A bare word's backtick escapes (a` b, `/`/host) are undone the same way when the
    # tokenizer reads it as one string.
    param([string]$Text)

    $quote = ''
    if ($Text -match '^[''\u2018-\u201B]') {
        $quote = "'"
    } elseif ($Text -match '^["\u201C-\u201E]') {
        $quote = '"'
    }

    if ($quote -or ($Text.Contains('`') -and $Text -notmatch '^[-\u2013-\u2015]')) {
        $tokens = $null
        $parseErrors = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$parseErrors)
        if ($quote -or $tokens[0] -is [System.Management.Automation.Language.StringToken]) {
            $Text = [string]$tokens[0].Value
        }
    }

    [pscustomobject]@{ Value = $Text; Quote = $quote }
}

function Test-Sha384sumArgumentNeedsQuote {
    # Whitespace and argument-mode metacharacters (including the typographic
    # quotes PowerShell treats as quotes) end or split a bare word; a leading
    # '@' or '#' would start a splat or a comment.
    param([string]$Value)

    $Value -match '[\s{}();,|&<>''"`$\u2018-\u201E]' -or $Value -match '^[@#]'
}

function ConvertTo-Sha384sumArgument {
    # Renders a value as one PowerShell argument: bare when safe and no quote was
    # typed, otherwise in the typed quote style (single by default).
    param(
        [string]$Value,
        [string]$Quote
    )

    if (-not $Quote) {
        if (-not (Test-Sha384sumArgumentNeedsQuote -Value $Value)) {
            return $Value
        }

        $Quote = "'"
    }

    if ($Quote -eq "'") {
        return "'" + ($Value -replace '([''\u2018-\u201B])', '$1$1') + "'"
    }

    '"' + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + '"'
}

function Get-Sha384sumCurrentWord {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [string]$Fallback
    )

    # The parser keeps an unterminated quoted word as one element running past the cursor, so
    # the element under the cursor is the whole word even when it holds spaces.
    foreach ($element in $CommandAst.CommandElements | Select-Object -Skip 1) {
        if ($element.Extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $element.Extent.EndOffset) {
            return $element.Extent.Text.Substring(0, $CursorPosition - $element.Extent.StartOffset)
        }
    }

    # Between words, where PowerShell's own word is empty too.
    $Fallback
}

function Test-Sha384sumLocalDirectory {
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

function Get-Sha384sumPathCompletions {
    # InputPath is the word cut at the cursor; WholeWord is the whole element, which the
    # engine replaces.
    param(
        [string]$InputPath,
        [string]$WholeWord
    )

    $typed = ConvertFrom-Sha384sumTypedWord -Text $InputPath
    $cleanInput = $typed.Value

    # A UNC path in any spelling (\\host, //host, /\host\share), a bare host included, gets the
    # whole typed word back before the word is split, so neither this completer nor
    # PowerShell's own file completion reaches the share.
    if ($cleanInput -match '^[\\/]{2}') {
        return New-Sha384sumCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    # Bare names are emitted only when the user typed no directory part. A lone '.', '~' or a
    # trailing '..' segment names a directory itself; any other trailing segment, '.' included,
    # is a name prefix, so '.\.' lists the dotfiles here. The text is split by hand because
    # Split-Path resolves '.' and '..' segments to real folder names.
    $bareNames = $false
    $separator = $cleanInput.LastIndexOfAny([char[]]@('\', '/'))
    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
        $bareNames = $true
    } elseif ($cleanInput -match '(?:^|[\\/])\.\.$' -or $cleanInput -in @('.', '~')) {
        $parent = $cleanInput
        $leaf = ''
    } elseif ($separator -lt 0) {
        $parent = '.'
        $leaf = $cleanInput
        $bareNames = $true
    } else {
        $parent = $cleanInput.Substring(0, $separator + 1)
        $leaf = $cleanInput.Substring($separator + 1)
    }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-Sha384sumLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($WholeWord)) {
            return @()
        }

        return New-Sha384sumCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction SilentlyContinue)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = if ($bareNames) {
            $item.Name
        } else {
            Join-Path -Path $parent -ChildPath $item.Name
        }

        # A bare name starting with a dash would parse as a parameter (and, after '--', it is
        # still a file): anchor it to the current directory as PowerShell's file completion does.
        if ($bareNames -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        # PowerShell expands a leading '~' in a bare native argument but not inside quotes.
        $argumentText = $pathText
        if (($typed.Quote -or (Test-Sha384sumArgumentNeedsQuote -Value $pathText)) -and $pathText -match '^~[\\/]') {
            $argumentText = $HOME + $pathText.Substring(1)
        }

        $quotedPath = ConvertTo-Sha384sumArgument -Value $argumentText -Quote $typed.Quote
        if ($item.PSIsContainer) {
            New-Sha384sumCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-Sha384sumCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-Sha384sumOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'Sha384sumCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for sha384sum.'
}

function Test-Sha384sumCheckMode {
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

function Test-Sha384sumTerminated {
    # True when a committed '--' among the elements strictly left of the cursor word ended
    # option parsing (sha384sum has no option that takes a value).
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        # Read by the value sha384sum receives: '--', "--" and `-- are the bare spelling.
        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($text -ceq '--') {
            return $true
        }
    }

    $false
}

function Complete-Sha384sum {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-Sha384sumCurrentWord -CommandAst $commandAst -CursorPosition $cursorPosition -Fallback $wordToComplete

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    # After a committed '--' every word is a FILE operand, never an option.
    if ($currentWord.StartsWith('-') -and -not (Test-Sha384sumTerminated -CommandAst $commandAst -CursorPosition $cursorPosition)) {
        # Verify mode rejects the hash-output options, so they are not offered there.
        $excluded = if (Test-Sha384sumCheckMode -CommandAst $commandAst -CursorPosition $cursorPosition) { @('-c', '--check', '--tag', '-z', '--zero', '-b', '--binary', '-t', '--text') } else { @() }
        return @(
            foreach ($option in Get-Sha384sumCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal) -and $option -cnotin $excluded) {
                    New-Sha384sumCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-Sha384sumOptionDescription -Option $option)
                }
            }
        )
    }

    $wholeWord = @($commandAst.CommandElements | Where-Object { $_.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $_.Extent.EndOffset })[0].Extent.Text
    Get-Sha384sumPathCompletions -InputPath $currentWord -WholeWord $wholeWord
}

Register-ArgumentCompleter -Native -CommandName 'sha384sum', 'sha384sum.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Sha384sum -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
