# stdbuf tab completion for PowerShell
# Static option completion for stdbuf.exe and stdbuf.

Set-StrictMode -Version 2.0

function Get-StdbufCompletionOptions {
    $cache = Get-Variable -Name 'StdbufCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-i', '--input', '-o', '--output', '-e', '--error', '--help', '--version')
    $commandCandidates = @('stdbuf.exe', 'stdbuf')
    foreach ($candidate in $commandCandidates) {
        # Only an application is asked for help: a function, alias or module command of the same
        # name is not stdbuf and must not run on Tab.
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
            Set-Variable -Name 'StdbufCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'StdbufCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'StdbufCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'StdbufCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'StdbufCompletionOptions' -Scope Script).Value
}

function New-StdbufCompletionResult {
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

function Get-StdbufTypedQuote {
    # The first quote typed in a word (ASCII or typographic), or '' when none was typed.
    param([string]$Value)

    if ($Value -match '[''"\u2018-\u201E]') {
        return $Matches[0]
    }

    ''
}

function ConvertFrom-StdbufTypedWord {
    # The value of a typed word. A word holding a quote (ASCII or typographic) is read by the
    # PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes.
    param([string]$Value)

    if (-not (Get-StdbufTypedQuote -Value $Value)) {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    $tokens[0].Value
}

function ConvertTo-StdbufQuotedValue {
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

function Get-StdbufCurrentToken {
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

function Test-StdbufLocalDirectory {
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

function Get-StdbufPathCompletions {
    param([string]$InputPath)

    $cleanInput = ConvertFrom-StdbufTypedWord -Value $InputPath
    $quoteChar = Get-StdbufTypedQuote -Value $InputPath

    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
    } elseif ($cleanInput -match '^[\\/]{2}|[\\/]+$') {
        # A UNC word (any slash spelling) is its own parent, so it is never split to a local root.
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
    if (-not (Test-StdbufLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        return New-StdbufCompletionResult -CompletionText $InputPath -ListItemText $InputPath -ResultType 'ParameterValue' -ToolTip $InputPath
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        # A typed '.\' or './' stays: without a separator COMMAND would be looked up on PATH.
        $pathText = if ($cleanInput -notmatch '[\\/]') {
            $item.Name
        } else {
            Join-Path -Path $parent -ChildPath $item.Name
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-StdbufQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-StdbufCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-StdbufCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Resolve-StdbufModeOption {
    # The MODE option a typed name selects: -i, -o, -e, or a long form or its abbreviation
    # (--out for --output). Anything else is not a MODE option.
    param([string]$Text)

    if ($Text -cmatch '^-[ioe]$') {
        return $Text
    }

    if ($Text.Length -gt 2 -and $Text.StartsWith('--')) {
        foreach ($longOption in @('--input', '--output', '--error')) {
            if ($longOption.StartsWith($Text, [System.StringComparison]::Ordinal)) {
                return $longOption
            }
        }
    }

    $null
}

function Get-StdbufSettledState {
    # Reads only the elements that end before the cursor, by the value stdbuf receives (a
    # quoted '--' is --). stdbuf stops parsing options at the first operand (COMMAND), so
    # everything after it belongs to the child; -i/-o/-e and their long forms take MODE as the
    # next word unless it is attached.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $pendingOption = $null
    $endOfOptions = $false
    $child = $false
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($pendingOption) {
            $pendingOption = $null
        } elseif ($endOfOptions -or -not $text.StartsWith('-') -or $text -eq '-') {
            $child = $true
            break
        } elseif ($text -ceq '--') {
            $endOfOptions = $true
        } elseif (-not $text.Contains('=')) {
            $pendingOption = Resolve-StdbufModeOption -Text $text
        }
    }

    [pscustomobject]@{
        Child         = $child
        EndOfOptions  = $endOfOptions
        PendingOption = $pendingOption
    }
}

function Get-StdbufOptionValueCompletions {
    param(
        [string]$PendingOption,
        [string]$CurrentWord,
        [string]$RawWord
    )

    # The option and the typed MODE: a separate value after a pending option, or the attached
    # form. A quote may open the whole word ('--output=L) or only the value (--output="L).
    $option = $null
    $attached = ''
    $wordQuote = ''
    $valueText = $CurrentWord
    if ($PendingOption) {
        $option = $PendingOption
    } else {
        $word = $CurrentWord
        if ($CurrentWord -match '^[''"\u2018-\u201E]') {
            $wordQuote = $CurrentWord.Substring(0, 1)
            $word = ConvertFrom-StdbufTypedWord -Value $CurrentWord
        }

        if ($word -notmatch '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
            return $null
        }

        $option = Resolve-StdbufModeOption -Text $Matches['option']
        $attached = $Matches['option'] + '='
        $valueText = $Matches['value']
    }

    if ([string]::IsNullOrEmpty($option)) {
        return $null
    }

    $valueQuote = if ($wordQuote) { '' } else { Get-StdbufTypedQuote -Value $valueText }
    $prefix = if ($valueQuote) { ConvertFrom-StdbufTypedWord -Value $valueText } else { $valueText }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-i'] = @(
        @{ Text = '0'; Tip = 'Unbuffered.' }
        @{ Text = '<size>'; Tip = 'Fully buffered with SIZE bytes, e.g. 4K.' }
    )
    $table['-o'] = @(
        @{ Text = 'L'; Tip = 'Line buffered.' }
        @{ Text = '0'; Tip = 'Unbuffered.' }
        @{ Text = '<size>'; Tip = 'Fully buffered with SIZE bytes, e.g. 4K.' }
    )
    $table['-e'] = @(
        @{ Text = 'L'; Tip = 'Line buffered.' }
        @{ Text = '0'; Tip = 'Unbuffered.' }
        @{ Text = '<size>'; Tip = 'Fully buffered with SIZE bytes, e.g. 4K.' }
    )
    $table['--input'] = @(
        @{ Text = '0'; Tip = 'Unbuffered.' }
        @{ Text = '<size>'; Tip = 'Fully buffered with SIZE bytes, e.g. 4K.' }
    )
    $table['--output'] = @(
        @{ Text = 'L'; Tip = 'Line buffered.' }
        @{ Text = '0'; Tip = 'Unbuffered.' }
        @{ Text = '<size>'; Tip = 'Fully buffered with SIZE bytes, e.g. 4K.' }
    )
    $table['--error'] = @(
        @{ Text = 'L'; Tip = 'Line buffered.' }
        @{ Text = '0'; Tip = 'Unbuffered.' }
        @{ Text = '<size>'; Tip = 'Fully buffered with SIZE bytes, e.g. 4K.' }
    )
    if (-not $table.ContainsKey($option)) {
        return $null
    }

    # A recognised value slot always returns an array (possibly empty), so the caller does not fall through to paths.
    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        # Quote the whole --opt=value word so it stays one constant argument.
        $quoteChar = Get-StdbufTypedQuote -Value $CurrentWord
        return , @(
            foreach ($result in Get-StdbufPathCompletions -InputPath $prefix) {
                New-StdbufCompletionResult -CompletionText (ConvertTo-StdbufQuotedValue -Value ($attached + $result.ListItemText) -QuoteChar $quoteChar) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    $results = @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                # The candidate keeps the quote the user typed, around the whole word or the value.
                $text = if ($wordQuote) {
                    ConvertTo-StdbufQuotedValue -Value ($attached + $entry.Text) -QuoteChar $wordQuote
                } elseif ($valueQuote) {
                    $attached + (ConvertTo-StdbufQuotedValue -Value $entry.Text -QuoteChar $valueQuote)
                } else {
                    $attached + $entry.Text
                }

                New-StdbufCompletionResult -CompletionText $text -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
    if ($results.Count -gt 0 -or [string]::IsNullOrEmpty($RawWord)) {
        return , $results
    }

    # A free-form SIZE such as 4K matches no listed MODE: echo the word as typed, so PowerShell's
    # filename fallback cannot offer a file in its place.
    , @(New-StdbufCompletionResult -CompletionText $RawWord -ListItemText $RawWord -ResultType 'ParameterValue' -ToolTip 'Fully buffered with SIZE bytes, e.g. 4K.')
}

function Get-StdbufOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'StdbufCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for stdbuf.'
}

function Get-StdbufCommandNameList {
    $cache = Get-Variable -Name 'StdbufCommandCache' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.Path -eq $env:PATH) {
        return $cache.Value.Names
    }

    # Read the PATH directories directly (Get-Command takes seconds cold). The MSYS exec stdbuf uses
    # finds NAME.exe from a bare NAME; .com/.bat/.cmd need their extension. A network-backed PATH
    # entry (UNC or a mapped drive) is skipped before any existence check, so Tab never reaches a share.
    $found = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $enumerationOptions = [System.IO.EnumerationOptions]::new()
    foreach ($directory in ([string]$env:PATH).Split([System.IO.Path]::PathSeparator)) {
        $directory = $directory.Trim().Trim([char]34)
        if ($directory -eq '' -or -not (Test-StdbufLocalDirectory -Path $directory) -or -not [System.IO.Directory]::Exists($directory)) {
            continue
        }

        foreach ($file in [System.IO.Directory]::GetFiles($directory, '*', $enumerationOptions)) {
            $fileName = [System.IO.Path]::GetFileName($file)
            switch ([System.IO.Path]::GetExtension($fileName).ToLowerInvariant()) {
                '.exe' { [void]$found.Add([System.IO.Path]::GetFileNameWithoutExtension($fileName)) }
                '.com' { [void]$found.Add($fileName) }
                '.bat' { [void]$found.Add($fileName) }
                '.cmd' { [void]$found.Add($fileName) }
            }
        }
    }

    $names = @($found | Sort-Object)
    Set-Variable -Name 'StdbufCommandCache' -Value @{ Path = $env:PATH; Names = $names } -Scope Script
    $names
}

function Get-StdbufCommandOperandCompletion {
    param([string]$CurrentWord)

    $quote = Get-StdbufTypedQuote -Value $CurrentWord
    $prefix = ConvertFrom-StdbufTypedWord -Value $CurrentWord
    if ($prefix -match '[\\/:]|^[.~]') {
        return @()
    }

    @(
        foreach ($name in Get-StdbufCommandNameList) {
            if (-not $name.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                continue
            }

            New-StdbufCompletionResult -CompletionText (ConvertTo-StdbufQuotedValue -Value $name -QuoteChar $quote) -ListItemText $name -ResultType 'Command' -ToolTip 'Command to run with modified buffering.'
        }
    )
}

function Complete-Stdbuf {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-StdbufCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition

    # Words after COMMAND are the child's arguments: no wrapper options or MODEs there, and
    # PowerShell's own completion handles them, except a word whose directory is not a local
    # file system directory (UNC in any spelling, a network drive, another provider): that is
    # echoed, so the engine's file completion cannot reach a share.
    $state = Get-StdbufSettledState -CommandAst $commandAst -CursorPosition $cursorPosition
    if ($state.Child) {
        $childValue = ConvertFrom-StdbufTypedWord -Value $currentWord
        if (-not [string]::IsNullOrEmpty($childValue)) {
            $childParent = if ($childValue -match '^[\\/]{2}|[\\/]$') { $childValue } else { Split-Path -Path $childValue -Parent }
            if ($childParent -and -not (Test-StdbufLocalDirectory -Path $childParent)) {
                return New-StdbufCompletionResult -CompletionText $currentWord -ListItemText $currentWord -ResultType 'ParameterValue' -ToolTip $currentWord
            }
        }

        return @()
    }

    $rawWord = ''
    foreach ($element in $commandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $element.Extent.EndOffset) {
            $rawWord = $element.Extent.Text
            break
        }
    }

    if (-not $state.EndOfOptions) {
        $optionValues = Get-StdbufOptionValueCompletions -PendingOption $state.PendingOption -CurrentWord $currentWord -RawWord $rawWord
        if ($null -ne $optionValues) {
            return $optionValues
        }
    }

    # An empty COMMAND slot returns nothing so the engine lists the current directory ('.\name'),
    # which keeps local scripts reachable; a bare name is searched on PATH only, so once a prefix
    # that is not path-like is typed, PATH executables are what can run.
    if ($currentWord -ne '' -and ($state.EndOfOptions -or -not $currentWord.StartsWith('-'))) {
        $commands = @(Get-StdbufCommandOperandCompletion -CurrentWord $currentWord)
        if ($commands.Count -gt 0) {
            return $commands
        }
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('-') -and -not $state.EndOfOptions) {
        return @(
            foreach ($option in Get-StdbufCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-StdbufCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-StdbufOptionDescription -Option $option)
                }
            }
        )
    }

    Get-StdbufPathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'stdbuf', 'stdbuf.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Stdbuf -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
