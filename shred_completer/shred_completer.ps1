# shred tab completion for PowerShell
# Static option completion for shred.exe and shred.

Set-StrictMode -Version 2.0

function Get-ShredCompletionOptions {
    $cache = Get-Variable -Name 'ShredCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-f', '--force', '-n', '--iterations', '-s', '--size', '-u', '--remove', '-v', '--verbose', '-x', '--exact', '-r', '-z', '--zero', '--random-source', '-h', '--help', '-V', '--version', '-b')
    $commandCandidates = @('shred.exe', 'shred')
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
        # indented line that starts with the option spellings, each of which may carry a value
        # placeholder after one space ('  -n, --iterations <NUMBER>   overwrite ...', '-s N').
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
            Set-Variable -Name 'ShredCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'ShredCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'ShredCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'ShredCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'ShredCompletionOptions' -Scope Script).Value
}


function New-ShredCompletionResult {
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

function Remove-ShredOuterQuotes {
    # The parser resolves the typed quotes and escapes ('it''s, with` s) and reads an
    # unterminated quote to its end. A bare word that does not parse (it's) is a name typed
    # as is: the parser would drop its apostrophe.
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput('x ' + $Value, [ref]$tokens, [ref]$parseErrors)
    $quotes = "'" + '"' + [char]0x2018 + [char]0x2019 + [char]0x201A + [char]0x201B + [char]0x201C + [char]0x201D + [char]0x201E
    if (@($parseErrors).Count -gt 0 -and -not $quotes.Contains($Value[0])) {
        return $Value
    }

    $element = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
    if ($null -ne $element -and $element.CommandElements.Count -eq 2) {
        $argument = $element.CommandElements[1]
        if ($argument -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $argument -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
            return $argument.Value
        }
    }

    $Value
}

function ConvertTo-ShredQuotedValue {
    # Quote is the quote character the user typed ('' when none): its kind is kept, and a
    # value that needs quoting without one is single-quoted.
    param(
        [string]$Value,
        [string]$Quote = ''
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

    $singleQuotes = "'" + [char]0x2018 + [char]0x2019 + [char]0x201A + [char]0x201B
    $doubleQuotes = '"' + [char]0x201C + [char]0x201D + [char]0x201E
    if ([string]::IsNullOrEmpty($Quote) -and $Value -notmatch ('[\s{}();,|&<>`$@#' + $singleQuotes + $doubleQuotes + ']')) {
        return $Value
    }

    if (-not [string]::IsNullOrEmpty($Quote) -and $doubleQuotes.Contains($Quote)) {
        return '"' + [regex]::Replace($Value, '[`$' + $doubleQuotes + ']', '`$0') + '"'
    }

    "'" + [regex]::Replace($Value, '[' + $singleQuotes + ']', '$0$0') + "'"
}

function Get-ShredCurrentToken {
    # The word under the cursor comes from the parser: an unterminated quote is one element
    # that runs to the cursor, so a quoted path with a space stays whole. PowerShell replaces
    # such an element up to the end of the line, so the text typed after the cursor from the
    # first whitespace on is returned as Tail.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.StartOffset -lt $CursorPosition -and $element.Extent.EndOffset -ge $CursorPosition) {
            $cut = $CursorPosition - $element.Extent.StartOffset
            $tail = ''
            $rest = $element.Extent.Text.Substring($cut)
            $space = [regex]::Match($rest, '\s')
            if ($space.Success) {
                $tokens = $null
                $parseErrors = $null
                [void][System.Management.Automation.Language.Parser]::ParseInput($element.Extent.Text, [ref]$tokens, [ref]$parseErrors)
                if (@($parseErrors | Where-Object { $_.ErrorId -eq 'TerminatorExpectedAtEndOfString' }).Count -gt 0) {
                    $tail = $rest.Substring($space.Index)
                }
            }

            return [pscustomobject]@{ Word = $element.Extent.Text.Substring(0, $cut); Tail = $tail; WholeWord = $element.Extent.Text }
        }
    }

    [pscustomobject]@{ Word = ''; Tail = ''; WholeWord = '' }
}

