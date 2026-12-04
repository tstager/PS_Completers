# touch tab completion for PowerShell
# Static option completion for touch.exe and touch.

Set-StrictMode -Version 2.0

function Invoke-TouchHelp {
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

function Get-TouchCompletionOptions {
    $cache = Get-Variable -Name 'TouchCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-a', '-t', '-d', '--date', '-f', '-m', '-c', '--no-create', '-h', '--no-dereference', '-r', '--reference', '--time', '-V', '--version', '--help')
    # Only the first application found is asked for help, so one deadline bounds the cold Tab.
    $command = @('touch.exe', 'touch' | ForEach-Object { Get-Command -Name $_ -CommandType Application -ErrorAction Ignore }) | Select-Object -First 1
    $helpOutput = if ($null -ne $command) { Invoke-TouchHelp -Path $command.Source }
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
            Set-Variable -Name 'TouchCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'TouchCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'TouchCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'TouchCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'TouchCompletionOptions' -Scope Script).Value
}


function New-TouchCompletionResult {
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

function Get-TouchTypedQuote {
    # The quote character the user opened the word with, typographic ones included ('' when bare).
    param([string]$Value)

    if ($Value -match '^[''"\u2018-\u201E]') {
        return $Value.Substring(0, 1)
    }

    ''
}

function Remove-TouchOuterQuotes {
    # The argument value of a typed word. The parser drops the quotes and undoes that quote
    # style's escapes (every doubled single-quote character, backticks); an open quote is closed first.
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return ''
    }

    $quote = Get-TouchTypedQuote -Value $Value
    foreach ($text in @($Value, ($Value + $quote))) {
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput('touch ' + $text, [ref]$null, [ref]$parseErrors)
        $command = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
        if (@($parseErrors).Count -gt 0 -or $null -eq $command -or $command.CommandElements.Count -ne 2) {
            continue
        }

        $element = $command.CommandElements[1]
        if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $element -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
            return $element.Value
        }

        return $element.Extent.Text
    }

    $Value.Substring($quote.Length)
}

function ConvertTo-TouchQuotedValue {
    # Renders a value as one PowerShell argument: bare when safe and no quote was typed,
    # otherwise in the typed quote character (single by default). Whitespace and argument-mode
    # metacharacters (including the typographic quotes) end or split a bare word, a
    # leading '@' or '#' would start a splat or a comment, and a leading dash a parameter.
    param(
        [string]$Value,
        [string]$Quote
    )

    if ([string]::IsNullOrEmpty($Value)) {
        return $Value
    }

    if (-not $Quote) {
        if ($Value -notmatch '[\s{}();,|&<>''"`$\u2018-\u201E]' -and $Value -notmatch '^[@#\-\u2013-\u2015]') {
            return $Value
        }

        $Quote = "'"
    }

    if ($Quote -match '^[''\u2018-\u201B]$') {
        return $Quote + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $Quote
    }

    $Quote + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $Quote
}

