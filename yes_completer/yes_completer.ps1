# yes tab completion for PowerShell
# Static option completion for yes.exe and yes.

Set-StrictMode -Version 2.0

function Get-YesHelpText {
    # yes prints its operands forever, so a build that took --help as text to repeat would
    # never exit, and closing stdin does not stop it. The probe keeps at most 64 KB of output
    # under one 3-second deadline and kills the process when either runs out; output that
    # hit the bound is not help, so '' is returned and the static options apply.
    param([string]$CommandPath)

    $limit = 65536
    $deadline = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $CommandPath
        [void]$startInfo.ArgumentList.Add('--help')
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8

        $process = [System.Diagnostics.Process]::Start($startInfo)
        try {
            $process.StandardInput.Close()
            # Standard error is discarded as it arrives, never accumulated.
            [void]$process.StandardError.BaseStream.CopyToAsync([System.IO.Stream]::Null)
            $buffer = [char[]]::new(4096)
            $output = [System.Text.StringBuilder]::new()
            $complete = $false
            while ($output.Length -lt $limit) {
                $remaining = 3000 - $deadline.ElapsedMilliseconds
                $read = $process.StandardOutput.ReadAsync($buffer, 0, $buffer.Length)
                if ($remaining -le 0 -or -not $read.Wait([int][Math]::Max($remaining, 0))) {
                    break
                }

                if ($read.Result -eq 0) {
                    $complete = $true
                    break
                }

                [void]$output.Append($buffer, 0, $read.Result)
            }

            $remaining = 3000 - $deadline.ElapsedMilliseconds
            if (-not $complete -or $remaining -le 0 -or -not $process.WaitForExit([int]$remaining)) {
                try { $process.Kill($true) } catch { Write-Debug -Message $_.Exception.Message }
                return ''
            }

            return $output.ToString()
        } finally {
            $process.Dispose()
        }
    } catch {
        Write-Debug -Message "yes --help probe failed: $($_.Exception.Message)"
    }

    ''
}

function Get-YesCompletionOptions {
    $cache = Get-Variable -Name 'YesCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('--help', '--version')
    # One resolved application, probed once: 'yes' and 'yes.exe' name the same file on
    # Windows, and a second probe after a failed one would double the Tab-time deadline.
    $command = Get-Command -Name 'yes' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    $helpOutput = ''
    if ($null -ne $command) {
        $helpOutput = (Get-YesHelpText -CommandPath $command.Source) -replace '\e\[[0-9;?]*[ -/]*[@-~]', ''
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
        Set-Variable -Name 'YesCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
        Set-Variable -Name 'YesCompletionDescriptions' -Value $descriptions -Scope Script
        return (Get-Variable -Name 'YesCompletionOptions' -Scope Script).Value
    }

    Set-Variable -Name 'YesCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'YesCompletionOptions' -Scope Script).Value
}

function New-YesCompletionResult {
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

function Get-YesWordState {
    # Words come from the parsed command elements, so whitespace inside an open quote
    # ('yes "abc ') stays in the active word. The active word is the element holding the
    # cursor, cut at the cursor. Settled elements are read by their decoded value, so a
    # committed -- ends option parsing whether or not it was quoted.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $currentWord = ''
    $atTokenStart = $false
    $terminated = $false
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -ge $CursorPosition) {
            $atTokenStart = $extent.StartOffset -eq $CursorPosition
            break
        }

        if ($extent.EndOffset -ge $CursorPosition) {
            $currentWord = $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
            break
        }

        $value = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $extent.Text }
        if ($value -ceq '--') {
            $terminated = $true
        }
    }

    [pscustomobject]@{
        CurrentWord  = $currentWord
        AtTokenStart = $atTokenStart
        Terminated   = $terminated
    }
}

function Get-YesValueCompletions {
    param([string]$WordToComplete)

    # 'yes [STRING]...' repeats literal text ([default: y]), never a file. The <string>
    # placeholder is menu text only: accepting it inserts an empty quoted string to edit, and
    # it appears only in an empty slot, where it cannot replace the user's text.
    $values = @(
        @{ Text = 'y'; Tip = 'Repeat y (the default when no STRING is given).' }
        @{ Text = 'n'; Tip = 'Repeat n, to answer no to every prompt.' }
    )

    @(
        if ([string]::IsNullOrEmpty($WordToComplete)) {
            New-YesCompletionResult -CompletionText "''" -ListItemText '<string>' -ResultType 'ParameterValue' -ToolTip 'Text to print repeatedly; default y.'
        }

        foreach ($value in $values) {
            if ($value.Text.StartsWith($WordToComplete, [System.StringComparison]::Ordinal)) {
                New-YesCompletionResult -CompletionText $value.Text -ListItemText $value.Text -ResultType 'ParameterValue' -ToolTip $value.Tip
            }
        }
    )
}

function Get-YesOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'YesCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for yes.'
}

function Complete-Yes {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $state = Get-YesWordState -CommandAst $commandAst -CursorPosition $cursorPosition
    $currentWord = $state.CurrentWord

    if ([string]::IsNullOrEmpty($currentWord)) {
        # An empty word with a token starting right at the cursor ('yes |--help') is not a free
        # slot; inserting a value there would corrupt that token.
        if ($state.AtTokenStart) {
            return @()
        }

        return Get-YesValueCompletions -WordToComplete ''
    }

    # After a committed -- a dash-leading word is text to repeat, not an option.
    if (-not $state.Terminated -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-YesCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-YesCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-YesOptionDescription -Option $option)
                }
            }
        )
    }

    Get-YesValueCompletions -WordToComplete $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'yes', 'yes.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Yes -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
