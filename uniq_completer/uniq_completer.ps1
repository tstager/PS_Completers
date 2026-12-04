# uniq tab completion for PowerShell
# Static option completion for uniq.exe and uniq.

Set-StrictMode -Version 2.0

function Get-UniqCompletionOptions {
    $cache = Get-Variable -Name 'UniqCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-D', '--all-repeated', '-m', '--group', '-w', '--check-chars', '-c', '--count', '-i', '--ignore-case', '-d', '--repeated', '-s', '--skip-chars', '-f', '--skip-fields', '-u', '--unique', '-z', '--zero-terminated', '-h', '--help', '-V', '--version')
    $commandCandidates = @('uniq.exe', 'uniq')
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

        # Options come only from declaration rows: an indented line that starts with the option
        # spellings ('-c, --no-create', '-d, --date=STRING', '-t STAMP') followed by two spaces
        # and the description, or by nothing. Prose, notes and diagnostics that merely mention
        # an option are not rows.
        $options = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $descriptions = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
        $spelling = '-{1,2}[A-Za-z0-9][A-Za-z0-9-]*(?:\[?=[^\s,\]]+\]?|\s<[^>]+>|\s[A-Z][A-Z_]*)?'
        foreach ($line in ([regex]::Split($helpOutput, '\r?\n'))) {
            $row = [regex]::Match($line, "^\s{1,8}(?<decl>$spelling(?:,\s*$spelling)*)(?:\s{2,}(?<desc>\S.*?))?\s*$")
            if (-not $row.Success) {
                continue
            }

            # The spellings are the declaration's comma-separated names plus any marked alias
            # field in the description ('[alias: -C]').
            $names = @([regex]::Matches($row.Groups['decl'].Value, '(?:^|,\s*)(?<name>-{1,2}[A-Za-z0-9][A-Za-z0-9-]*)') | ForEach-Object { $_.Groups['name'].Value })
            foreach ($aliasField in [regex]::Matches($row.Groups['desc'].Value, '\[(?:short )?alias(?:es)?: (?<list>[^\]]+)\]')) {
                $names += @([regex]::Matches($aliasField.Groups['list'].Value, '(?<![\w-])-{1,2}[A-Za-z0-9][A-Za-z0-9-]*') | ForEach-Object { $_.Value })
            }

            foreach ($normalized in $names) {
                [void]$options.Add($normalized)
                if ($row.Groups['desc'].Success -and -not $descriptions.ContainsKey($normalized)) {
                    $descriptions[$normalized] = $row.Groups['desc'].Value
                }
            }
        }

        if ($options.Count -gt 0) {
            Set-Variable -Name 'UniqCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'UniqCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'UniqCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'UniqCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'UniqCompletionOptions' -Scope Script).Value
}


function New-UniqCompletionResult {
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

function ConvertFrom-UniqTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic), or a bare
    # word with backtick escapes ('a` b'), is read by the PowerShell tokenizer, which drops the
    # quotes and undoes the escapes without evaluating anything. A word that does not read as
    # one string (a variable such as $x`y) is kept as typed.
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

