# tail tab completion for PowerShell
# Static option completion for tail.exe and tail.

Set-StrictMode -Version 2.0

function Invoke-TailHelp {
    # Runs '<tail> --help' with stdin closed, one deadline for the output and the exit, and a
    # fixed-size output buffer, so a write past the cap faults the copy instead of growing
    # memory. A tool that hangs, floods or fails yields $null and the static fallback.
    param([string]$Path)

    $timeoutMs = 3000
    $text = $null
    $started = $false
    $errorCountBefore = $Error.Count
    $process = [System.Diagnostics.Process]::new()
    $bytes = [byte[]]::new(256KB)
    $buffer = [System.IO.MemoryStream]::new($bytes, $true)
    try {
        $process.StartInfo = [System.Diagnostics.ProcessStartInfo]::new($Path)
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardInput = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        [void]$process.StartInfo.ArgumentList.Add('--help')

        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        $started = $process.Start()
        $process.StandardInput.Close()
        $copy = $process.StandardOutput.BaseStream.CopyToAsync($buffer)
        [void]$process.StandardError.BaseStream.CopyToAsync([System.IO.Stream]::Null)
        if ($copy.Wait($timeoutMs) -and
            $process.WaitForExit([int][math]::Max(0, $timeoutMs - $clock.ElapsedMilliseconds))) {
            $text = [System.Text.Encoding]::UTF8.GetString($bytes, 0, [int]$buffer.Position)
        }
    } catch {
        $text = $null
    } finally {
        if ($started) {
            try {
                if (-not $process.HasExited) {
                    $process.Kill($true)
                }
            } catch {
                $text = $null
            }
        }

        $process.Dispose()
        $buffer.Dispose()
        # A help run that fails, hangs or floods is a fallback, not a fault to leave in $Error.
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }
    }

    if ($null -eq $text) {
        return $null
    }

    $text -replace '\e\[[0-9;?]*[ -/]*[@-~]', ''
}