function Test-ShredLocalDirectory {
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

function Get-ShredPathCompletions {
    # InputPath is the word (or attached value) cut at the cursor; WholeWord is all of it, which
    # the engine replaces.
    param(
        [string]$InputPath,
        [string]$WholeWord,
        [switch]$Attached
    )

    $cleanInput = Remove-ShredOuterQuotes -Value $InputPath
    $typedQuote = ''
    if ($InputPath -match ('^[''"' + [char]0x2018 + [char]0x2019 + [char]0x201A + [char]0x201B + [char]0x201C + [char]0x201D + [char]0x201E + ']')) {
        $typedQuote = $Matches[0]
    }

    # A UNC path in any spelling (\\host, //host, /\host\share), a bare host included, gets the
    # whole typed word back before Split-Path sees it (Split-Path turns //host into \), so
    # neither this completer nor PowerShell's own file completion reaches the share.
    if ($cleanInput -match '^[\\/]{2}') {
        return New-ShredCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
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

    # The directory part is kept as typed (.\, ./, ..\ and the separator style included).
    $typedDirectory = if ([string]::IsNullOrWhiteSpace($cleanInput)) { '' } else { $cleanInput.Substring(0, $cleanInput.Length - $leaf.Length) }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-ShredLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($WholeWord)) {
            return @()
        }

        return New-ShredCompletionResult -CompletionText $WholeWord -ListItemText $WholeWord -ResultType 'ParameterValue' -ToolTip 'Only local folders are listed.'
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -Force -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name
        if ($typedDirectory -eq '' -and -not $Attached -and $pathText -match '^[-\u2013-\u2015]') {
            # A whole word starting with a dash is read as a parameter: lead it with .\ as
            # PowerShell's own file completion does.
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-ShredQuotedValue -Value $pathText -Quote $typedQuote
        if ($item.PSIsContainer) {
            New-ShredCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-ShredCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-ShredCommandState {
    # Settled state from the elements that end before the cursor word: the option still waiting
    # for its separate value, and whether a committed '--' ended option parsing. A '--' that is
    # the pending option's value is that value, not the terminator.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $separateValueOptions = @('-n', '--iterations', '-s', '--size', '--random-source')
    $pendingOption = $null
    $terminated = $false
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($null -ne $pendingOption) {
            $pendingOption = $null
        } elseif ($terminated) {
            continue
        } elseif ($text -ceq '--') {
            $terminated = $true
        } elseif ($text -cin $separateValueOptions) {
            $pendingOption = $text
        }
    }

    [pscustomobject]@{ PendingOption = $pendingOption; Terminated = $terminated }
}

function Get-ShredOptionValueCompletions {
    param(
        [string]$CurrentWord,
        [string]$WholeWord,
        [string]$WordToComplete,
        [pscustomobject]$State
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    if ($State.Terminated) {
        return @()
    } elseif ($null -ne $State.PendingOption) {
        # A required value takes the next word even when it starts with a dash.
        $option = $State.PendingOption
    } elseif ($CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-n'] = @(
        @{ Text = '3'; Tip = 'Number of passes (N); 3 is the default.' }
    )
    $table['--iterations'] = $table['-n']
    $table['--random-source'] = 'path'
    $table['-s'] = @(
        @{ Text = '1K'; Tip = 'SIZE to shred (suffixes K, M, G): 1 KiB.' }
        @{ Text = '1M'; Tip = 'SIZE to shred (suffixes K, M, G): 1 MiB.' }
        @{ Text = '1G'; Tip = 'SIZE to shred (suffixes K, M, G): 1 GiB.' }
    )
    $table['--size'] = $table['-s']
    # --remove[=HOW] takes its optional mode only attached, so only '--remove=' reaches it; a
    # separate word after --remove is a FILE.
    $table['--remove'] = @(
        @{ Text = 'unlink'; Tip = 'Just unlink.' }
        @{ Text = 'wipe'; Tip = 'Obfuscate the name before unlinking.' }
        @{ Text = 'wipesync'; Tip = 'Sync each obfuscated byte to disk.' }
    )
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-ShredPathCompletions -InputPath $prefix -WholeWord $WholeWord.Substring($attached.Length) -Attached:($attached -ne '')) {
                New-ShredCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType $result.ResultType -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    $results = @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                New-ShredCompletionResult -CompletionText ($attached + $entry.Text) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )

    # A recognized value slot owns the word even when no example matches: the typed value
    # (the whole span PowerShell replaces) is kept instead of falling through to file names.
    # PowerShell hands over that span unquoted, so an attached value is quoted again in the
    # quote the user typed and stays one argument.
    if ($results.Count -eq 0 -and $WordToComplete) {
        $echo = $WordToComplete
        if ($attached) {
            if (-not $WordToComplete.StartsWith($attached, [System.StringComparison]::Ordinal)) {
                return @()
            }

            $typedQuote = if ($prefix -match ('^[''"' + [char]0x2018 + [char]0x2019 + [char]0x201A + [char]0x201B + [char]0x201C + [char]0x201D + [char]0x201E + ']')) { $Matches[0] } else { '' }
            $echo = $attached + (ConvertTo-ShredQuotedValue -Value $WordToComplete.Substring($attached.Length) -Quote $typedQuote)
        }

        return @(New-ShredCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip @($values)[0].Tip)
    }

    $results
}

function Get-ShredOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'ShredCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for shred.'
}

function Complete-Shred {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $token = Get-ShredCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $currentWord = $token.Word

    # Inside an unterminated quote the words after the cursor belong to the same argument, and
    # PowerShell replaces through the end of the line: any candidate would either drop that text
    # or move it outside the closed quote as another operand, so completion is declined.
    if ($token.Tail) {
        return @()
    }

    $state = Get-ShredCommandState -CommandAst $commandAst -CursorPosition $cursorPosition
    $results = @(Get-ShredOptionValueCompletions -CurrentWord $currentWord -WholeWord $token.WholeWord -WordToComplete $wordToComplete -State $state)
    if ($results.Count -gt 0) {
        return $results
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    # After a committed '--' every word is a FILE operand, never an option; the word after a
    # value option is that option's value.
    if (-not $state.Terminated -and $null -eq $state.PendingOption -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-ShredCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-ShredCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-ShredOptionDescription -Option $option)
                }
            }
        )
    }

    @(Get-ShredPathCompletions -InputPath $currentWord -WholeWord $token.WholeWord)
}

Register-ArgumentCompleter -Native -CommandName 'shred', 'shred.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Shred -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
