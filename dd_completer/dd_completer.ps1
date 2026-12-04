# dd tab completion for PowerShell
# Static option completion for dd.exe and dd.

Set-StrictMode -Version 2.0

function Get-DdCompletionOptions {
    $cache = Get-Variable -Name 'DdCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('--help', '--version')
    $commandCandidates = @('dd.exe', 'dd')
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
            Set-Variable -Name 'DdCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'DdCompletionDescriptions' -Value $descriptions -Scope Script
            return (Get-Variable -Name 'DdCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'DdCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'DdCompletionOptions' -Scope Script).Value
}

function New-DdCompletionResult {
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

function ConvertFrom-DdTypedWord {
    # The value of a typed word. A word holding a quote (ASCII or typographic) or a backtick is
    # read by the PowerShell tokenizer as one command argument, which drops the quotes and undoes
    # the escapes (if='sp'a reads as if=spa, `\\host\share as \\host\share). $null when the word
    # is not a single argument token ('sp a'.tx), so nothing is offered rather than replacing text
    # the value lost.
    param([string]$Value)

    if ($Value -notmatch '[''"\u2018-\u201E`]') {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput('x ' + $Value, [ref]$tokens, [ref]$parseErrors)
    if ($tokens.Count -ne 3 -or $tokens[1] -isnot [System.Management.Automation.Language.StringToken]) {
        return $null
    }

    $tokens[1].Value
}

function ConvertTo-DdQuotedValue {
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

function Get-DdCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The parser keeps an unterminated quoted word (if='sp a) as one element running to the cursor.
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Get-DdCurrentTokenTail {
    # The part of the word under the cursor that lies right of it. PowerShell replaces the whole
    # word with a completion, so an echo that leaves the line unchanged ends with this text.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring($CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Test-DdLocalDirectory {
    # True only for a FileSystem location on a local drive. The path is resolved as text, so a
    # UNC path in either spelling (\\ or //), a mapped network drive, an unknown drive or a
    # non-FileSystem provider is ruled out before any provider call could reach it.
    param([string]$Path)

    # Two leading separators make a UNC path on Windows only; elsewhere //usr is the path /usr.
    if ($IsWindows -and $Path -match '^[\\/]{2}') {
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

    if ($provider.Name -ne 'FileSystem' -or ($IsWindows -and $resolved -match '^[\\/]{2}')) {
        return $false
    }

    $root = [System.IO.Path]::GetPathRoot($resolved)
    if ([string]::IsNullOrEmpty($root)) {
        return $false
    }

    [System.IO.DriveInfo]::new($root).DriveType -ne [System.IO.DriveType]::Network
}

function Get-DdPathCompletions {
    # $InputPath is the typed word up to the cursor; $Attached is an option head it starts with
    # (if=), which the caller puts back in front of each candidate. $Tail is the part of the word
    # right of the cursor, kept in the echo of a nonlocal word.
    param(
        [string]$InputPath,
        [string]$Attached = '',
        [string]$Tail = ''
    )

    $cleanInput = ConvertFrom-DdTypedWord -Value $InputPath
    if ($null -eq $cleanInput -or -not $cleanInput.StartsWith($Attached, [System.StringComparison]::Ordinal)) {
        return @()
    }

    $cleanInput = $cleanInput.Substring($Attached.Length)
    $typedValue = $InputPath.Substring($Attached.Length)
    $quoteChar = if ($typedValue -match '^[''"\u2018-\u201E]') { $typedValue.Substring(0, 1) } else { '' }

    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
    } elseif ($cleanInput -match '[\\/]+$' -or ($IsWindows -and $cleanInput -match '^[\\/]{2}')) {
        # A UNC word (\\host, //host/share/x) is its own parent: Split-Path reads //host as the
        # local root \.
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
    if (-not (Test-DdLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($typedValue)) {
            return @()
        }

        # PowerShell replaces the whole word, so the echo keeps the text right of the cursor.
        $echo = $typedValue + $Tail
        return New-DdCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip $echo
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = $items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name

    # Keep the directory part exactly as typed (.\, ./, ..\, C:\x\) in front of each name.
    $typedDir = if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        ''
    } elseif ($cleanInput.EndsWith($leaf, [System.StringComparison]::Ordinal)) {
        $cleanInput.Substring(0, $cleanInput.Length - $leaf.Length)
    } else {
        $null
    }

    foreach ($item in $items) {
        $pathText = if ($null -ne $typedDir) {
            # A bare word starting with a dash parses as a parameter, so a whole-word relative
            # name like -dash.txt gets the current-directory prefix, as PowerShell's own does.
            if (-not $typedDir -and -not $Attached -and $item.Name -match '^[-\u2013-\u2015]') {
                '.' + [System.IO.Path]::DirectorySeparatorChar + $item.Name
            } else {
                $typedDir + $item.Name
            }
        } elseif ($parent -eq '.') {
            $item.Name
        } else {
            Join-Path -Path $parent -ChildPath $item.Name
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $quotedPath = ConvertTo-DdQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-DdCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-DdCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-DdOptionValueCompletions {
    param(
        [string]$CurrentWord,
        [string]$WordToComplete,
        [string]$Tail
    )

    # dd reads only key=value operands: a value is completed only attached to its key.
    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    if ($CurrentWord -match '^(?<option>[A-Za-z]+)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    }

    # A metavariable such as <size> is only the menu label (Text) of an editable example (Insert),
    # so dd never receives the literal text 'bs=<size>'.
    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $table['if'] = 'path'
    $table['of'] = 'path'
    $table['bs'] = @(
        @{ Text = '<size>'; Insert = '512'; Tip = 'Size, suffixes K, M, G accepted; inserts the example 512.' }
        @{ Text = '1K'; Tip = '1 KiB.' }
        @{ Text = '1M'; Tip = '1 MiB.' }
        @{ Text = '1G'; Tip = '1 GiB.' }
    )
    $table['ibs'] = @(
        @{ Text = '<size>'; Insert = '512'; Tip = 'Size, suffixes K, M, G accepted; inserts the example 512.' }
        @{ Text = '1K'; Tip = '1 KiB.' }
        @{ Text = '1M'; Tip = '1 MiB.' }
        @{ Text = '1G'; Tip = '1 GiB.' }
    )
    $table['obs'] = @(
        @{ Text = '<size>'; Insert = '512'; Tip = 'Size, suffixes K, M, G accepted; inserts the example 512.' }
        @{ Text = '1K'; Tip = '1 KiB.' }
        @{ Text = '1M'; Tip = '1 MiB.' }
        @{ Text = '1G'; Tip = '1 GiB.' }
    )
    $table['cbs'] = @(
        @{ Text = '<size>'; Insert = '512'; Tip = 'Size, suffixes K, M, G accepted; inserts the example 512.' }
        @{ Text = '1K'; Tip = '1 KiB.' }
        @{ Text = '1M'; Tip = '1 MiB.' }
        @{ Text = '1G'; Tip = '1 GiB.' }
    )
    $table['count'] = @(
        @{ Text = '<blocks>'; Insert = '1'; Tip = 'Number of blocks; inserts the example 1.' }
    )
    $table['skip'] = @(
        @{ Text = '<blocks>'; Insert = '1'; Tip = 'Number of blocks; inserts the example 1.' }
    )
    $table['seek'] = @(
        @{ Text = '<blocks>'; Insert = '1'; Tip = 'Number of blocks; inserts the example 1.' }
    )
    $table['conv'] = @(
        @{ Text = 'ascii'; Tip = 'EBCDIC to ASCII.' }
        @{ Text = 'ebcdic'; Tip = 'ASCII to EBCDIC.' }
        @{ Text = 'ibm'; Tip = 'ASCII to alternate EBCDIC.' }
        @{ Text = 'block'; Tip = 'Pad newline-terminated records.' }
        @{ Text = 'unblock'; Tip = 'Replace trailing spaces with newline.' }
        @{ Text = 'lcase'; Tip = 'Upper to lower case.' }
        @{ Text = 'ucase'; Tip = 'Lower to upper case.' }
        @{ Text = 'sparse'; Tip = 'Seek instead of writing NUL blocks.' }
        @{ Text = 'swab'; Tip = 'Swap every pair of input bytes.' }
        @{ Text = 'sync'; Tip = 'Pad every input block with NULs.' }
        @{ Text = 'excl'; Tip = 'Fail if the output file exists.' }
        @{ Text = 'nocreat'; Tip = 'Do not create the output file.' }
        @{ Text = 'notrunc'; Tip = 'Do not truncate the output file.' }
        @{ Text = 'noerror'; Tip = 'Continue after read errors.' }
        @{ Text = 'fdatasync'; Tip = 'Sync output data before finishing.' }
        @{ Text = 'fsync'; Tip = 'Sync output data and metadata.' }
    )
    $table['iflag'] = @(
        @{ Text = 'append'; Tip = 'Append mode.' }
        @{ Text = 'direct'; Tip = 'Direct I/O.' }
        @{ Text = 'directory'; Tip = 'Fail unless a directory.' }
        @{ Text = 'dsync'; Tip = 'Synchronized data I/O.' }
        @{ Text = 'sync'; Tip = 'Synchronized I/O.' }
        @{ Text = 'fullblock'; Tip = 'Accumulate full input blocks.' }
        @{ Text = 'nonblock'; Tip = 'Non-blocking I/O.' }
        @{ Text = 'noatime'; Tip = 'Do not update access time.' }
        @{ Text = 'nocache'; Tip = 'Request to drop cache.' }
        @{ Text = 'noctty'; Tip = 'Do not assign a controlling terminal.' }
        @{ Text = 'nofollow'; Tip = 'Do not follow symlinks.' }
        @{ Text = 'binary'; Tip = 'Binary I/O.' }
        @{ Text = 'text'; Tip = 'Text I/O.' }
        @{ Text = 'count_bytes'; Tip = 'Treat count=N as a byte count.' }
        @{ Text = 'skip_bytes'; Tip = 'Treat skip=N as a byte count.' }
    )
    $table['oflag'] = @(
        @{ Text = 'append'; Tip = 'Append mode.' }
        @{ Text = 'direct'; Tip = 'Direct I/O.' }
        @{ Text = 'directory'; Tip = 'Fail unless a directory.' }
        @{ Text = 'dsync'; Tip = 'Synchronized data I/O.' }
        @{ Text = 'sync'; Tip = 'Synchronized I/O.' }
        @{ Text = 'nonblock'; Tip = 'Non-blocking I/O.' }
        @{ Text = 'noatime'; Tip = 'Do not update access time.' }
        @{ Text = 'nocache'; Tip = 'Request to drop cache.' }
        @{ Text = 'noctty'; Tip = 'Do not assign a controlling terminal.' }
        @{ Text = 'nofollow'; Tip = 'Do not follow symlinks.' }
        @{ Text = 'binary'; Tip = 'Binary I/O.' }
        @{ Text = 'text'; Tip = 'Text I/O.' }
        @{ Text = 'seek_bytes'; Tip = 'Treat seek=N as a byte count.' }
    )
    $table['status'] = @(
        @{ Text = 'none'; Tip = 'Suppress everything but errors.' }
        @{ Text = 'noxfer'; Tip = 'Suppress transfer statistics.' }
        @{ Text = 'progress'; Tip = 'Show periodic transfer statistics.' }
    )
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        if ($CurrentWord.StartsWith('-')) {
            return @()
        }
        $operands = @(
            @{ Text = 'if='; Tip = 'Input file.' }
            @{ Text = 'of='; Tip = 'Output file.' }
            @{ Text = 'bs='; Tip = 'Block size for both input and output.' }
            @{ Text = 'ibs='; Tip = 'Input block size.' }
            @{ Text = 'obs='; Tip = 'Output block size.' }
            @{ Text = 'cbs='; Tip = 'Conversion block size.' }
            @{ Text = 'count='; Tip = 'Copy only this many input blocks.' }
            @{ Text = 'skip='; Tip = 'Skip input blocks.' }
            @{ Text = 'seek='; Tip = 'Skip output blocks.' }
            @{ Text = 'conv='; Tip = 'Conversion flags.' }
            @{ Text = 'iflag='; Tip = 'Input flags.' }
            @{ Text = 'oflag='; Tip = 'Output flags.' }
            @{ Text = 'status='; Tip = 'Information level.' }
        )
        return @(
            foreach ($entry in $operands) {
                if ($entry.Text.StartsWith($CurrentWord, [System.StringComparison]::Ordinal)) {
                    New-DdCompletionResult -CompletionText $entry.Text -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
                }
            }
        )
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-DdPathCompletions -InputPath $CurrentWord -Attached $attached -Tail $Tail) {
                New-DdCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType $result.ResultType -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }

    # conv=, iflag= and oflag= take a comma separated symbol list: complete the
    # segment after the last comma. PowerShell parses 'conv=sync,no' as an array
    # literal whose replacement range is only the word after the comma, so emit
    # just the part of the full value that $WordToComplete covers.
    $listHead = ''
    $usedSymbols = @()
    $emitFrom = 0
    $lastComma = $prefix.LastIndexOf(',')
    if (@('conv', 'iflag', 'oflag') -ccontains $option -and $lastComma -ge 0) {
        $listHead = $prefix.Substring(0, $lastComma + 1)
        $prefix = $prefix.Substring($lastComma + 1)
        $usedSymbols = @($listHead.Split(','))
        if ($CurrentWord.EndsWith($WordToComplete, [System.StringComparison]::Ordinal)) {
            $emitFrom = $CurrentWord.Length - $WordToComplete.Length
        }
    }

    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal) -and -not ($usedSymbols -ccontains $entry.Text)) {
                $insert = if ($entry.ContainsKey('Insert')) { $entry.Insert } else { $entry.Text }
                New-DdCompletionResult -CompletionText ($attached + $listHead + $insert).Substring($emitFrom) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function Get-DdOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'DdCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for dd.'
}

function Complete-Dd {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-DdCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    $tail = Get-DdCurrentTokenTail -CommandAst $commandAst -CursorPosition $cursorPosition

    $optionValues = @(Get-DdOptionValueCompletions -CurrentWord $currentWord -WordToComplete $wordToComplete -Tail $tail)
    if ($optionValues.Count -gt 0) {
        return $optionValues
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-DdCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-DdCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-DdOptionDescription -Option $option)
                }
            }
        )
    }

    Get-DdPathCompletions -InputPath $currentWord -Tail $tail
}

Register-ArgumentCompleter -Native -CommandName 'dd', 'dd.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Dd -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
