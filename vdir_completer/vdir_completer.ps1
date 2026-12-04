# vdir tab completion for PowerShell
# Static option completion for vdir.exe and vdir.

Set-StrictMode -Version 2.0

function Invoke-VdirHelpCapture {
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

function Get-VdirCompletionOptions {
    # A failed help capture caches the fallback only until VdirCompletionRetryAt, so a tool
    # that hung once is asked again a minute later instead of never.
    $cache = Get-Variable -Name 'VdirCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        $retryAt = Get-Variable -Name 'VdirCompletionRetryAt' -Scope Script -ErrorAction Ignore
        if ($null -eq $retryAt -or $null -eq $retryAt.Value -or [datetime]::UtcNow -lt $retryAt.Value) {
            return $cache.Value
        }
    }

    Set-Variable -Name 'VdirCompletionRetryAt' -Value $null -Scope Script
    $fallbackOptions = @('-a', '--all', '-A', '--almost-all', '--author', '-b', '--escape', '-B', '--ignore-backups', '-c', '-C', '--color', '-d', '--directory', '-f', '-F', '--classify', '--file-type', '--format', '-g', '-G', '-h', '--human-readable', '-i', '--inode', '-l', '-m', '-n', '-N', '--literal', '-o', '-p', '-q', '--hide-control-chars', '-Q', '--quote-name', '-r', '--reverse', '-R', '--recursive', '-s', '--size', '-S', '--sort=size', '-t', '--sort=time', '-u', '--sort=access', '-U', '--sort=none', '-X', '--sort=extension', '-1', '--format=single-column', '--help', '--version')
    $commandCandidates = @('vdir.exe', 'vdir')
    foreach ($candidate in $commandCandidates) {
        # A native executable only: a vdir.cmd or vdir.bat is an Application to PowerShell too.
        $command = Get-Command -Name $candidate -CommandType Application -ErrorAction Ignore |
            Where-Object { $_.Extension -eq '.exe' -or -not $_.Extension } |
            Select-Object -First 1
        if ($null -eq $command) {
            continue
        }

        # Only the first tool found is asked, once. A capture that failed, hung, flooded,
        # printed nothing or listed no option is a failure: the fallback holds for one
        # minute, then help is asked again.
        $helpOutput = [string](Invoke-VdirHelpCapture -Path $command.Path)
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
            Set-Variable -Name 'VdirCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'VdirCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'VdirCompletionOptions' -Scope Script).Value
        }

        Set-Variable -Name 'VdirCompletionRetryAt' -Value ([datetime]::UtcNow.AddSeconds(60)) -Scope Script
        break
    }

    Set-Variable -Name 'VdirCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'VdirCompletionOptions' -Scope Script).Value
}

function New-VdirCompletionResult {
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

function Get-VdirTypedQuote {
    # The quote style the user opened the word with ('' when bare). PowerShell reads the
    # typographic quotes U+2018-U+201B as ' and U+201C-U+201E as ".
    param([string]$Value)

    if ($Value -match '^[''\u2018-\u201B]') {
        return "'"
    }

    if ($Value -match '^["\u201C-\u201E]') {
        return '"'
    }

    ''
}

function ConvertFrom-VdirTypedWord {
    # The value of a typed word. For a quoted word the tokenizer drops the quotes and undoes
    # that style's escapes (doubled quotes of every kind, backticks), even while it is unterminated.
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value) -or -not (Get-VdirTypedQuote -Value $Value)) {
        return [string]$Value
    }

    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$errors)
    if ($tokens.Count -gt 0 -and $tokens[0] -is [System.Management.Automation.Language.StringToken]) {
        return $tokens[0].Value
    }

    $Value.Substring(1)
}

function ConvertTo-VdirQuotedValue {
    param(
        [string]$Value,
        [string]$Quote = ''
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $Value
    }

    # Keep the quote style the user typed; a bare value that needs quoting gets single quotes.
    if (-not $Quote) {
        if ($Value -notmatch '[\s{}();,|&<>''"`$@#\u2018-\u201E]|^[-\u2013-\u2015]') {
            return $Value
        }

        $Quote = "'"
    }

    if ($Quote -eq "'") {
        return "'" + ($Value -replace '([''\u2018-\u201B])', '$1$1') + "'"
    }

    '"' + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + '"'
}

function Get-VdirElementValue {
    # The argument a settled element passes to vdir: the decoded value of a quoted or
    # escaped constant, otherwise the element text as typed.
    param([System.Management.Automation.Language.Ast]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Element.Value
    }

    $Element.Extent.Text
}

function Get-VdirCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [switch]$WholeWord
    )

    # The parser's element under the cursor, cut at the cursor (-WholeWord: all of it, the text
    # PowerShell replaces); an unterminated quote is one element running to the cursor. The
    # parser splits '@//host/share' into '@' and '//host/share', while PowerShell replaces both.
    $previous = $null
    foreach ($element in $CommandAst.CommandElements) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            if ($WholeWord) {
                if ($null -ne $previous -and $previous.Extent.Text -eq '@' -and $previous.Extent.EndOffset -eq $extent.StartOffset -and $extent.Text -match '^[\\/]') {
                    return '@' + $extent.Text
                }

                return $extent.Text
            }

            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }

        $previous = $element
    }

    ''
}

