# date tab completion for PowerShell
# Static option completion for date.exe and date.

Set-StrictMode -Version 2.0

function Get-DateCompletionOptions {
    $cache = Get-Variable -Name 'DateCompletionOptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $fallbackOptions = @('-d', '--date', '-f', '--file', '-I', '--iso-8601', '-R', '--rfc-email', '--rfc-3339', '--debug', '-r', '--reference', '-s', '--set', '-u', '--universal', '--utc', '--resolution', '-h', '--help', '-V', '--version')
    $commandCandidates = @('date.exe', 'date')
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
            # Only the option column at the head of a line holds real options.
            # date's help prints timezone offsets mid-line ('%:::z ... (e.g., -04,
            # +05:30)', 'Example: Mon, 14 Aug 2006 02:34:56 -0600'), which the
            # token regex alone would happily harvest as options.
            if ($line -notmatch '^\s*(?<run>-{1,2}[A-Za-z0-9][^\s,]*(?:,\s*-{1,2}[A-Za-z0-9][^\s,]*)*)') {
                continue
            }

            $optionRun = $Matches['run']
            foreach ($match in [regex]::Matches($optionRun, '(?<!\S)(--?[A-Za-z0-9][A-Za-z0-9-]*)(?=(\s|,|=|\[|$))')) {
                $rawOption = $match.Groups[1].Value
                $normalized = $rawOption.Trim()
                if ($normalized -match '^-\d') {
                    continue
                }

                if ($normalized -match '^-{1,2}[A-Za-z0-9][A-Za-z0-9-]*$') {
                    [void]$options.Add($normalized)
                    if (-not $descriptions.ContainsKey($normalized)) {
                        $description = ($line -replace '^\s*(?:-{1,2}[A-Za-z0-9][A-Za-z0-9-]*(?:[=\[<]\S*)?[,\s]+)+', '').Trim()
                        if ($description -and $description -ne $line.Trim()) {
                            $descriptions[$normalized] = $description
                        }
                    }
                }
            }
        }

        if ($options.Count -gt 0) {
            Set-Variable -Name 'DateCompletionOptions' -Value (@($options | Sort-Object)) -Scope Script
            Set-Variable -Name 'DateCompletionDescriptions' -Value $descriptions -Scope Script
            Set-Variable -Name 'DateCompletionHelpText' -Value $helpOutput -Scope Script
            return (Get-Variable -Name 'DateCompletionOptions' -Scope Script).Value
        }
    }

    Set-Variable -Name 'DateCompletionOptions' -Value $fallbackOptions -Scope Script
    return (Get-Variable -Name 'DateCompletionOptions' -Scope Script).Value
}


function New-DateCompletionResult {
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

function ConvertFrom-DateTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) or holding a
    # backtick is read by the PowerShell tokenizer, which drops the quotes and undoes the
    # escapes, so `\\host\share reads as the UNC path PowerShell passes on.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]|`') {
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

