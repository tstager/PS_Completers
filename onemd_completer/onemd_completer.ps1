# onemd tab completion for PowerShell
# Help-driven native completer for onemd and onemd.exe.

Set-StrictMode -Version 2.0

function New-OnemdCompletionResult {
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

function Get-OnemdCommandPath {
    # Only an application is started: npm's onemd.ps1 shim, a function or an alias never runs on Tab.
    foreach ($candidate in @('onemd', 'onemd.cmd', 'onemd.exe')) {
        $command = Get-Command -Name $candidate -CommandType Application -ErrorAction Ignore |
            Select-Object -First 1

        if ($null -ne $command) {
            return $command.Source
        }
    }

    return $null
}

function Get-OnemdHelpOutput {
    param([string[]]$CommandPath)

    $resolvedCommandPath = Get-OnemdCommandPath
    if ([string]::IsNullOrWhiteSpace($resolvedCommandPath)) {
        return ''
    }

    $subcommandPath = @($CommandPath)

    try {
        if ($subcommandPath.Count -eq 0) {
            $resultText = ($null | & $resolvedCommandPath --help 2>&1 | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' } | Out-String)
            if (-not [string]::IsNullOrWhiteSpace($resultText)) {
                return $resultText
            }

            return ($null | & $resolvedCommandPath help 2>&1 | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' } | Out-String)
        }

        $resultText = ($null | & $resolvedCommandPath help $subcommandPath[0] 2>&1 | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' } | Out-String)
        if (-not [string]::IsNullOrWhiteSpace($resultText)) {
            return $resultText
        }

        return ($null | & $resolvedCommandPath $subcommandPath[0] --help 2>&1 | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' } | Out-String)
    } catch {
        return ''
    }
}

function ConvertTo-OnemdArray {
    param([object]$Value)

    if ($null -eq $Value) {
        return @()
    }

    if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string])) {
        $fullName = $Value.GetType().FullName
        if ($fullName -like 'System.Collections.Generic.List*' -or $fullName -like 'System.Collections.Generic.IReadOnlyList*') {
            return @($Value.ToArray())
        }
    }

    return @($Value)
}

function Get-OnemdSlotShape {
    param([string]$MetaVariable)

    # The metavariable in the help row decides the slot kind: <path>/<file>/<folder> are filesystem slots, everything
    # else (<n>, <seconds>, <guid>, <id|name>, <mode>, ...) is a typed value.
    $meta = if ($null -eq $MetaVariable) { '' } else { $MetaVariable.Trim('<', '>', '[', ']').ToLowerInvariant() }
    $pathLike = $false
    $directoryOnly = $false
    $extension = ''

    switch -Regex ($meta) {
        '^(folder|dir|directory)$' { $pathLike = $true; $directoryOnly = $true }
        '^(path|file)$' { $pathLike = $true }
        '^file\.([a-z0-9]+)$' { $pathLike = $true; $extension = '.' + $matches[1] }
    }

    [pscustomobject]@{
        PathLike      = $pathLike
        DirectoryOnly = $directoryOnly
        Extension     = $extension
    }
}

function Get-OnemdDescriptionValues {
    param([string]$Description)

    # Values stated in prose rather than in a (a|b|c) list: an "x, y, z" word list after a colon, small numeric
    # ranges, defaults, minimums and ceilings, and the literal "-" for stdin/stdout.
    $values = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($Description)) {
        return @()
    }

    if ($Description -match '\((?<values>[^)]+)\)') {
        $candidate = $matches.values
        if ($candidate -match '\|') {
            foreach ($value in @($candidate -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
                [void]$values.Add($value)
            }
        }
    }

    if ($values.Count -eq 0) {
        if ($Description -match ':\s*(?<list>[a-z]{3,}(?:,\s*[a-z]{3,})+)') {
            foreach ($value in @($matches.list -split ',\s*')) {
                [void]$values.Add($value)
            }
        }

        if ($Description -match '(?<!\w)(?<low>\d+)-(?<high>\d+)(?!\w)') {
            $low = [int]$matches.low
            $high = [int]$matches.high
            if ($high -gt $low -and ($high - $low) -le 10) {
                foreach ($number in $low..$high) { [void]$values.Add([string]$number) }
            } elseif ($high -gt $low) {
                [void]$values.Add([string]$low)
                [void]$values.Add([string]$high)
            }
        }

        foreach ($pattern in @('\bDefault:?\s+(\d+)', '\bminimum\s+(\d+)', '\bceiling\s+(\d+)')) {
            if ($Description -match $pattern -and -not $values.Contains($matches[1])) {
                [void]$values.Add($matches[1])
            }
        }

        if ($Description -match '"-"\s+(writes|reads)' -or $Description -match '\bor - to\b') {
            [void]$values.Add('-')
        }
    }

    @($values.ToArray())
}

function ConvertFrom-OnemdHelp {
    param([string]$HelpText)

    $lines = @([regex]::Split($HelpText, '\r?\n'))
    $commands = New-Object System.Collections.Generic.List[string]
    $options = New-Object System.Collections.Generic.List[object]
    $arguments = New-Object System.Collections.Generic.List[object]
    # Ordinal: -v (verbose) and -V (version) are different options.
    $seenOptionNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

    $usageLines = New-Object System.Collections.Generic.List[string]
    $optionDescriptions = New-Object System.Collections.Generic.List[string]

    $inCommands = $false
    $inArguments = $false
    $inOptions = $false

    for ($index = 0; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        $trimmed = $line.Trim()

        if ($trimmed -match '^usage:') {
            [void]$usageLines.Add($trimmed)
            continue
        }

        if ($trimmed -eq 'Commands:') {
            $inCommands = $true
            $inArguments = $false
            $inOptions = $false
            continue
        }

        if ($trimmed -eq 'Arguments:') {
            $inCommands = $false
            $inArguments = $true
            $inOptions = $false
            continue
        }

        if ($trimmed -eq 'Options:' -or $trimmed -eq 'Global options:') {
            $inCommands = $false
            $inArguments = $false
            $inOptions = $true
            continue
        }

        if ($inCommands) {
            if ([string]::IsNullOrWhiteSpace($trimmed)) {
                continue
            }

            if ($trimmed -match '^(?<name>[A-Za-z0-9][A-Za-z0-9-]*)\s{2,}(?<description>.+)$') {
                [void]$commands.Add($matches.name)
            }

            continue
        }

        if ($inArguments) {
            if ([string]::IsNullOrWhiteSpace($trimmed)) {
                continue
            }

            if ($line -notmatch '^\s+\S') {
                $inArguments = $false
                continue
            }

            if ($trimmed -match '^(?<name><[^>]+>|\[[^]]+\]|[^\s][^\s]*)\s{2,}(?<description>.+)$') {
                $argumentName = $matches.name
                $description = $matches.description
                $shape = Get-OnemdSlotShape -MetaVariable $argumentName

                [void]$arguments.Add([pscustomobject]@{
                    Name = $argumentName
                    Description = $description
                    Values = @(Get-OnemdDescriptionValues -Description $description)
                    PathLike = $shape.PathLike
                    DirectoryOnly = $shape.DirectoryOnly
                    Extension = $shape.Extension
                })
            }

            continue
        }

        if ($inOptions) {
            if ([string]::IsNullOrWhiteSpace($trimmed)) {
                continue
            }

            # An option row is an indented line starting with '-'; anything else (a prose heading at the left
            # margin, a paragraph) ends the section so trailing prose is never parsed as more options.
            if ($line -notmatch '^\s+-') {
                $inOptions = $false
                continue
            }

            if ($trimmed -match '^(?<optionText>.+?)(\s{2,}|\s*$)(?<description>.+)$') {
                $optionText = $matches.optionText.Trim()
                $optionDescription = $matches.description
                [void]$optionDescriptions.Add($optionDescription.Trim())

                $optionNames = @([regex]::Matches($optionText, '--?[A-Za-z0-9][A-Za-z0-9-]*') | ForEach-Object { $_.Value })
                if ($optionNames.Count -eq 0 -or $seenOptionNames.Contains($optionNames[0])) {
                    continue
                }
                foreach ($name in $optionNames) { [void]$seenOptionNames.Add($name) }

                $metaVariable = ''
                if ($optionText -match '(<[^>]+>)') {
                    $metaVariable = $matches[1]
                }
                $shape = Get-OnemdSlotShape -MetaVariable $metaVariable

                [void]$options.Add([pscustomobject]@{
                    Names = @($optionNames)
                    TakesValue = ($metaVariable -ne '')
                    MetaVariable = $metaVariable
                    Values = @(Get-OnemdDescriptionValues -Description $optionDescription)
                    Description = $optionDescription
                    PathLike = $shape.PathLike
                    DirectoryOnly = $shape.DirectoryOnly
                    Extension = $shape.Extension
                })
            }
        }
    }

    # Negated --no-* flags are declared only in usage lines and in the description of an option row, never in the left
    # column; a line can name several. A description declares one only when its positive form is a parsed option, so
    # prose, notes and diagnostics in the help text never become candidates.
    $negationSources = @($usageLines | ForEach-Object { [pscustomobject]@{ Text = $_; Usage = $true } }) +
        @($optionDescriptions | ForEach-Object { [pscustomobject]@{ Text = $_; Usage = $false } })
    foreach ($source in $negationSources) {
        foreach ($match in [regex]::Matches($source.Text, '--no-[a-z0-9-]+')) {
            $name = $match.Value
            if (-not $source.Usage -and -not $seenOptionNames.Contains('--' + $name.Substring(5))) {
                continue
            }
            if (-not $seenOptionNames.Add($name)) {
                continue
            }
            [void]$options.Add([pscustomobject]@{
                Names = @($name)
                TakesValue = $false
                MetaVariable = ''
                Values = @()
                Description = $source.Text
                PathLike = $false
                DirectoryOnly = $false
                Extension = ''
            })
        }
    }

    [pscustomobject]@{
        Commands = (ConvertTo-OnemdArray -Value ($commands.ToArray() | Sort-Object -Unique))
        Options = (ConvertTo-OnemdArray -Value $options)
        Arguments = (ConvertTo-OnemdArray -Value $arguments)
    }
}

function Get-OnemdCompletionCatalog {
    $catalog = Get-Variable -Name 'OnemdCompletionCatalog' -Scope Script -ErrorAction Ignore
    if ($null -ne $catalog -and $null -ne $catalog.Value) {
        return $catalog.Value
    }

    $newCatalog = [ordered]@{
        Initialized = $false
        RootHelpText = ''
        RootHelp = $null
        CommandCatalogs = @{}
    }

    Set-Variable -Name 'OnemdCompletionCatalog' -Value $newCatalog -Scope Script
    return (Get-Variable -Name 'OnemdCompletionCatalog' -Scope Script).Value
}

function Initialize-OnemdCompletionCatalog {
    $catalog = Get-OnemdCompletionCatalog
    if ($catalog.Initialized) {
        return $catalog
    }

    $catalog.RootHelpText = Get-OnemdHelpOutput -CommandPath @()
    $catalog.RootHelp = ConvertFrom-OnemdHelp -HelpText $catalog.RootHelpText
    $catalog.CommandCatalogs[''] = [pscustomobject]@{
        Path = @()
        Commands = (ConvertTo-OnemdArray -Value $catalog.RootHelp.Commands)
        Options = (ConvertTo-OnemdArray -Value $catalog.RootHelp.Options)
        Arguments = (ConvertTo-OnemdArray -Value $catalog.RootHelp.Arguments)
    }

    $catalog.Initialized = $true
    Set-Variable -Name 'OnemdCompletionCatalog' -Value $catalog -Scope Script
    return (Get-Variable -Name 'OnemdCompletionCatalog' -Scope Script).Value
}

function Get-OnemdCatalog {
    param([string[]]$CommandPath)

    $catalog = Initialize-OnemdCompletionCatalog
    $key = if ($null -eq $CommandPath -or $CommandPath.Count -eq 0) { '' } else { $CommandPath -join "`u{1f}" }

    if ($catalog.CommandCatalogs.ContainsKey($key)) {
        return $catalog.CommandCatalogs[$key]
    }

    $helpText = Get-OnemdHelpOutput -CommandPath $CommandPath
    $parsed = ConvertFrom-OnemdHelp -HelpText $helpText
    $parsedCatalog = [pscustomobject]@{
        Path = @($CommandPath)
        Commands = (ConvertTo-OnemdArray -Value $parsed.Commands)
        Options = (ConvertTo-OnemdArray -Value $parsed.Options)
        Arguments = (ConvertTo-OnemdArray -Value $parsed.Arguments)
    }

    $catalog.CommandCatalogs[$key] = $parsedCatalog
    Set-Variable -Name 'OnemdCompletionCatalog' -Value $catalog -Scope Script
    return $catalog.CommandCatalogs[$key]
}

function Get-OnemdCommandTokens {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [string]$WordToComplete
    )

    # Elements that end before the cursor are completed tokens, read by their constant value so a quoted or escaped
    # 'import' or '--verbose' routes like the bare word; the element under the cursor is the word being typed (cut at
    # the cursor); anything to the right of the cursor is ignored.
    $tokens = New-Object System.Collections.Generic.List[string]
    $currentWord = ''
    $currentElementText = ''
    if ($null -ne $CommandAst) {
        foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
            $extent = $element.Extent
            if ($extent.EndOffset -lt $CursorPosition) {
                $text = if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $extent.Text }
                [void]$tokens.Add($text)
                continue
            }

            if ($extent.StartOffset -le $CursorPosition) {
                $currentWord = $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
                $currentElementText = $extent.Text
            }
            break
        }
    }

    if ([string]::IsNullOrEmpty($currentWord) -and -not [string]::IsNullOrEmpty($WordToComplete)) {
        $currentWord = $WordToComplete
        $currentElementText = $WordToComplete
    }

    # CurrentElementText is the whole word under the cursor, which PowerShell replaces when a result is accepted.
    [pscustomobject]@{
        CurrentWord = $currentWord
        CurrentElementText = $currentElementText
        Tokens = (ConvertTo-OnemdArray -Value $tokens)
    }
}

