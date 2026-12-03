# truncate tab completion for PowerShell
# Static option completion for truncate.exe and truncate.

Set-StrictMode -Version 2.0

function Invoke-TruncateHelp {
    # Standard output of '<Path> --help', or $null. Stdin is closed, one 3-second deadline covers
    # both the end of the output and the exit, and output goes into a fixed 256 KB buffer, so a
    # write past the cap faults the copy instead of growing memory. A child that fails, hangs,
    # floods or exits non-zero yields $null and is killed with its process tree; standard error
    # is discarded, so diagnostics never reach the parser.
    param([string]$Path)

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
        if ($copy.Wait(3000) -and
            $process.WaitForExit([int][math]::Max(0, 3000 - $clock.ElapsedMilliseconds)) -and
            $process.ExitCode -eq 0) {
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
        # A tool that fails, hangs or floods means the static fallback, not a fault to leave
        # in $Error.
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }
    }

    $text
}

function Get-TruncateCompletionOptions {
    $cache = Get-Variable -Name 'TruncateCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-c', '--no-create', '-o', '--io-blocks', '-r', '--reference', '-s', '--size', '--help', '--version')
    # Only the first application found is asked for help, so one deadline bounds the cold Tab.
    $command = @('truncate.exe', 'truncate' | ForEach-Object { Get-Command -Name $_ -CommandType Application -ErrorAction Ignore }) | Select-Object -First 1
    $helpOutput = if ($null -ne $command) { Invoke-TruncateHelp -Path $command.Source }
    if (-not [string]::IsNullOrWhiteSpace($helpOutput)) {
        $helpOutput = $helpOutput -replace '\e\[[0-9;?]*[ -/]*[@-~]', ''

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
            Set-Variable -Name 'TruncateCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'TruncateCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'TruncateCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'TruncateCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'TruncateCompletionOptions' -Scope Script).Value
}