function ConvertTo-DateQuotedValue {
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

function Get-DateCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The parser keeps an unterminated quoted word (spaces, doubled quotes and
    # all) as one element running to the cursor.
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Get-DateCurrentTokenTail {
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

function Test-DateLocalDirectory {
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

function Get-DatePathCompletions {
    # $Tail is the part of the word right of the cursor, kept in the echo of a nonlocal word.
    param(
        [string]$InputPath,
        [bool]$WholeWord = $true,
        [string]$Tail = ''
    )

    $cleanInput = ConvertFrom-DateTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # The directory part is kept exactly as typed ('.\', './', '..\', 'sub/'), so a
    # candidate never deletes typed text. '.' and '..' list that directory.
    $separatorIndex = $cleanInput.LastIndexOfAny([char[]]@('\', '/'))
    if ($cleanInput -match '^\.{1,2}$') {
        $dirText = $cleanInput + [System.IO.Path]::DirectorySeparatorChar
        $leaf = ''
    } elseif ($separatorIndex -ge 0) {
        $dirText = $cleanInput.Substring(0, $separatorIndex + 1)
        $leaf = $cleanInput.Substring($separatorIndex + 1)
    } elseif ($cleanInput -match '^[A-Za-z]:') {
        $dirText = $cleanInput.Substring(0, 2)
        $leaf = $cleanInput.Substring(2)
    } else {
        $dirText = ''
        $leaf = $cleanInput
    }

    $parent = if ($dirText) { $dirText } else { '.' }
    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-DateLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        # PowerShell replaces the whole word, so the echo keeps the text right of the cursor.
        $echo = $InputPath + $Tail
        return New-DateCompletionResult -CompletionText $echo -ListItemText $echo -ResultType 'ParameterValue' -ToolTip $echo
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = @($items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name)

    foreach ($item in $items) {
        $pathText = $dirText + $item.Name
        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        # A whole word starting with a dash parses as a parameter, so a bare relative
        # name gets the current-directory prefix, as PowerShell's own file completion does.
        if ($WholeWord -and -not $dirText -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }

        $quotedPath = ConvertTo-DateQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-DateCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-DateCompletionResult -CompletionText $quotedPath -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-DateOptionValueTable {
    $cache = Get-Variable -Name 'DateOptionValueTable' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $dateValues = @(
        @{ Text = 'now'; Tip = 'Current time.' }
        @{ Text = 'today'; Tip = 'Start of today.' }
        @{ Text = 'yesterday'; Tip = 'Same time yesterday.' }
        @{ Text = 'tomorrow'; Tip = 'Same time tomorrow.' }
    )
    $isoValues = @(
        @{ Text = 'date'; Tip = 'Date only.' }
        @{ Text = 'hours'; Tip = 'Date and hours.' }
        @{ Text = 'minutes'; Tip = 'Date, hours and minutes.' }
        @{ Text = 'seconds'; Tip = 'Date and time to seconds.' }
        @{ Text = 'ns'; Tip = 'Date and time to nanoseconds.' }
    )
    $rfcValues = @(
        @{ Text = 'date'; Tip = 'Date only.' }
        @{ Text = 'seconds'; Tip = 'Date and time to seconds.' }
        @{ Text = 'ns'; Tip = 'Date and time to nanoseconds.' }
    )
    # A bare <string> reparses as a redirection, so it is only the menu label (Text) of an
    # editable example (Insert).
    $setValues = @(
        @{ Text = '<string>'; Insert = "'12:00'"; Tip = "Time to set; inserts the example '12:00'." }
    )

    $table = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    foreach ($name in @('-d', '--date')) { $table[$name] = $dateValues }
    foreach ($name in @('-f', '--file', '-r', '--reference')) { $table[$name] = 'path' }
    foreach ($name in @('-I', '--iso-8601')) { $table[$name] = $isoValues }
    $table['--rfc-3339'] = $rfcValues
    foreach ($name in @('-s', '--set')) { $table[$name] = $setValues }

    Set-Variable -Name 'DateOptionValueTable' -Value $table -Scope Script
    $table
}

function Get-DateCommandState {
    # Settled state from the elements strictly left of the active word: the predecessor,
    # and whether a '--' that is not a pending option's value has ended the options.
    # Each element is read by the value date receives: a constant string (either quote
    # style, backtick escapes) is decoded; anything that would need evaluating keeps its source text.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $table = Get-DateOptionValueTable
    $previous = $null
    $pendingValue = $false
    $endOfOptions = $false
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            break
        }

        $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $element.Extent.Text }
        $previous = $text
        if ($pendingValue) {
            $pendingValue = $false
        } elseif (-not $endOfOptions) {
            if ($text -eq '--') {
                $endOfOptions = $true
            } else {
                # -I / --iso-8601 take only an attached value, so they never own the next word.
                $pendingValue = $table.ContainsKey($text) -and $text -cne '-I' -and $text -cne '--iso-8601'
            }
        }
    }

    [pscustomobject]@{
        Previous     = $previous
        EndOfOptions = $endOfOptions
    }
}

function Get-DateOptionValueCompletions {
    param(
        [AllowNull()][string]$Previous,
        [string]$CurrentWord,
        [string]$Tail
    )

    # -I / --iso-8601 declare an OPTIONAL argument ('-I[FMT], --iso-8601[=FMT]').
    # GNU date only accepts such a value attached: 'date -I seconds' and
    # 'date --iso-8601 seconds' both fail with "invalid date 'seconds'", while
    # '-Iseconds' and '--iso-8601=seconds' work on both installed builds.
    $attachedOnly = @('-I', '--iso-8601')

    $option = $null
    $prefix = $CurrentWord
    $attached = ''
    # '=' separates an attached value only for long options; in '-I=s' it is part of the value.
    if ($CurrentWord -match '^(?<option>--[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option + '='
    } elseif ($CurrentWord -match '^(?<option>-I)(?<value>.*)$') {
        $option = $Matches['option']
        $prefix = $Matches['value']
        $attached = $option
    } elseif ($attachedOnly -contains $CurrentWord) {
        $option = $CurrentWord
        $prefix = ''
        $attached = $CurrentWord + '='
    } elseif (-not $CurrentWord.StartsWith('-')) {
        $option = $Previous
        if ($attachedOnly -contains $option) {
            return @()
        }
    }

    $table = Get-DateOptionValueTable
    if ([string]::IsNullOrEmpty($option) -or -not $table.ContainsKey($option)) {
        return @()
    }

    $spec = $table[$option]
    if ($spec -is [string] -and $spec -eq 'path') {
        return @(
            foreach ($result in Get-DatePathCompletions -InputPath $prefix -WholeWord (-not $attached) -Tail $Tail) {
                New-DateCompletionResult -CompletionText ($attached + $result.CompletionText) -ListItemText $result.ListItemText -ResultType $result.ResultType -ToolTip $result.ToolTip
            }
        )
    }

    $values = if ($spec -is [scriptblock]) { @(& $spec) } else { @($spec) }
    @(
        foreach ($entry in $values) {
            if ($entry.Text.StartsWith($prefix, [System.StringComparison]::Ordinal)) {
                $insert = if ($entry.ContainsKey('Insert')) { $entry.Insert } else { $entry.Text }
                New-DateCompletionResult -CompletionText ($attached + $insert) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
}

function ConvertFrom-DateFormatHelp {
    param([string]$HelpText)

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $specifiers = [System.Collections.Generic.List[object]]::new()
    foreach ($line in ([regex]::Split($HelpText, '\r?\n'))) {
        $specifier = $null
        $description = ''
        if ($line -match '^\s*\|\s*(?<spec>%\S+)\s*\|\s*(?<desc>[^|]*?)\s*\|') {
            # uutils prints the interpreted sequences as a markdown table.
            $specifier = $Matches['spec']
            $description = $Matches['desc']
        } elseif ($line -match '^\s+(?<spec>%\S+)\s{2,}(?<desc>\S.*?)\s*$') {
            # GNU prints '  %a   locale''s abbreviated weekday name (e.g., Sun)'.
            $specifier = $Matches['spec']
            $description = $Matches['desc']
        }

        if ($specifier -and $seen.Add($specifier)) {
            [void]$specifiers.Add(@{ Text = $specifier; Tip = $description })
        }
    }

    $specifiers.ToArray()
}

function Get-DateFormatSpecifierTable {
    $cache = Get-Variable -Name 'DateFormatSpecifiers' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    # Populating the option catalog also caches the raw help text this parses.
    [void](Get-DateCompletionOptions)
    $helpCache = Get-Variable -Name 'DateCompletionHelpText' -Scope Script -ErrorAction Ignore
    $specifiers = @()
    if ($null -ne $helpCache -and -not [string]::IsNullOrWhiteSpace($helpCache.Value)) {
        $specifiers = @(ConvertFrom-DateFormatHelp -HelpText $helpCache.Value)
    }

    if ($specifiers.Count -eq 0) {
        $specifiers = @(ConvertFrom-DateFormatHelp -HelpText @'
  %%    a literal %
  %a    locale's abbreviated weekday name
  %A    locale's full weekday name
  %b    locale's abbreviated month name
  %B    locale's full month name
  %c    locale's date and time
  %C    century; like %Y, except omit last two digits
  %d    day of month
  %D    date; same as %m/%d/%y
  %e    day of month, space padded; same as %_d
  %F    full date; same as %Y-%m-%d
  %g    last two digits of year of ISO week number (see %G)
  %G    year of ISO week number (see %V); normally useful only with %V
  %h    same as %b
  %H    hour (00..23)
  %I    hour (01..12)
  %j    day of year (001..366)
  %k    hour, space padded ( 0..23); same as %_H
  %l    hour, space padded ( 1..12); same as %_I
  %m    month (01..12)
  %M    minute (00..59)
  %n    a newline
  %N    nanoseconds (000000000..999999999)
  %p    locale's equivalent of either AM or PM; blank if not known
  %P    like %p, but lower case
  %q    quarter of year (1..4)
  %r    locale's 12-hour clock time
  %R    24-hour hour and minute; same as %H:%M
  %s    seconds since 1970-01-01 00:00:00 UTC
  %S    second (00..60)
  %t    a tab
  %T    time; same as %H:%M:%S
  %u    day of week (1..7); 1 is Monday
  %U    week number of year, with Sunday as first day of week (00..53)
  %V    ISO week number, with Monday as first day of week (01..53)
  %w    day of week (0..6); 0 is Sunday
  %W    week number of year, with Monday as first day of week (00..53)
  %x    locale's date representation
  %X    locale's time representation
  %y    last two digits of year (00..99)
  %Y    year
  %z    +hhmm numeric time zone
  %:z   +hh:mm numeric time zone
  %::z  +hh:mm:ss numeric time zone
  %:::z  numeric time zone with : to necessary precision
  %Z    alphabetic time zone abbreviation
'@)
    }

    Set-Variable -Name 'DateFormatSpecifiers' -Value $specifiers -Scope Script
    $specifiers
}

function Expand-DateFormatToken {
    param([string]$CurrentWord)

    $specifiers = @(Get-DateFormatSpecifierTable)
    $index = $CurrentWord.LastIndexOf('%')
    $base = $CurrentWord
    $partial = '%'
    $modifiers = ''
    if ($index -ge 0) {
        $base = $CurrentWord.Substring(0, $index)
        $partial = $CurrentWord.Substring($index)
        # Padding flags, a field width and an E/O modifier may sit between '%' and the conversion.
        if ($partial -cmatch '^%(?<mods>[-_0^#+]*[0-9]*[EO]?)(?<rest>.*)$') {
            $modifiers = $Matches['mods']
            $partial = '%' + $Matches['rest']
        }
    }

    $matched = @(
        foreach ($entry in $specifiers) {
            if ($entry.Text.StartsWith($partial, [System.StringComparison]::Ordinal)) {
                $text = '%' + $modifiers + $entry.Text.Substring(1)
                New-DateCompletionResult -CompletionText ($base + $text) -ListItemText $text -ResultType 'ParameterValue' -ToolTip $entry.Tip
            }
        }
    )
    if ($matched.Count -gt 0) {
        return $matched
    }

    # The tail is already a complete specifier or literal text; append instead.
    @(
        foreach ($entry in $specifiers) {
            New-DateCompletionResult -CompletionText ($CurrentWord + $entry.Text) -ListItemText $entry.Text -ResultType 'ParameterValue' -ToolTip $entry.Tip
        }
    )
}

function Get-DateOptionDescription {
    param([string]$Option)

    $cache = Get-Variable -Name 'DateCompletionDescriptions' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value -and $cache.Value.ContainsKey($Option)) {
        return $cache.Value[$Option]
    }

    'Option for date.'
}

function Complete-Date {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = if ($cursorPosition -gt $commandAst.Extent.EndOffset) {
        ''
    } else {
        Get-DateCurrentToken -CommandAst $commandAst -CursorPosition $cursorPosition
    }
    $tail = Get-DateCurrentTokenTail -CommandAst $commandAst -CursorPosition $cursorPosition

    $state = Get-DateCommandState -CommandAst $commandAst -CursorPosition $cursorPosition
    if (-not $state.EndOfOptions) {
        $optionValues = @(Get-DateOptionValueCompletions -Previous $state.Previous -CurrentWord $currentWord -Tail $tail)
        if ($optionValues.Count -gt 0) {
            return $optionValues
        }
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    if ($currentWord.StartsWith('+')) {
        return @(Expand-DateFormatToken -CurrentWord $currentWord)
    }

    if (-not $state.EndOfOptions -and $currentWord.StartsWith('-')) {
        return @(
            foreach ($option in Get-DateCompletionOptions) {
                if ($option.StartsWith($currentWord, [System.StringComparison]::Ordinal)) {
                    New-DateCompletionResult -CompletionText $option -ListItemText $option -ResultType 'ParameterName' -ToolTip (Get-DateOptionDescription -Option $option)
                }
            }
        )
    }

    Get-DatePathCompletions -InputPath $currentWord -Tail $tail
}

Register-ArgumentCompleter -Native -CommandName 'date', 'date.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Date -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
