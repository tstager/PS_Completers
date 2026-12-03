# tac tab completion for PowerShell
# Static option completion for tac.exe and tac.

Set-StrictMode -Version 2.0

function Invoke-TacHelp {
    # Runs '<tac> --help' with stdin closed, one deadline for the output and the exit, and a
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

function Get-TacCompletionOptions {
    # A parsed help list is kept for the session; the static fallback only until its retry time,
    # so a slow first launch or a tool installed later is asked again.
    $cache = Get-Variable -Name 'TacCompletionOptions' -Scope Script -ErrorAction Ignore
    $retryAt = Get-Variable -Name 'TacCompletionRetryAt' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and
        ($null -eq $retryAt -or $null -eq $retryAt.Value -or [datetime]::UtcNow -lt $retryAt.Value)) {
        return $cache.Value
    }

    $fallbackOptions = @('-b', '--before', '-r', '--regex', '-s', '--separator', '--help', '--version')
    # Only the first resolved application is asked, so one help run bounds the whole lookup.
    $commandCandidates = @(Get-Command -Name 'tac.exe', 'tac' -CommandType Application -ErrorAction Ignore | Select-Object -First 1)
    foreach ($command in $commandCandidates) {
        $helpOutput = Invoke-TacHelp -Path $command.Source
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
            Set-Variable -Name 'TacCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'TacCompletionDescriptions' -Value $descriptions -Scope Script
            Set-Variable -Name 'TacCompletionRetryAt' -Value $null -Scope Script
            return (Get-Variable -Name 'TacCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'TacCompletionOptions' -Value $fallbackOptions -Scope Script
    Set-Variable -Name 'TacCompletionRetryAt' -Value ([datetime]::UtcNow.AddSeconds(60)) -Scope Script
    return (Get-Variable -Name 'TacCompletionOptions' -Scope Script).Value
}

function New-TacCompletionResult {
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

function Get-TacQuoteKind {
    param([string]$Text)

    # PowerShell treats the typographic quotes as quote characters too.
    if ($Text -match '^[''\u2018-\u201B]') {
        return "'"
    }

    if ($Text -match '^["\u201C-\u201E]') {
        return '"'
    }

    ''
}

function ConvertTo-TacQuotedValue {
    param(
        [string]$Value,
        [string]$QuoteChar
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

    if ($QuoteChar -eq '"') {
        return '"' + ($Value -replace '([`$"\u201C-\u201E])', '`$1') + '"'
    }

    if ($QuoteChar -eq "'" -or $Value -match '[\s{}();,|&<>''"`$\u2018-\u201E]' -or $Value -match '^[@#\-\u2013-\u2015]') {
        return "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Value) + "'"
    }

    $Value
}

function Get-TacCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [string]$Fallback
    )

    foreach ($element in $CommandAst.CommandElements) {
        if ($CursorPosition -le $element.Extent.StartOffset -or $CursorPosition -gt $element.Extent.EndOffset) {
            continue
        }

        $text = $element.Extent.Text.Substring(0, $CursorPosition - $element.Extent.StartOffset)
        $quote = Get-TacQuoteKind -Text $text
        if ([string]::IsNullOrEmpty($quote)) {
            return $text
        }

        if ($CursorPosition -eq $element.Extent.EndOffset) {
            if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                return $quote + $element.Value
            }
            if ($element -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
                return $quote + ($element.Value -replace '`(.)', '$1')
            }
        }

        $body = $text.Substring(1)
        if ($quote -eq "'") {
            return $quote + ($body -replace '[''\u2018-\u201B]{2}', "'")
        }

        return $quote + ($body -replace '`(.)', '$1')
    }

    $Fallback
}

function Test-TacLocalDirectory {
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

function Get-TacPathCompletions {
    param([string]$InputPath)

    $quoteChar = Get-TacQuoteKind -Text $InputPath
    $cleanInput = if ([string]::IsNullOrEmpty($quoteChar)) { $InputPath } else { $InputPath.Substring(1) }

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
    if (-not (Test-TacLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        return New-TacCompletionResult -CompletionText $InputPath -ListItemText $InputPath -ResultType 'ParameterValue' -ToolTip $InputPath
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction SilentlyContinue)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    # Keep the directory part exactly as typed (.\, ./, ..\ and the separator style).
    $typedDir = if ($cleanInput -match '^(?<dir>.*[\\/])') { $Matches['dir'] } else { '' }

    foreach ($item in $items) {
        $pathText = if ($typedDir) {
            $typedDir + $item.Name
        } elseif ($parent -eq '.') {
            # A bare leading dash would be parsed as a parameter; anchor it like PowerShell does.
            if ($item.Name -match '^[-\u2013-\u2015]') {
                '.' + [System.IO.Path]::DirectorySeparatorChar + $item.Name
            } else {
                $item.Name
            }
        } else {
            Join-Path -Path $parent -ChildPath $item.Name
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-TacQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-TacCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-TacCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-TacSettledState {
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
            # The separator is the option's argument even when it reads '--'.
            $pendingOption = $null
            continue
        }

        if ($value -ceq '--') {
            $terminated = $true
            break
        }

        if ($value -cin @('-s', '--separator')) {
            $pendingOption = $value
        }
    }

    [pscustomobject]@{
        Terminated    = $terminated
        PendingOption = $pendingOption
    }
}

function Get-TacOptionValueCompletions {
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

    # The separator is free text: <string> is menu text only, and accepting it inserts an
    # editable example.
    $separator = @(
        @{ Text = "','"; List = '<string>'; Tip = 'Record separator.' }
    )
    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-s'] = $separator
    $table['--separator'] = $separator
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-TacPathCompletions -InputPath $prefix) {
                New-TacCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    $results = @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                New-TacCompletionResult -CompletionText ($attached + $entry.Text) -ListItemText $entry.List -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
    if ($results.Count -gt 0 -or [string]::IsNullOrEmpty($CurrentWord)) {
        return $results
    }

    # The slot is owned by the option: echo the word as typed so PowerShell's filename
    # fallback cannot offer a file in its place.
    @(New-TacCompletionResult -CompletionText $RawWord -ListItemText $RawWord -ResultType 'ParameterValue' -ToolTip 'Record separator.')
}

function Get-TacOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'TacCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for tac.'
}

function Complete-Tac {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-TacCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition -Fallback $wordToComplete

    $state = Get-TacSettledState -CommandAst $commandAst -CursorPosition $cursorPosition
    if ($state.Terminated) {
        return Get-TacPathCompletions -InputPath $currentWord
    }

    $rawWord = ''
    foreach ($element in $commandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $element.Extent.EndOffset) {
            $rawWord = $element.Extent.Text
            break
        }
    }

    $optionValues = @(Get-TacOptionValueCompletions -PendingOption $state.PendingOption -CurrentWord $currentWord -RawWord $rawWord)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-TacCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-TacCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-TacOptionDescription -Option $option)
                }
            }
        )
    }

    Get-TacPathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'tac', 'tac.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tac -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
