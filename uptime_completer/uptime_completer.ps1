# uptime tab completion for PowerShell
# Static option completion for uptime.exe and uptime.

Set-StrictMode -Version 2.0

function Invoke-UptimeHelpCapture {
    # Runs '<Path> --help' with stdin closed. One deadline covers both the end of the output
    # (a descendant holding the pipe open counts) and the exit; output goes into a fixed-size
    # buffer, so a write past the cap faults the copy instead of growing memory. Returns the
    # text, or $null when the tool fails, hangs or floods (its process tree is then killed).
    param(
        [string]$Path,
        [int]$TimeoutMs = 3000,
        [int]$MaximumBytes = 256KB
    )

    $text = $null
    $started = $false
    $errorCountBefore = $Error.Count
    $process = [System.Diagnostics.Process]::new()
    $bytes = [byte[]]::new($MaximumBytes)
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
        if ($copy.Wait($TimeoutMs) -and
            $process.WaitForExit([int][math]::Max(0, $TimeoutMs - $clock.ElapsedMilliseconds))) {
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
        # A tool that fails, hangs or floods is a fallback, not a fault to leave in $Error.
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }
    }

    $text
}

function Get-UptimeCompletionOptions {
    # A failed help capture caches the fallback only until UptimeCompletionRetryAt, so a tool
    # that hung once is asked again a minute later instead of never.
    $cache = Get-Variable -Name 'UptimeCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        $retryAt = Get-Variable -Name 'UptimeCompletionRetryAt' -Scope Script -ErrorAction Ignore
        if ($null -eq $retryAt -or $null -eq $retryAt.Value -or [datetime]::UtcNow -lt $retryAt.Value) {
            return $cache.Value
        }
    }

    Set-Variable -Name 'UptimeCompletionRetryAt' -Value $null -Scope Script
    $fallbackOptions = @('-p', '--pretty', '-s', '--since', '-h', '--help', '-V', '--version')
    $commandCandidates = @('uptime.exe', 'uptime')
    foreach ($candidate in $commandCandidates) {
        $command = Get-Command -Name $candidate -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if ($null -eq $command) {
            continue
        }

        # Only the first tool found is asked, once. A capture that failed, hung, flooded,
        # printed nothing or listed no option is a failure: the fallback holds for one
        # minute, then help is asked again.
        $helpOutput = [string](Invoke-UptimeHelpCapture -Path $command.Path)
        $helpOutput = $helpOutput -replace '\e\[[0-9;?]*[ -/]*[@-~]', ''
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
            Set-Variable -Name 'UptimeCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'UptimeCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'UptimeCompletionOptions' -Scope Script).Value
        }

        Set-Variable -Name 'UptimeCompletionRetryAt' -Value ([datetime]::UtcNow.AddSeconds(60)) -Scope Script
        break
    }

    Set-Variable -Name 'UptimeCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'UptimeCompletionOptions' -Scope Script).Value
}

function New-UptimeCompletionResult {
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

function ConvertFrom-UptimeTypedWord {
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

function ConvertTo-UptimeQuotedValue {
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

function Get-UptimeCurrentToken {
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

function Get-UptimePathCompletions {
    param([string]$InputPath)

    $cleanInput = ConvertFrom-UptimeTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # The typed directory part (.\, ./, sub\, C:) is kept verbatim in every candidate.
    $dirText = if ($cleanInput -match '^(.*[\\/]|[A-Za-z]:)') { $Matches[1] } else { '' }
    $leaf = $cleanInput.Substring($dirText.Length)
    $parent = if ($dirText) { $dirText } else { '.' }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        # A bare name starting with a dash would parse as a parameter: lead it with .\ as
        # PowerShell's own file completion does.
        $pathText = if (-not $dirText -and $item.Name -match '^[-\u2013-\u2015]') {
            '.' + [System.IO.Path]::DirectorySeparatorChar + $item.Name
        } else {
            $dirText + $item.Name
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-UptimeQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-UptimeCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-UptimeCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-UptimeOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'UptimeCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for uptime.'
}

function Complete-Uptime {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-UptimeCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    # A settled '--' (an element ending before the cursor, read by literal value so a quoted
    # '--' counts) ends option parsing: a later dash-leading word is a file name.
    $terminated = $false
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $cursorPosition) {
            break
        }

        $value = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($value -ceq '--') {
            $terminated = $true
            break
        }
    }

    if (-not $terminated -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-UptimeCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-UptimeCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-UptimeOptionDescription -Option $option)
                }
            }
        )
    }

    Get-UptimePathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'uptime', 'uptime.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Uptime -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