function Test-VdirLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a
    # UNC path in either spelling (\\ or //), a mapped network drive, an unknown drive or a
    # non-FileSystem provider is ruled out before any provider call could reach it. The root
    # comes from GetPathRoot, so a local path on Linux or macOS ('/home/me') passes too.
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

function Get-VdirPathCompletions {
    # InputPath is the word up to the cursor; EchoText is the whole word, the text PowerShell
    # replaces, so an echo never drops what follows the cursor.
    param(
        [string]$InputPath,
        [string]$EchoText
    )

    $cleanInput = ConvertFrom-VdirTypedWord -Value $InputPath
    $quote = Get-VdirTypedQuote -Value $InputPath

    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
    } elseif ($cleanInput -match '[\\/]+$' -or $cleanInput -match '^[A-Za-z]:$') {
        # A trailing separator, or a bare drive ('C:', that drive's current directory), names
        # the directory to list; Split-Path would throw on a bare drive.
        $parent = $cleanInput
        $leaf = ''
    } else {
        $parent = Split-Path -Path $cleanInput -Parent
        if ([string]::IsNullOrWhiteSpace($parent)) {
            $parent = '.'
        }

        $leaf = Split-Path -Path $cleanInput -Leaf
    }

    # Only a local file system directory is looked up. Anything else (a typed UNC path in
    # either spelling included) echoes the typed word, so PowerShell's own file completion
    # does not retry the same location.
    if ($cleanInput -match '^[\\/]{2}' -or -not (Test-VdirLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        return New-VdirCompletionResult -CompletionText $EchoText -ListItemText $EchoText -ResultType 'ParameterValue' -ToolTip $EchoText
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    # Keep the typed directory text exactly (.\ ./ ..\ C: and its separators).
    $typedDirectory = if ($cleanInput -match '^.*[\\/]') { $Matches[0] } elseif ($cleanInput -match '^[A-Za-z]:') { $Matches[0] } else { '' }

    foreach ($item in $items) {
        $pathText = $typedDirectory + $item.Name
        # A bare word starting with a dash parses as a parameter, so a dash-leading name gets the .\ prefix.
        if (-not $typedDirectory -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-VdirQuotedValue -Value $pathText -Quote $quote
        if ($item.PSIsContainer) {
            New-VdirCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-VdirCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-VdirOptionValueCompletions {
    param(
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [string]$CurrentWord,
        [int]$CursorPosition
    )

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    # Only a long option takes an attached '=' value; vdir reads '-w=80' as the width '=80'.
    if ($CurrentWord -match '^(?<option>--[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    } elseif (-not $CurrentWord.StartsWith('-')) {
        # The predecessor is the last element that ends before the active word; words right
        # of the cursor (`--sort si|ze tail`) never shift it.
        foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
            if ($element.Extent.EndOffset -ge $CursorPosition) {
                break
            }

            $option = Get-VdirElementValue -Element $element
        }

        # --color[=WHEN] and --hyperlink[=WHEN] take their value only in the attached form.
        if ($option -cin @('--color', '--hyperlink')) {
            return @()
        }
    }

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['--block-size'] = @(
        @{ Text = 'K'; Tip = 'Scale sizes by K.' }
        @{ Text = 'M'; Tip = 'Scale sizes by M.' }
        @{ Text = 'G'; Tip = 'Scale sizes by G.' }
        @{ Text = 'KB'; Tip = 'Scale sizes by KB.' }
        @{ Text = 'MB'; Tip = 'Scale sizes by MB.' }
        @{ Text = 'GB'; Tip = 'Scale sizes by GB.' }
    )
    $table['--color'] = @(
        @{ Text = 'always'; Tip = 'Always.' }
        @{ Text = 'auto'; Tip = 'Only on a terminal.' }
        @{ Text = 'never'; Tip = 'Never.' }
    )
    $table['--hyperlink'] = @(
        @{ Text = 'always'; Tip = 'Always.' }
        @{ Text = 'auto'; Tip = 'Only on a terminal.' }
        @{ Text = 'never'; Tip = 'Never.' }
    )
    $table['--format'] = @(
        @{ Text = 'across'; Tip = 'Entries across, like -x.' }
        @{ Text = 'commas'; Tip = 'Comma separated, like -m.' }
        @{ Text = 'horizontal'; Tip = 'Entries across, like -x.' }
        @{ Text = 'long'; Tip = 'Long listing, like -l.' }
        @{ Text = 'single-column'; Tip = 'One entry per line, like -1.' }
        @{ Text = 'verbose'; Tip = 'Long listing, like -l.' }
        @{ Text = 'vertical'; Tip = 'Entries down columns, like -C.' }
    )
    # <pattern> and <cols> are menu text only; accepting them inserts an empty quoted pattern
    # or a typical column count to edit.
    $pattern = @(
        @{ Text = "''"; List = '<pattern>'; Tip = 'Shell pattern.' }
    )
    $table['--hide'] = $pattern
    $table['-I'] = $pattern
    $table['--ignore'] = $pattern
    $table['--indicator-style'] = @(
        @{ Text = 'none'; Tip = 'No indicator.' }
        @{ Text = 'slash'; Tip = 'Slash after directories, like -p.' }
        @{ Text = 'file-type'; Tip = 'Indicator for each file type.' }
        @{ Text = 'classify'; Tip = 'Indicator for each entry, like -F.' }
    )
    $table['--quoting-style'] = @(
        @{ Text = 'literal'; Tip = 'literal quoting.' }
        @{ Text = 'locale'; Tip = 'locale quoting.' }
        @{ Text = 'shell'; Tip = 'shell quoting.' }
        @{ Text = 'shell-always'; Tip = 'shell-always quoting.' }
        @{ Text = 'shell-escape'; Tip = 'shell-escape quoting.' }
        @{ Text = 'shell-escape-always'; Tip = 'shell-escape-always quoting.' }
        @{ Text = 'c'; Tip = 'c quoting.' }
        @{ Text = 'escape'; Tip = 'escape quoting.' }
    )
    $table['--sort'] = @(
        @{ Text = 'none'; Tip = 'Directory order, like -U.' }
        @{ Text = 'size'; Tip = 'By size, like -S.' }
        @{ Text = 'time'; Tip = 'By time, like -t.' }
        @{ Text = 'version'; Tip = 'By version, like -v.' }
        @{ Text = 'extension'; Tip = 'By extension, like -X.' }
        @{ Text = 'width'; Tip = 'By width.' }
    )
    $table['--time'] = @(
        @{ Text = 'atime'; Tip = 'Access time.' }
        @{ Text = 'access'; Tip = 'Access time.' }
        @{ Text = 'use'; Tip = 'Access time.' }
        @{ Text = 'ctime'; Tip = 'Change time.' }
        @{ Text = 'status'; Tip = 'Change time.' }
        @{ Text = 'birth'; Tip = 'Creation time.' }
        @{ Text = 'creation'; Tip = 'Creation time.' }
    )
    $table['--time-style'] = @(
        @{ Text = 'full-iso'; Tip = 'Full ISO 8601.' }
        @{ Text = 'long-iso'; Tip = 'Long ISO 8601.' }
        @{ Text = 'iso'; Tip = 'Short ISO 8601.' }
        @{ Text = 'locale'; Tip = 'Locale format.' }
    )
    $tabSize = @(
        @{ Text = '8'; List = '<cols>'; Tip = 'Column count.' }
    )
    $table['-T'] = $tabSize
    $table['--tabsize'] = $tabSize
    $width = @(
        @{ Text = '80'; List = '<cols>'; Tip = 'Column count.' }
    )
    $table['-w'] = $width
    $table['--width'] = $width
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $listText = if ($entry.ContainsKey('List')) { $entry.List } else { $entry.Text }
                New-VdirCompletionResult -CompletionText ($attached + $entry.Text) -ListItemText $listText -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-VdirOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'VdirCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for vdir.'
}

function Complete-Vdir {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete closes an open quote and spans past the cursor.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-VdirCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $wholeWord = Get-VdirCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition -WholeWord

    # A settled '--' ends option parsing unless it is the separate value of an option that
    # takes one (`--hide --`). After it every word is a FILE: no option names, no values.
    $separateValueOptions = @('--block-size', '--format', '--hide', '-I', '--ignore', '--indicator-style', '--quoting-style', '--sort', '--time', '--time-style', '-T', '--tabsize', '-w', '--width')
    $terminated = $false
    $pendingValue = $false
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $cursorPosition) {
            break
        }

        # Read by the value vdir receives, so a quoted or escaped '--' counts like a bare one.
        $text = Get-VdirElementValue -Element $element
        if ($pendingValue) {
            $pendingValue = $false
        } elseif ($text -ceq '--') {
            $terminated = $true
            break
        } elseif ($text -cin $separateValueOptions) {
            $pendingValue = $true
        }
    }

    if ($terminated) {
        if ([string]::IsNullOrEmpty($currentWord)) {
            return @()
        }

        return @(Get-VdirPathCompletions -InputPath $currentWord -EchoText $wholeWord)
    }

    $optionValues = @(Get-VdirOptionValueCompletions -commandAst $commandAst -CurrentWord $currentWord -CursorPosition $cursorPosition)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-VdirCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-VdirCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-VdirOptionDescription -Option $option)
                }
            }
        )
    }

    Get-VdirPathCompletions -InputPath $currentWord -EchoText $wholeWord
}

Register-ArgumentCompleter -Native -CommandName 'vdir', 'vdir.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Vdir -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