function Get-TouchCurrentToken {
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

function Get-TouchPathCompletions {
    param([string]$InputPath)

    $cleanInput = Remove-TouchOuterQuotes -Value $InputPath
    $quote = Get-TouchTypedQuote -Value $InputPath

    # The typed directory part (separators and any .\ prefix exactly as typed) is kept verbatim.
    $directory = ''
    if ($cleanInput -match '^(?<dir>.*[\\/:])') {
        $directory = $Matches['dir']
    }

    $parent = if ($directory) { $directory } else { '.' }
    $leaf = $cleanInput.Substring($directory.Length)

    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    foreach ($item in $items) {
        $pathText = $directory + $item.Name
        if (-not $directory -and $pathText -match '^[-\u2013-\u2015]') {
            # A bare dash-leading word parses as a parameter; anchor it to the current directory.
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-TouchQuotedValue -Value $pathText -Quote $quote
        if ($item.PSIsContainer) {
            New-TouchCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-TouchCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-TouchWordState {
    # Reads the elements that end before the active word: a separate value-taking option leaves
    # its value pending, and a '--' that is not such a value ends option parsing. A quoted or
    # escaped element counts by the argument touch receives. Text right of the cursor is never
    # read.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $valueOptions = @('-d', '--date', '-r', '--reference', '-t', '--time')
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

function Get-TouchOptionValueCompletions {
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

    if ([string]::IsNullOrEmpty($option)) {
        return @()
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['-d'] = @(
        @{ Text = 'now'; Tip = 'Current time.' }
        @{ Text = 'today'; Tip = 'Start of today.' }
        @{ Text = 'yesterday'; Tip = 'Same time yesterday.' }
        @{ Text = 'tomorrow'; Tip = 'Same time tomorrow.' }
    )
    $table['--date'] = @(
        @{ Text = 'now'; Tip = 'Current time.' }
        @{ Text = 'today'; Tip = 'Start of today.' }
        @{ Text = 'yesterday'; Tip = 'Same time yesterday.' }
        @{ Text = 'tomorrow'; Tip = 'Same time tomorrow.' }
    )
    $table['-r'] = 'path'
    $table['--reference'] = 'path'
    $table['-t'] = 'stamp'
    $table['--time'] = @(
        @{ Text = 'access'; Tip = 'Change the access time.' }
        @{ Text = 'atime'; Tip = 'Change the access time.' }
        @{ Text = 'use'; Tip = 'Change the access time.' }
        @{ Text = 'modify'; Tip = 'Change the modification time.' }
        @{ Text = 'mtime'; Tip = 'Change the modification time.' }
    )
    if (-not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-TouchPathCompletions -InputPath $prefix) {
                New-TouchCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType 'ProviderItem' -ToolTip $result.ToolTip
            }
        )
    }

    # The slot belongs to the option from here on: a miss keeps the whole typed word, so
    # PowerShell's filename fallback cannot offer a file in its place.
    $typedEcho = $null
    foreach ($element in $commandAst.CommandElements) {
        if ($element.Extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $element.Extent.EndOffset) {
            $typedEcho = New-TouchCompletionResult -CompletionText $element.Extent.Text -ResultType 'ParameterValue' -ToolTip ('Value for ' + $option + '.')
        }
    }

    if ($spec -is [string] -and $spec -eq 'stamp') {
        # An empty slot gets the current time as an editable example; '<stamp>' is only the
        # list text.
        if ([string]::IsNullOrEmpty($prefix)) {
            return @(New-TouchCompletionResult -CompletionText ($attached + [datetime]::Now.ToString('yyyyMMddHHmm')) -ListItemText '<stamp>' -ResultType 'ParameterValue' -ToolTip '[[CC]YY]MMDDhhmm[.ss] timestamp, for example the current time.')
        }

        return @($typedEcho)
    }

    # A quoted prefix ('mod) is matched by its value and completed in the quote that was typed.
    $quote = Get-TouchTypedQuote -Value $prefix
    $typedValue = Remove-TouchOuterQuotes -Value $prefix
    $results = @(
        foreach ($entry in @($spec)) {
            if ($entry.Text.StartsWith($typedValue, [System.StringComparison]::Ordinal)) {
                New-TouchCompletionResult -CompletionText ($attached + (ConvertTo-TouchQuotedValue -Value $entry.Text -Quote $quote)) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
    if ($results.Count -gt 0) {
        return $results
    }

    @($typedEcho)
}

function Get-TouchOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'TouchCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for touch.'
}

function Complete-Touch {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete closes an open quote and spans past the cursor.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-TouchCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $wordState = Get-TouchWordState -CommandAst $commandAst -CursorPosition $cursorPosition

    # After '--' every word is a FILE operand, a dash-leading one too.
    if ($wordState.OptionsEnded) {
        if ([string]::IsNullOrEmpty($currentWord)) {
            return @()
        }

        return Get-TouchPathCompletions -InputPath $currentWord
    }

    $optionValues = @(Get-TouchOptionValueCompletions -commandAst $commandAst -CurrentWord $currentWord -CursorPosition $cursorPosition -PendingOption $wordState.PendingOption)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-TouchCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-TouchCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-TouchOptionDescription -Option $option)
                }
            }
        )
    }

    Get-TouchPathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'touch', 'touch.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Touch -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
