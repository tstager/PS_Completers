# realpath tab completion for PowerShell
# Static option completion for realpath.exe and realpath.

Set-StrictMode -Version 2.0

function Get-RealpathCompletionOptions {
    $cache = Get-Variable -Name 'RealpathCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-q', '--quiet', '-s', '--strip', '--no-symlinks', '-z', '--zero', '-L', '--logical', '-P', '--physical', '-E', '--canonicalize', '-e', '--canonicalize-existing', '-m', '--canonicalize-missing', '--relative-to', '--relative-base', '-h', '--help', '-V', '--version')
    $commandCandidates = @('realpath.exe', 'realpath')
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
            Set-Variable -Name 'RealpathCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'RealpathCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'RealpathCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'RealpathCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'RealpathCompletionOptions' -Scope Script).Value
}


function New-RealpathCompletionResult {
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

function ConvertFrom-RealpathTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]') {
        if ($Value.IndexOf([char]'`') -lt 0) {
            return $Value
        }

        # A bare word with backtick escapes (my` dir) is read by the parser in argument mode,
        # which resolves the escapes without evaluating anything.
        $ast = [System.Management.Automation.Language.Parser]::ParseInput('realpath ' + $Value, [ref]$null, [ref]$null)
        $command = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
        if ($null -ne $command -and $command.CommandElements.Count -eq 2 -and
            ($command.CommandElements[1] -is [System.Management.Automation.Language.StringConstantExpressionAst] -or
             $command.CommandElements[1] -is [System.Management.Automation.Language.ExpandableStringExpressionAst])) {
            return $command.CommandElements[1].Value
        }

        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    # Text after the closing quote belongs to the same word; there is no single value to complete.
    if ($tokens.Count -gt 2) {
        return $null
    }

    $tokens[0].Value
}

function ConvertTo-RealpathQuotedValue {
    param(
        [string]$Value,
        [string]$QuoteChar = ''
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

    # Keep the quote the user opened with; otherwise quote only when the bare word
    # would be split, expanded or re-parsed by PowerShell's argument mode.
    # PowerShell reads ' and U+2018-U+201B as single quotes and " and U+201C-U+201E as double quotes.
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

function Get-RealpathCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [string]$Fallback
    )

    # The parser keeps an unterminated quoted path as one element running to the
    # cursor, so read the word from the element that contains the cursor.
    foreach ($element in $CommandAst.CommandElements) {
        $extent = $element.Extent
        if ($CursorPosition -gt $extent.StartOffset -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    $Fallback
}

function Get-RealpathWordTail {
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

function Test-RealpathLocalDirectory {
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

function Get-RealpathPathCompletions {
    param(
        [string]$InputPath,
        [switch]$Attached,
        [string]$Tail = ''
    )

    $cleanInput = ConvertFrom-RealpathTypedWord -Value $InputPath
    if ($null -eq $cleanInput) {
        return @()
    }

    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }
    # The directory part exactly as typed (.\, ./, ..\ and separators included), so no typed text is lost.
    $typedDir = if ($cleanInput -match '^(?<dir>.*[\\/])') { $Matches['dir'] } else { '' }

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

    # Only a local file system directory is looked up. Anything else echoes the whole typed word
    # (Tail is the text right of the cursor, which PowerShell replaces too), so PowerShell's own
    # file completion does not retry the same location.
    # Split-Path reads a host-only '//server' as the drive root '\', so the typed word is checked too.
    if ($cleanInput -match '^[\\/]{2}' -or -not (Test-RealpathLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        $typedWord = $InputPath + $Tail
        return New-RealpathCompletionResult -CompletionText $typedWord -ListItemText $typedWord -ResultType 'ParameterValue' -ToolTip $typedWord
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = if ($typedDir -or $parent -eq '.') {
            $typedDir + $item.Name
        } else {
            Join-Path -Path $parent -ChildPath $item.Name
        }

        # A whole-word value starting with a dash would be read by PowerShell as a parameter.
        if (-not $Attached -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-RealpathQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-RealpathCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-RealpathCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-RealpathOptionValueCompletions {
    param(
        [System.Management.Automation.Language.CommandAst]$commandAst,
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
    } elseif (-not $CurrentWord.StartsWith('-')) {
        $elements = @($commandAst.CommandElements | ForEach-Object { $_.Extent.Text })
        if ([string]::IsNullOrEmpty($CurrentWord)) {
            if ($elements.Count -gt 1) {
                $option = ConvertFrom-RealpathTypedWord -Value $elements[-1]
            }
        } elseif ($elements.Count -gt 2 -and $elements[-1] -eq $CurrentWord) {
            $option = ConvertFrom-RealpathTypedWord -Value $elements[-2]
        }
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['--relative-to'] = 'path'
    $table['--relative-base'] = 'path'
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-RealpathPathCompletions -InputPath $prefix -Attached:([bool]$attached) -Tail $Tail) {
                New-RealpathCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType $result.ResultType -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                New-RealpathCompletionResult -CompletionText ($attached + $entry.Text) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-RealpathOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'RealpathCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for realpath.'
}

function Complete-Realpath {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-RealpathCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition -Fallback $wordToComplete
    $tail = Get-RealpathWordTail -CommandAst $commandAst -CursorPosition $cursorPosition

    # After a committed '--' every word is an operand, dash-leading names included. A '--'
    # right after --relative-to or --relative-base is that option's value, not the terminator.
    $optionsEnded = $false
    $valuePending = $false
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $cursorPosition) {
            break
        }

        $word = ConvertFrom-RealpathTypedWord -Value $element.Extent.Text
        if ($valuePending) {
            $valuePending = $false
        } elseif ($word -ceq '--') {
            $optionsEnded = $true
            break
        } else {
            $valuePending = $word -ceq '--relative-to' -or $word -ceq '--relative-base'
        }
    }

    if (-not $optionsEnded) {
        $optionValues = @(Get-RealpathOptionValueCompletions -commandAst $commandAst -CurrentWord $currentWord -Tail $tail)
        if ($optionValues.Count -gt 0) {
            return $optionValues
        }
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if (-not $optionsEnded -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-RealpathCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-RealpathCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-RealpathOptionDescription -Option $option)
                }
            }
        )
    }

    Get-RealpathPathCompletions -InputPath $currentWord -Tail $tail
}

Register-ArgumentCompleter -Native -CommandName 'realpath', 'realpath.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Realpath -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