function ConvertFrom-OnemdTypedWord {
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

function ConvertTo-OnemdQuotedValue {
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
        if ($Value -notmatch '[\s{}();,|&<>''"`$@#\u2018-\u201E]' -and $Value -notmatch '^[-\u2013-\u2015]') {
            return $Value
        }

        $QuoteChar = "'"
    }

    if ($QuoteChar -match '^[''\u2018-\u201B]$') {
        return $QuoteChar + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $QuoteChar
    }

    $QuoteChar + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $QuoteChar
}

function Test-OnemdLocalDirectory {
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
        if ($provider.Name -ne 'FileSystem') {
            return $false
        }

        # A drive-less rooted path ('FileSystem::\dir') names the current location's root.
        $fullPath = [System.IO.Path]::GetFullPath($resolved, $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath)
        $root = [System.IO.Path]::GetPathRoot($fullPath)
        if ($fullPath -match '^[\\/]{2}' -or [string]::IsNullOrEmpty($root)) {
            return $false
        }

        [System.IO.DriveInfo]::new($root).DriveType -ne [System.IO.DriveType]::Network
    } catch {
        # An unknown drive, provider or root is an expected miss while completing, not a fault
        # to leave behind in $Error.
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }

        $false
    }
}

function Get-OnemdPathCompletions {
    param([string]$InputPath, [bool]$DirectoryOnly, [string]$Extension = '', [string]$InlinePrefix = '')

    $cleanInput = ConvertFrom-OnemdTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # The typed directory part is kept verbatim (a typed .\ or ./ prefix included); only the leaf is completed.
    $separatorIndex = $cleanInput.LastIndexOfAny([char[]]@('\', '/'))
    $directoryText = $cleanInput.Substring(0, $separatorIndex + 1)
    $leaf = $cleanInput.Substring($separatorIndex + 1)
    $parent = if ($directoryText) { $directoryText } else { '.' }
    $separator = if ($separatorIndex -ge 0) { $cleanInput[$separatorIndex] } else { [System.IO.Path]::DirectorySeparatorChar }

    # Only a local file system directory is looked up; the callers answer anything else with the
    # typed word unchanged, so PowerShell's own file completion does not retry the location.
    if (-not (Test-OnemdLocalDirectory -Path $parent) -or -not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = @($items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name)

    foreach ($item in $items) {
        if (-not $item.PSIsContainer) {
            if ($DirectoryOnly) {
                continue
            }

            if ($Extension -and -not $item.Name.EndsWith($Extension, [System.StringComparison]::OrdinalIgnoreCase)) {
                continue
            }
        }

        $pathText = $directoryText + $item.Name

        # A whole word starting with a dash parses as a parameter, so a bare relative name gets the .\ prefix.
        if (-not $directoryText -and -not $InlinePrefix -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + $separator + $pathText
        }

        if ($item.PSIsContainer) {
            $pathText += $separator
        }

        $quotedPath = ConvertTo-OnemdQuotedValue -Value $pathText -QuoteChar $quoteChar
        if ($item.PSIsContainer) {
            New-OnemdCompletionResult -CompletionText ($InlinePrefix + $quotedPath) -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-OnemdCompletionResult -CompletionText ($InlinePrefix + $quotedPath) -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-OnemdOptionSpec {
    param(
        [psobject]$Catalog,
        [string]$OptionName
    )

    if ($null -eq $Catalog -or [string]::IsNullOrWhiteSpace($OptionName)) {
        return $null
    }

    foreach ($option in @($Catalog.Options)) {
        if ($option.Names -contains $OptionName) {
            return $option
        }
    }

    return $null
}

function Get-OnemdTypedQuote {
    # The quote a typed word opens with ('' when bare): ' or ", or a typographic quote U+2018..U+201E.
    param([string]$Value)

    if ($Value.Length -gt 0 -and ($Value[0] -eq "'" -or $Value[0] -eq '"' -or ([int]$Value[0] -ge 0x2018 -and [int]$Value[0] -le 0x201E))) {
        return $Value.Substring(0, 1)
    }

    ''
}

function Get-OnemdMatchingValues {
    # Values that start with the typed word's decoded value, rendered in the quote the user opened.
    param(
        [string[]]$Values,
        [string]$CurrentWord,
        [string]$InlinePrefix,
        [string]$ToolTip
    )

    $quoteChar = Get-OnemdTypedQuote -Value $CurrentWord
    $prefix = ConvertFrom-OnemdTypedWord -Value $CurrentWord
    foreach ($value in @($Values)) {
        if ($value.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            $text = if ($quoteChar) { ConvertTo-OnemdQuotedValue -Value $value -QuoteChar $quoteChar } else { $value }
            New-OnemdCompletionResult -CompletionText ($InlinePrefix + $text) -ListItemText $value -ResultType 'ParameterValue' -ToolTip $ToolTip
        }
    }
}

function New-OnemdUnchangedResult {
    # A value or path slot with no matching entry answers with the typed word unchanged, so Tab is a no-op instead of
    # PowerShell's own file name completion offering entries the slot does not take (a .ps1 for a <file.md> operand,
    # a file for --fidelity).
    param([string]$ElementText)

    New-OnemdCompletionResult -CompletionText $ElementText -ListItemText $ElementText -ResultType 'ParameterValue' -ToolTip 'No matching entry for this slot.'
}

function Get-OnemdValueCompletions {
    param(
        [psobject]$OptionSpec,
        [string]$CurrentWord,
        [string]$InlinePrefix = '',
        [string]$ElementText = ''
    )

    if ($null -eq $OptionSpec) {
        return @()
    }

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($item in @(Get-OnemdMatchingValues -Values $OptionSpec.Values -CurrentWord $CurrentWord -InlinePrefix $InlinePrefix -ToolTip $OptionSpec.Description)) {
        [void]$results.Add($item)
    }

    if ($OptionSpec.PathLike) {
        foreach ($item in @(Get-OnemdPathCompletions -InputPath $CurrentWord -DirectoryOnly:$OptionSpec.DirectoryOnly -Extension $OptionSpec.Extension -InlinePrefix $InlinePrefix)) {
            [void]$results.Add($item)
        }
    }

    # The option owns this slot whatever its type: a typed prefix that matches nothing is answered unchanged.
    if ($results.Count -eq 0 -and -not [string]::IsNullOrEmpty($CurrentWord) -and $ElementText) {
        [void]$results.Add((New-OnemdUnchangedResult -ElementText $ElementText))
    }

    if ($results.Count -gt 0 -or $OptionSpec.PathLike) {
        return (ConvertTo-OnemdArray -Value $results)
    }

    # The metavariable is shown as typed but inserted as one quoted literal, never as syntax.
    $hint = if ($OptionSpec.PSObject.Properties['MetaVariable'] -and $OptionSpec.MetaVariable) { $OptionSpec.MetaVariable } else { '<value>' }
    return @(
        New-OnemdCompletionResult -CompletionText ($InlinePrefix + (ConvertTo-OnemdQuotedValue -Value $hint)) -ListItemText $hint -ResultType 'ParameterValue' -ToolTip $OptionSpec.Description
    )
}

function Get-OnemdPositionalTokens {
    # Operand words among the settled tokens: option values and the command path words are skipped.
    param(
        [string[]]$Tokens,
        [psobject]$Catalog,
        [string[]]$ActivePath
    )

    $pendingValue = $false
    foreach ($token in @($Tokens)) {
        if ($pendingValue) {
            $pendingValue = $false
            continue
        }

        # A lone '-' is the stdin/stdout operand, not an option.
        if ($token.StartsWith('-') -and $token -ne '-') {
            $spec = Get-OnemdOptionSpec -Catalog $Catalog -OptionName $token
            if ($null -ne $spec -and $spec.TakesValue) {
                $pendingValue = $true
            }
            continue
        }

        if (@($ActivePath) -contains $token) {
            continue
        }

        $token
    }
}

function Complete-Onemd {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $tokenState = Get-OnemdCommandTokens -CommandAst $commandAst -CursorPosition $cursorPosition -WordToComplete $wordToComplete
    $currentWord = $tokenState.CurrentWord
    $tokensBeforeCurrent = @($tokenState.Tokens)
    $catalog = Get-OnemdCatalog -CommandPath @()
    $activePath = @()
    $activeCatalog = $catalog

    # Options the active command recognizes (global ones included) are skipped with their values, so a global flag
    # before a subcommand ('onemd --verbose import') does not stop the command walk. An unknown option still does.
    $pendingValue = $false
    $walked = 0
    for (; $walked -lt $tokensBeforeCurrent.Count; $walked++) {
        $token = $tokensBeforeCurrent[$walked]
        if ($pendingValue) {
            $pendingValue = $false
            continue
        }

        if ($token.StartsWith('-')) {
            $optionSpec = Get-OnemdOptionSpec -Catalog $activeCatalog -OptionName ($token -split '=', 2)[0]
            if ($null -eq $optionSpec) {
                break
            }

            $pendingValue = $optionSpec.TakesValue -and -not $token.Contains('=')
            continue
        }

        if ($activeCatalog.Commands -contains $token) {
            $activePath += $token
            $activeCatalog = Get-OnemdCatalog -CommandPath $activePath
            continue
        }

        break
    }

    if ($activePath.Count -eq 1 -and $activePath[0] -eq 'help') {
        # 'help' takes one command name: complete the root command list until that target is typed.
        $afterWalk = @($tokensBeforeCurrent | Select-Object -Skip $walked)
        $helpTargetGiven = @(Get-OnemdPositionalTokens -Tokens $afterWalk -Catalog $activeCatalog -ActivePath @()).Count -gt 0
        $activeCatalog = [pscustomobject]@{
            Path = @('help')
            Commands = if ($helpTargetGiven) { @() } else { @($catalog.Commands) }
            Options = @($activeCatalog.Options)
            Arguments = @()
        }
    }

    # Attached --option=value form.
    if ($currentWord -match '^(?<name>--?[A-Za-z0-9][A-Za-z0-9-]*)=(?<value>.*)$') {
        $optionSpec = Get-OnemdOptionSpec -Catalog $activeCatalog -OptionName $matches.name
        if ($null -ne $optionSpec -and $optionSpec.TakesValue) {
            return @(Get-OnemdValueCompletions -OptionSpec $optionSpec -CurrentWord $matches.value -InlinePrefix ($matches.name + '=') -ElementText $tokenState.CurrentElementText)
        }

        return @()
    }

    $results = New-Object System.Collections.Generic.List[object]

    if ($tokensBeforeCurrent.Count -gt 0) {
        $lastToken = $tokensBeforeCurrent[-1]
        if ($lastToken -and $lastToken.StartsWith('-')) {
            $optionSpec = Get-OnemdOptionSpec -Catalog $activeCatalog -OptionName $lastToken
            if ($null -ne $optionSpec -and $optionSpec.TakesValue) {
                return @(Get-OnemdValueCompletions -OptionSpec $optionSpec -CurrentWord $currentWord -ElementText $tokenState.CurrentElementText)
            }
        }
    }

    if ($currentWord.StartsWith('-')) {
        foreach ($option in @($activeCatalog.Options)) {
            foreach ($name in @($option.Names)) {
                if ($name -like ([System.Management.Automation.WildcardPattern]::Escape($currentWord) + '*')) {
                    [void]$results.Add((New-OnemdCompletionResult -CompletionText $name -ListItemText $name -ResultType 'ParameterName' -ToolTip $option.Description))
                }
            }
        }

        return (ConvertTo-OnemdArray -Value $results)
    }

    $activeCommands = @($activeCatalog.Commands)
    $activeArguments = @($activeCatalog.Arguments)

    if ($activeCommands.Count -gt 0) {
        foreach ($commandName in $activeCommands) {
            if ($commandName -like ([System.Management.Automation.WildcardPattern]::Escape($currentWord) + '*')) {
                [void]$results.Add((New-OnemdCompletionResult -CompletionText $commandName -ListItemText $commandName -ResultType 'ParameterValue' -ToolTip 'onemd subcommand'))
            }
        }
    }

    foreach ($option in @($activeCatalog.Options)) {
        foreach ($name in @($option.Names)) {
            if ($currentWord -eq '' -or $name -like ([System.Management.Automation.WildcardPattern]::Escape($currentWord) + '*')) {
                [void]$results.Add((New-OnemdCompletionResult -CompletionText $name -ListItemText $name -ResultType 'ParameterName' -ToolTip $option.Description))
            }
        }
    }

    $positionalTokens = @(Get-OnemdPositionalTokens -Tokens $tokensBeforeCurrent -Catalog $activeCatalog -ActivePath $activePath)

    if ($activeArguments.Count -gt 0 -and $positionalTokens.Count -lt $activeArguments.Count) {
        # Operand candidates come first, then the option names already collected, so flags stay discoverable.
        $argumentSpec = $activeArguments[$positionalTokens.Count]
        $argumentResults = New-Object System.Collections.Generic.List[object]
        foreach ($item in @(Get-OnemdMatchingValues -Values $argumentSpec.Values -CurrentWord $currentWord -InlinePrefix '' -ToolTip $argumentSpec.Description)) {
            [void]$argumentResults.Add($item)
        }

        if ($argumentSpec.PathLike) {
            foreach ($item in @(Get-OnemdPathCompletions -InputPath $currentWord -DirectoryOnly:$argumentSpec.DirectoryOnly -Extension $argumentSpec.Extension)) {
                [void]$argumentResults.Add($item)
            }

            if ($argumentResults.Count -eq 0 -and $results.Count -eq 0 -and $currentWord -ne '') {
                [void]$argumentResults.Add((New-OnemdUnchangedResult -ElementText $tokenState.CurrentElementText))
            }
        } elseif ($argumentResults.Count -eq 0 -and $currentWord -eq '') {
            [void]$argumentResults.Add((New-OnemdCompletionResult -CompletionText (ConvertTo-OnemdQuotedValue -Value $argumentSpec.Name) -ListItemText $argumentSpec.Name -ResultType 'ParameterValue' -ToolTip $argumentSpec.Description))
        }

        return @(ConvertTo-OnemdArray -Value $argumentResults) + @(ConvertTo-OnemdArray -Value $results)
    }

    if ($results.Count -eq 0 -and $currentWord -ne '') {
        return @(
            New-OnemdCompletionResult -CompletionText $currentWord -ListItemText $currentWord -ResultType 'ParameterValue' -ToolTip 'onemd value'
        )
    }

    return (ConvertTo-OnemdArray -Value $results)
}

Register-ArgumentCompleter -Native -CommandName @('onemd', 'onemd.cmd', 'onemd.ps1', 'onemd.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Onemd -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