function Get-TailCompletionOptions {
    # A parsed help list is kept for the session; the static fallback only until its retry time,
    # so a slow first launch or a tool installed later is asked again.
    $cache = Get-Variable -Name 'TailCompletionOptions' -Scope Script -ErrorAction Ignore
    $retryAt = Get-Variable -Name 'TailCompletionRetryAt' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and
        ($null -eq $retryAt -or $null -eq $retryAt.Value -or [datetime]::UtcNow -lt $retryAt.Value)) {
        return $cache.Value
    }

    $fallbackOptions = @('-c', '--bytes', '-f', '--follow', '-n', '--lines', '--pid', '-q', '--quiet', '--silent', '-s', '--sleep-interval', '--max-unchanged-stats', '--use-polling', '-v', '--verbose', '-z', '--zero-terminated', '--retry', '-F', '--debug', '-h', '--help', '-V', '--version')
    # Only the first resolved application is asked, so one help run bounds the whole lookup.
    $commandCandidates = @(Get-Command -Name 'tail.exe', 'tail' -CommandType Application -ErrorAction Ignore | Select-Object -First 1)
    foreach ($command in $commandCandidates) {
        $helpOutput = Invoke-TailHelp -Path $command.Source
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
            Set-Variable -Name 'TailCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'TailCompletionDescriptions' -Value $descriptions -Scope Script
            Set-Variable -Name 'TailCompletionRetryAt' -Value $null -Scope Script
            return (Get-Variable -Name 'TailCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'TailCompletionOptions' -Value $fallbackOptions -Scope Script
    Set-Variable -Name 'TailCompletionRetryAt' -Value ([datetime]::UtcNow.AddSeconds(60)) -Scope Script
    return (Get-Variable -Name 'TailCompletionOptions' -Scope Script).Value
}


function New-TailCompletionResult {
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

function ConvertFrom-TailTypedWord {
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

function ConvertTo-TailQuotedValue {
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

function Get-TailCurrentToken {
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

function Test-TailLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a
    # UNC path in any slash spelling, a mapped network drive, an unknown drive or a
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

function Get-TailPathCompletions {
    param([string]$InputPath)

    $cleanInput = ConvertFrom-TailTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    if ([string]::IsNullOrEmpty($cleanInput)) {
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
    if (-not (Test-TailLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        return New-TailCompletionResult -CompletionText $InputPath -ListItemText $InputPath -ResultType 'ParameterValue' -ToolTip $InputPath
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    # Keep the directory part exactly as typed ('.\', './', '..\', 'C:\x\'), so only the leaf is completed.
    $typedPrefix = if ([string]::IsNullOrEmpty($cleanInput)) {
        ''
    } elseif ($cleanInput.EndsWith($leaf, [System.StringComparison]::Ordinal)) {
        $cleanInput.Substring(0, $cleanInput.Length - $leaf.Length)
    } else {
        $null
    }

    $items = @(Get-ChildItem -LiteralPath $parent -Force -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = if ($typedPrefix -eq '' -and $item.Name -match '^[-\u2013-\u2015]') {
            # PowerShell reads a word starting with a dash as a parameter name; '.\' keeps it a path.
            '.' + [System.IO.Path]::DirectorySeparatorChar + $item.Name
        } elseif ($null -ne $typedPrefix) {
            $typedPrefix + $item.Name
        } else {
            Join-Path -Path $parent -ChildPath $item.Name
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-TailQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-TailCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-TailCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-TailSettledState {
    # Reads only the elements that end before the cursor, by literal value: whether a
    # committed -- has ended option parsing, and which option is still waiting for its value.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $terminated = $false
    $pendingOption = $null
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $value = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($pendingOption) {
            # A separate value is the option's argument even when it reads '--'.
            $pendingOption = $null
            continue
        }

        if ($value -ceq '--') {
            $terminated = $true
            break
        }

        if ($value -cin @('-c', '--bytes', '-n', '--lines', '--max-unchanged-stats', '--pid', '-s', '--sleep-interval')) {
            $pendingOption = $value
        }
    }

    [pscustomobject]@{
        Terminated    = $terminated
        PendingOption = $pendingOption
    }
}

function Get-TailOptionValueCompletions {
    param(
        [string]$PendingOption,
        [string]$CurrentWord,
        [string]$RawWord
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    if ($CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    } elseif (-not $CurrentWord.StartsWith('-')) {
        $option = $PendingOption
    }

    # --follow's value is optional and taken only attached (--follow=name, -f=name); a separate word is a FILE operand
    if ([string]::IsNullOrEmpty($attached) -and ($option -ceq '-f' -or $option -ceq '--follow')) {
        return @()
    }

    # <num> is menu text only: accepting it inserts an editable example count. Once a digit is
    # typed the examples step aside, so the typed number is echoed instead of replaced.
    $counts = @(
        @{ Text = '10'; List = '<num>'; Tip = 'Last NUM units (example; edit the number).'; Example = $true }
        @{ Text = '+10'; List = '+<num>'; Tip = 'Starting at unit NUM (example; edit the number).'; Example = $true }
    )
    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-c'] = $counts
    $table['--bytes'] = $counts
    $table['-n'] = $counts
    $table['--lines'] = $counts
    $table['-f'] = @(
        @{ Text = 'name'; Tip = 'Follow by file name.' }
        @{ Text = 'descriptor'; Tip = 'Follow by file descriptor.' }
    )
    $table['--follow'] = @(
        @{ Text = 'name'; Tip = 'Follow by file name.' }
        @{ Text = 'descriptor'; Tip = 'Follow by file descriptor.' }
    )
    $table['--max-unchanged-stats'] = @(
        @{ Text = '5'; List = '<number>'; Tip = 'Numeric value (example, the default; edit the number).'; Example = $true }
    )
    $table['--pid'] = { foreach ($process in (Get-Process | Sort-Object -Property Id)) { @{ Text = [string]$process.Id; Tip = $process.ProcessName } } }
    $table['-s'] = @(
        @{ Text = '1'; Tip = '1 second.' }
        @{ Text = '5'; Tip = '5 seconds.' }
    )
    $table['--sleep-interval'] = @(
        @{ Text = '1'; Tip = '1 second.' }
        @{ Text = '5'; Tip = '5 seconds.' }
    )
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-TailPathCompletions -InputPath $prefix) {
                New-TailCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    $results = @(
        foreach ($entry in $values) {
            if ($entry.ContainsKey('Example') -and $prefix -match '\d') {
                continue
            }

            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $listText = if ($entry.ContainsKey('List')) { $entry.List } else { $entry.Text }
                New-TailCompletionResult -CompletionText ($attached + $entry.Text) -ListItemText $listText -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
    if ($results.Count -gt 0 -or [string]::IsNullOrEmpty($RawWord)) {
        return $results
    }

    # The slot is owned by the option: echo the word as typed so PowerShell's filename
    # fallback cannot offer a file in its place.
    @(New-TailCompletionResult -CompletionText $RawWord -ListItemText $RawWord -ResultType 'ParameterValue' -ToolTip "Value for $option.")
}

function Get-TailOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'TailCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for tail.'
}

function Complete-Tail {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-TailCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition

    $state = Get-TailSettledState -CommandAst $commandAst -CursorPosition $cursorPosition
    if ($state.Terminated) {
        return Get-TailPathCompletions -InputPath $currentWord
    }

    $rawWord = ''
    foreach ($element in $commandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $element.Extent.EndOffset) {
            $rawWord = $element.Extent.Text
            break
        }
    }

    $optionValues = @(Get-TailOptionValueCompletions -PendingOption $state.PendingOption -CurrentWord $currentWord -RawWord $rawWord)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-TailCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-TailCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-TailOptionDescription -Option $option)
                }
            }
        )
    }

    Get-TailPathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'tail', 'tail.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tail -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