function ConvertTo-UniqQuotedValue {
    # Renders a value as one PowerShell argument: bare when safe and no quote was typed,
    # otherwise in the quote the user typed (single by default). PowerShell reads ' and
    # U+2018-U+201B as single quotes and " and U+201C-U+201E as double quotes.
    param(
        [string]$Value,
        [string]$Quote = ''
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

    if ([string]::IsNullOrEmpty($Quote)) {
        if ($Value -notmatch '[\s{}();,|&<>''"`$@#\u2018-\u201E]') {
            return $Value
        }
        $Quote = "'"
    }

    if ($Quote -match '^[''\u2018-\u201B]$') {
        return $Quote + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $Quote
    }

    $Quote + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $Quote
}

function Get-UniqCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The parser keeps an unterminated quote as one element running to the cursor.
    foreach ($element in $CommandAst.CommandElements) {
        $extent = $element.Extent
        if ($CursorPosition -gt $extent.StartOffset -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Test-UniqLocalDirectory {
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

function Get-UniqPathCompletions {
    # InputPath is the word cut at the cursor; WholeWord is the whole element, which the
    # engine replaces.
    param(
        [string]$InputPath,
        [string]$WholeWord
    )

    $cleanInput = ConvertFrom-UniqTypedWord -Value $InputPath
    $quote = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # A UNC path in any spelling (\\host, //host, /\host\share), a bare host included, gets the
    # whole typed word back before Split-Path sees it (Split-Path turns //host into \), so
    # neither this completer nor PowerShell's own file completion reaches the share.
    if ($cleanInput -match '^[\\/]{2}') {
        return New-UniqCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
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
    if (-not (Test-UniqLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($WholeWord)) {
            return @()
        }

        return New-UniqCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    # Keep the directory part exactly as typed (.\, ./, C:, ...) so no typed text is lost.
    $typedDirectory = if ($cleanInput -match '^(?<dir>.*[\\/]|[A-Za-z]:)') { $Matches['dir'] } else { '' }

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name
        # A bare word starting with a dash is a parameter to PowerShell; anchor it like PowerShell does.
        if ($typedDirectory -eq '' -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-UniqQuotedValue -Value $pathText -Quote $quote
        if ($item.PSIsContainer) {
            New-UniqCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-UniqCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-UniqPendingValueOption {
    # The value option an option word leaves waiting for a separate number, or $null. A short
    # cluster ends in f, s or w after flag letters only (-cf); a value letter earlier in the
    # cluster takes the rest as its value (-fc). getopt accepts any unambiguous prefix of a
    # long option (--skip-f), and '=' attaches the value.
    param([string]$Text)

    if ($Text -cmatch '^-[cdDiuz]*(?<letter>[fsw])$') {
        return '-' + $Matches['letter']
    }

    if (-not $Text.StartsWith('--') -or $Text.Contains('=')) {
        return $null
    }

    $longOptions = @('--all-repeated', '--check-chars', '--count', '--group', '--help', '--ignore-case', '--repeated', '--skip-chars', '--skip-fields', '--unique', '--version', '--zero-terminated')
    $hits = @($longOptions | Where-Object { $_.StartsWith($Text, [System.StringComparison]::Ordinal) })
    if ($hits.Count -eq 1 -and $hits[0] -cin @('--check-chars', '--skip-chars', '--skip-fields')) {
        return $hits[0]
    }

    $null
}

function Get-UniqWordState {
    # Reads the elements that end before the active word: a separate -f/-s/-w (or long form,
    # cluster or abbreviation) leaves its numeric value pending, a '--' that is not such a
    # value ends option parsing, and every other non-option word is an operand (getopt
    # permutes, so options may follow INPUT). A quoted or escaped element counts by the
    # argument uniq receives. Text right of the cursor is never read.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $pendingOption = $null
    $optionsEnded = $false
    $operandCount = 0
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($null -ne $pendingOption) {
            $pendingOption = $null
        } elseif ($optionsEnded -or -not $text.StartsWith('-') -or $text -eq '-') {
            $operandCount++
        } elseif ($text -ceq '--') {
            $optionsEnded = $true
        } else {
            $pendingOption = Get-UniqPendingValueOption -Text $text
        }
    }

    [pscustomobject]@{
        PendingOption = $pendingOption
        OptionsEnded  = $optionsEnded
        OperandCount  = $operandCount
    }
}

function Get-UniqNoCompletion {
    # PowerShell 7.7+ reads a null result as "no completions" and skips its filename fallback.
    # Older versions cannot be stopped at an empty position without inserting text there.
    if ($PSVersionTable.PSVersion -ge [version]'7.7') {
        return $null
    }

    @()
}

function Get-UniqTypedEcho {
    # The whole element under the cursor, offered back unchanged so PowerShell's filename
    # fallback cannot fill a slot the completer owns.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [string]$ToolTip
    )

    foreach ($element in $CommandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $element.Extent.EndOffset) {
            return New-UniqCompletionResult -CompletionText $element.Extent.Text -ResultType 'ParameterValue' -ToolTip $ToolTip
        }
    }
}

function Get-UniqOptionValueCompletions {
    param(
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [string]$CurrentWord,
        [int]$CursorPosition,
        [AllowNull()][string]$PendingOption
    )

    $option = $PendingOption
    $prefix = $CurrentWord
    $attached = ''
    if ([string]::IsNullOrEmpty($option) -and $CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    }

    # --group and --all-repeated take an optional METHOD that uniq accepts only attached
    # (--group=both); after a space the word is the INPUT operand, so they never leave a
    # value pending.
    if ([string]::IsNullOrEmpty($option)) {
        return @()
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['--all-repeated'] = @(
        @{ Text = 'none'; Tip = 'No group separator.' }
        @{ Text = 'prepend'; Tip = 'Separator before each group.' }
        @{ Text = 'separate'; Tip = 'Separator between groups.' }
    )
    $table['--group'] = @(
        @{ Text = 'separate'; Tip = 'Separator between groups.' }
        @{ Text = 'prepend'; Tip = 'Separator before each group.' }
        @{ Text = 'append'; Tip = 'Separator after each group.' }
        @{ Text = 'both'; Tip = 'Separator before and after each group.' }
    )
    foreach ($numericOption in @('-f', '--skip-fields', '-s', '--skip-chars', '-w', '--check-chars')) {
        $table[$numericOption] = 'number'
    }
    if (-not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'number') {
        # An empty slot gets an editable example; '<number>' is only the list text. A typed
        # value is kept as it is, so PowerShell's filename fallback cannot offer a file.
        if ([string]::IsNullOrEmpty($prefix)) {
            return @(New-UniqCompletionResult -CompletionText ($attached + '1') -ListItemText '<number>' -ResultType 'ParameterValue' -ToolTip 'Numeric value, for example 1.')
        }

        return @(Get-UniqTypedEcho -CommandAst $commandAst -CursorPosition $CursorPosition -ToolTip 'Numeric value.')
    }

    $values = @($spec)
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                New-UniqCompletionResult -CompletionText ($attached + $entry.Text) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-UniqOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'UniqCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for uniq.'
}

function Complete-Uniq {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete closes an open quote and spans past the cursor.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-UniqCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $wordState = Get-UniqWordState -CommandAst $commandAst -CursorPosition $cursorPosition

    if (-not $wordState.OptionsEnded) {
        $optionValues = @(Get-UniqOptionValueCompletions -commandAst $commandAst -CurrentWord $currentWord -CursorPosition $cursorPosition -PendingOption $wordState.PendingOption)
        if ($optionValues.Count -gt 0) {
            return $optionValues
        }
    }

    # uniq takes at most INPUT and OUTPUT: once both are given no further path is offered and
    # a typed word is kept as it is.
    $operandSlot = $wordState.OptionsEnded -or -not $currentWord.StartsWith('-') -or $currentWord -eq '-'
    if ($operandSlot -and $wordState.OperandCount -ge 2) {
        if ([string]::IsNullOrEmpty($currentWord)) {
            return Get-UniqNoCompletion
        }

        return @(Get-UniqTypedEcho -CommandAst $commandAst -CursorPosition $cursorPosition -ToolTip 'uniq takes at most INPUT and OUTPUT.')
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    $wholeWord = @($commandAst.CommandElements | Where-Object { $_.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $_.Extent.EndOffset })[0].Extent.Text
    if ($wordState.OptionsEnded) {
        return Get-UniqPathCompletions -InputPath $currentWord -WholeWord $wholeWord
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-UniqCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-UniqCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-UniqOptionDescription -Option $option)
                }
            }
        )
    }

    Get-UniqPathCompletions -InputPath $currentWord -WholeWord $wholeWord
}

Register-ArgumentCompleter -Native -CommandName 'uniq', 'uniq.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Uniq -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