function New-TruncateCompletionResult {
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

function ConvertFrom-TruncateTypedWord {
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

function ConvertTo-TruncateQuotedValue {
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

function Get-TruncateCurrentToken {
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

function Get-TruncatePathCompletions {
    param([string]$InputPath)

    $cleanInput = ConvertFrom-TruncateTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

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

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    # Candidates keep the directory text exactly as typed (a typed .\ or ./ included).
    $separatorIndex = $cleanInput.LastIndexOfAny([char[]]'\/')
    $typedDirectory = if ($separatorIndex -ge 0) {
        $cleanInput.Substring(0, $separatorIndex + 1)
    } elseif ($cleanInput -match '^[A-Za-z]:') {
        $cleanInput.Substring(0, 2)
    } else {
        ''
    }

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name
        # A bare word starting with a dash parses as a parameter, so it gets PowerShell's .\ prefix.
        if ($pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-TruncateQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-TruncateCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-TruncateCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-TruncateWordState {
    # Reads the elements that end before the active word: a separate -r/-s (or long form)
    # leaves its value pending, and a '--' that is not such a value ends option parsing. A
    # quoted or escaped element counts by the argument truncate receives. Text right of the
    # cursor is never read.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $valueOptions = @('-r', '--reference', '-s', '--size')
    $pendingOption = $null
    $optionsEnded = $false
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        if ($null -ne $pendingOption) {
            $pendingOption = $null
        } elseif ($optionsEnded) {
            continue
        } elseif ($text -ceq '--') {
            $optionsEnded = $true
        } elseif ($text -cin $valueOptions) {
            $pendingOption = $text
        }
    }

    [pscustomobject]@{
        PendingOption = $pendingOption
        OptionsEnded  = $optionsEnded
    }
}

function Get-TruncateOptionValueCompletions {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [AllowNull()][string]$PendingOption,
        [string]$CurrentWord
    )

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-r'] = 'path'
    $table['--reference'] = 'path'
    # SIZE grammar from the help: optional modifier prefix, integer, optional unit (K/M/G/T/P/E/Z/Y
    # are powers of 1024, KB/MB/GB/... powers of 1000). '<' and '>' are PowerShell operators, so
    # those two forms are emitted quoted. The plain form inserts an editable example; '<size>'
    # is only its list text.
    $sizes = @(
        @{ Text = '1'; List = '<size>'; Tip = 'Set the size to SIZE bytes (or I/O blocks with --io-blocks).' }
        @{ Text = '+1M'; Tip = "'+' extend by SIZE." }
        @{ Text = '-1M'; Tip = "'-' reduce by SIZE." }
        @{ Text = '<1M'; Quoted = "'<1M'"; Tip = "'<' at most SIZE." }
        @{ Text = '>1M'; Quoted = "'>1M'"; Tip = "'>' at least SIZE." }
        @{ Text = '/1M'; Tip = "'/' round down to a multiple of SIZE." }
        @{ Text = '%1M'; Tip = "'%' round up to a multiple of SIZE." }
        @{ Text = '1K'; Tip = 'K = 1024 bytes (kibibytes).' }
        @{ Text = '1M'; Tip = 'M = 1024*1024 bytes (mebibytes).' }
        @{ Text = '1G'; Tip = 'G = 1024*1024*1024 bytes (gibibytes).' }
        @{ Text = '1KB'; Tip = 'KB = 1000 bytes (kilobytes).' }
        @{ Text = '1MB'; Tip = 'MB = 1000*1000 bytes (megabytes).' }
        @{ Text = '1GB'; Tip = 'GB = 1000*1000*1000 bytes (gigabytes).' }
    )
    $table['-s'] = $sizes
    $table['--size'] = $sizes

    # A pending option comes from the words before the cursor, so mid-line editing keeps the
    # value slot and a leading '-' (the reduce-by form) stays in the SIZE slot instead of the
    # option catalog.
    $option = $PendingOption
    $prefix = $CurrentWord
    $attached = ''
    if ([string]::IsNullOrEmpty($option) -and $CurrentWord -match '^(?<option>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    }

    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-TruncatePathCompletions -InputPath $prefix) {
                New-TruncateCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    # A quoted or half-quoted value is matched on its bare text and re-quoted the same way.
    $quote = ''
    if ($prefix.Length -gt 0 -and ($prefix[0] -eq '"' -or $prefix[0] -eq "'")) {
        $quote = [string]$prefix[0]
        $prefix = $prefix.Substring(1)
        if ($prefix.EndsWith($quote)) {
            $prefix = $prefix.Substring(0, $prefix.Length - 1)
        }
    }

    $results = @(
        foreach ($entry in $spec) {
            if (-not $entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                continue
            }

            $completion = if ($entry.ContainsKey('Quoted')) {
                $entry.Quoted
            } elseif ($quote) {
                $quote + $entry.Text + $quote
            } else {
                $entry.Text
            }

            $listText = if ($entry.ContainsKey('List')) { $entry.List } else { $entry.Text }
            New-TruncateCompletionResult -CompletionText ($attached + $completion) -ListItemText $listText -ResultType 'ParameterValue' -ToolTip $entry.Tip
        }
    )
    if ($results.Count -gt 0) {
        return $results
    }

    # The SIZE slot is owned even when no sample matches (1f, 12345): the whole typed word is
    # kept, so PowerShell's filename fallback cannot offer a file in its place.
    foreach ($element in $CommandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $element.Extent.EndOffset) {
            return @(New-TruncateCompletionResult -CompletionText $element.Extent.Text -ResultType 'ParameterValue' -ToolTip 'SIZE: an integer with an optional modifier prefix and unit.')
        }
    }

    @()
}

function Get-TruncateOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'TruncateCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for truncate.'
}

function Complete-Truncate {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor and unescapes quotes.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-TruncateCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition

    $wordState = Get-TruncateWordState -CommandAst $commandAst -CursorPosition $cursorPosition

    # After '--' every word is a FILE operand, a dash-leading one too.
    if ($wordState.OptionsEnded) {
        if ([string]::IsNullOrEmpty($currentWord)) {
            return @()
        }

        return Get-TruncatePathCompletions -InputPath $currentWord
    }

    $optionValues = @(Get-TruncateOptionValueCompletions -CommandAst $commandAst -CursorPosition $cursorPosition -PendingOption $wordState.PendingOption -CurrentWord $currentWord)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-TruncateCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-TruncateCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-TruncateOptionDescription -Option $option)
                }
            }
        )
    }

    Get-TruncatePathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'truncate', 'truncate.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Truncate -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
