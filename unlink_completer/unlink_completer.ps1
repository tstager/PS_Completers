# unlink tab completion for PowerShell
# Static option completion for unlink.exe and unlink.

Set-StrictMode -Version 2.0

function Get-UnlinkCompletionOptions {
    $cache = Get-Variable -Name 'UnlinkCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('--help', '--version')
    $commandCandidates = @('unlink.exe', 'unlink')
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
            # Only option rows (indented, starting with a dash) declare options, and only in
            # their declaration column, before the two-space gap that opens the description.
            # Prose such as "Note: --old is no longer accepted." is never harvested.
            if ($line -notmatch '^\s+-') {
                continue
            }

            $declaration = ($line.Trim() -split '\s{2,}', 2)[0]
            foreach ($match in [regex]::Matches($declaration, '(?<!\S)(--?[A-Za-z0-9][A-Za-z0-9-]*)(?=(\s|,|=|\[|$))')) {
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
            Set-Variable -Name 'UnlinkCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'UnlinkCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'UnlinkCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'UnlinkCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'UnlinkCompletionOptions' -Scope Script).Value
}

function New-UnlinkCompletionResult {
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

function ConvertFrom-UnlinkTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes,
    # even when the word is an unterminated quote running to the cursor. A bare word is
    # decoded the same way (backtick escapes such as 'a` b') when the tokenizer reads all of
    # it as one string; otherwise it is kept as typed.
    param([string]$Value)

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    if ($Value -match '^[''"\u2018-\u201E]') {
        return $tokens[0].Value
    }

    if ($tokens[0] -is [System.Management.Automation.Language.StringToken] -and $tokens[0].Extent.EndOffset -eq $Value.Length) {
        return $tokens[0].Value
    }

    $Value
}

function Get-UnlinkElementValue {
    # The argument a settled element passes to unlink: the decoded value of a quoted or
    # escaped constant, otherwise the element text as typed.
    param([System.Management.Automation.Language.Ast]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Element.Value
    }

    $Element.Extent.Text
}

function ConvertTo-UnlinkQuotedValue {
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
        if ($Value -notmatch '[\s{}();,|&<>''"`$@#\u2018-\u201E]') {
            return $Value
        }

        $QuoteChar = "'"
    }

    if ($QuoteChar -match '^[''\u2018-\u201B]$') {
        return $QuoteChar + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $QuoteChar
    }

    $QuoteChar + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $QuoteChar
}

function Get-UnlinkCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [string]$Fallback
    )

    # The parser keeps an unterminated quote as one element running to the
    # cursor, so the word under the cursor is read from the AST, not by splitting
    # the line on whitespace.
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    # No element under the cursor (it sits in whitespace): the engine's word is empty.
    $Fallback
}

function Test-UnlinkLocalDirectory {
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

function Get-UnlinkPathCompletions {
    # InputPath is the word cut at the cursor; WholeWord is the whole element, which the
    # engine replaces.
    param(
        [string]$InputPath,
        [string]$WholeWord
    )

    $cleanInput = ConvertFrom-UnlinkTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # A UNC path in any spelling (\\host, //host, /\host\share), a bare host included, gets the
    # whole typed word back before Split-Path sees it (Split-Path turns //host into \), so
    # neither this completer nor PowerShell's own file completion reaches the share.
    if ($cleanInput -match '^[\\/]{2}') {
        return New-UnlinkCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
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
    if (-not (Test-UnlinkLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($WholeWord)) {
            return @()
        }

        return New-UnlinkCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    # The directory part is kept exactly as typed (including a leading .\ or ./). A bare
    # name starting with a dash would parse as a parameter, so it gets a .\ prefix, the
    # way PowerShell's own file completion does.
    $typedDirectory = if ([string]::IsNullOrWhiteSpace($cleanInput) -or -not $cleanInput.EndsWith($leaf, [System.StringComparison]::Ordinal)) {
        ''
    } else {
        $cleanInput.Substring(0, $cleanInput.Length - $leaf.Length)
    }

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name
        if (-not $typedDirectory -and $item.Name -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-UnlinkQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-UnlinkCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-UnlinkCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-UnlinkOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'UnlinkCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for unlink.'
}

function Complete-Unlink {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = if ($cursorPosition -gt $commandAst.Extent.EndOffset) {
        ''
    } else {
        Get-UnlinkCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition -Fallback $wordToComplete
    }

    # Settled words are the elements that end before the cursor, read by literal value. A
    # settled '--' ends option parsing; every other non-option word is the FILE operand.
    $terminated = $false
    $operandCount = 0
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $cursorPosition) {
            break
        }

        $value = Get-UnlinkElementValue -Element $element
        if (-not $terminated -and $value -ceq '--') {
            $terminated = $true
        } elseif ($terminated -or -not $value.StartsWith('-') -or $value -eq '-') {
            $operandCount++
        }
    }

    # unlink reads options on either side of its FILE operand, so option names stay offered
    # until a settled '--'.
    if (-not $terminated -and $currentWord.StartsWith('-')) {
        $optionResults = @(
            foreach ($option in Get-UnlinkCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-UnlinkCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-UnlinkOptionDescription -Option $option)
                }
            }
        )

        if ($optionResults.Count -gt 0 -or $operandCount -eq 0) {
            return $optionResults
        }
    }

    # The engine replaces the whole word under the cursor, so an echo is the whole word.
    $typedWord = $currentWord
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $element.Extent.EndOffset) {
            $typedWord = $element.Extent.Text
        }
    }

    if ($operandCount -ge 1) {
        # unlink takes exactly one FILE: keep a typed word as it is, offer nothing new.
        if ([string]::IsNullOrEmpty($currentWord)) {
            # PowerShell 7.7+ reads a null result as "no completions" and skips its filename
            # fallback; older versions cannot be stopped at an empty position without
            # inserting text there.
            if ($PSVersionTable.PSVersion -ge [version]'7.7') {
                return $null
            }

            return @()
        }

        return @(New-UnlinkCompletionResult -CompletionText $typedWord -ListItemText $typedWord -ResultType 'ParameterValue' -ToolTip 'unlink takes exactly one FILE operand.')
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    Get-UnlinkPathCompletions -InputPath $currentWord -WholeWord $typedWord
}

Register-ArgumentCompleter -Native -CommandName 'unlink', 'unlink.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Unlink -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
