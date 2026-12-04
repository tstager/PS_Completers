# Help-driven completer for wslc.exe, the WSL container CLI.
# Command and option lists come from live --help. Object names come from read-only JSON lists.

Set-StrictMode -Version 2.0

function New-WslcCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType = 'ParameterValue',
        [string]$ToolTip = '',
        [string]$ListItemText = ''
    )

    if ([string]::IsNullOrWhiteSpace($CompletionText)) {
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($ListItemText)) {
        $ListItemText = $CompletionText
    }

    if ([string]::IsNullOrWhiteSpace($ToolTip)) {
        $ToolTip = $ListItemText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $ListItemText,
        $ResultType,
        $ToolTip
    )
}

function Get-WslcExecutablePath {
    foreach ($candidate in @('wslc', 'wslc.exe')) {
        $command = Get-Command -Name $candidate -CommandType Application -ErrorAction Ignore |
            Select-Object -First 1
        if ($null -ne $command) {
            return $command.Source
        }
    }

    $defaultPath = 'C:\Program Files\WSL\wslc.exe'
    if (Test-Path -LiteralPath $defaultPath) {
        return $defaultPath
    }

    return ''
}

function Get-WslcHelpCache {
    $cache = Get-Variable -Name 'WslcHelpCache' -Scope Script -ErrorAction Ignore
    if ($null -eq $cache -or $null -eq $cache.Value) {
        Set-Variable -Name 'WslcHelpCache' -Scope Script -Value ([System.Collections.Hashtable]::new([System.StringComparer]::Ordinal))
    }

    return (Get-Variable -Name 'WslcHelpCache' -Scope Script).Value
}

function Get-WslcListCache {
    $cache = Get-Variable -Name 'WslcListCache' -Scope Script -ErrorAction Ignore
    if ($null -eq $cache -or $null -eq $cache.Value) {
        Set-Variable -Name 'WslcListCache' -Scope Script -Value ([System.Collections.Hashtable]::new([System.StringComparer]::Ordinal))
    }

    return (Get-Variable -Name 'WslcListCache' -Scope Script).Value
}

function Get-WslcStripAnsi {
    param([string]$Text)

    if ($null -eq $Text) {
        return ''
    }

    return ($Text -replace '\e\[[0-9;?]*[ -/]*[@-~]', '')
}

function Invoke-WslcCapture {
    param(
        [string[]]$Arguments,
        [int]$TimeoutMs = 4000
    )

    $path = Get-WslcExecutablePath
    if ([string]::IsNullOrWhiteSpace($path)) {
        return ''
    }

    $process = [System.Diagnostics.Process]::new()
    try {
        $process.StartInfo = [System.Diagnostics.ProcessStartInfo]::new($path)
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardInput = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        foreach ($argument in @($Arguments)) {
            if (-not [string]::IsNullOrWhiteSpace($argument)) {
                [void]$process.StartInfo.ArgumentList.Add($argument)
            }
        }

        [void]$process.Start()
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()

        if ($process.WaitForExit($TimeoutMs)) {
            return (Get-WslcStripAnsi -Text $stdout.GetAwaiter().GetResult()) + "`n" + (Get-WslcStripAnsi -Text $stderr.GetAwaiter().GetResult())
        }

        try {
            $process.Kill($true)
        }
        catch {
            try { $process.Kill() } catch { }
        }
    }
    catch {
        return ''
    }
    finally {
        $process.Dispose()
    }

    return ''
}

function Get-WslcEnumValues {
    param(
        [string]$Description,
        [string]$OptionName
    )

    $values = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($Description)) {
        return @()
    }

    foreach ($match in [regex]::Matches($Description, '\((?<enum>[A-Za-z0-9]+(?:\|[A-Za-z0-9]+)+)\)')) {
        foreach ($part in @($match.Groups['enum'].Value -split '\|')) {
            if (-not $values.Contains($part)) {
                [void]$values.Add($part)
            }
        }
    }

    foreach ($match in [regex]::Matches($Description, '\((?<enum>[A-Za-z0-9]+(?:\s*,\s*[A-Za-z0-9]+)+)\)')) {
        foreach ($part in @($match.Groups['enum'].Value -split '\s*,\s*')) {
            if (-not $values.Contains($part)) {
                [void]$values.Add($part)
            }
        }
    }

    if ($Description -match '(?i)\bjson\b(?:\s+or\s+|\s*/\s*)\btable\b') {
        foreach ($part in @('json', 'table')) {
            if (-not $values.Contains($part)) {
                [void]$values.Add($part)
            }
        }
    }

    if ($OptionName -eq '--gpus' -and $Description -match "'all'") {
        if (-not $values.Contains('all')) {
            [void]$values.Add('all')
        }
    }

    # inspect --type lists no values in help; these come from its 'Supported inspect types' error.
    if ($OptionName -eq '--type' -and $Description -match '(?i)object to inspect') {
        foreach ($part in @('image', 'container', 'network', 'volume')) {
            if (-not $values.Contains($part)) {
                [void]$values.Add($part)
            }
        }
    }

    return @($values)
}

function Test-WslcOptionTakesValue {
    param(
        [string]$Name,
        [string]$Description
    )

    if ($Name -in @('-?', '--help', '--password-stdin', '--version')) {
        return $false
    }

    # Descriptions for these read like flags ("Show all events created since the timestamp", "Username").
    if ($Name -in @('--since', '--until', '--password', '--username', '--type', '--gateway', '--label')) {
        return $true
    }

    if ([string]::IsNullOrWhiteSpace($Description)) {
        return $false
    }

    if ($Description -match '\([A-Za-z0-9]+(?:\|[A-Za-z0-9]+)+\)' -or $Description -match '\([A-Za-z0-9]+(?:\s*,\s*[A-Za-z0-9]+)+\)' -or $Description -match '(?i)\bjson\b(?:\s+or\s+|\s*/\s*)\btable\b' -or $Description -match '(?i)\(e\.g\.') {
        return $true
    }

    if ($Description -match '(?i)^always attempt') {
        return $false
    }

    if ($Description -match '(?i)^(show n |write |number |ip address|set |key=|file |add |command to|time between|name of|name for|connect a|publish a |image pull|size of|signal to|timeout |mount |user |bind |working |specif|path to|tag |filter |assign |consecutive |start period|maximum |ulimit |output formatting|expose |seconds )') {
        return $true
    }

    if ($Description -match '(?i)^(run container|remove the|remove container|disable |show all|show the latest|display |do not |open a |outputs the|publish all|output verbose)') {
        return $false
    }

    if ($Description -match '(?i)\b(path|file|name|policy|format|seconds|address|directory|limit|destination|secret|label|alias|port|hostname|domain|mount)\b') {
        return $true
    }

    return $false
}

function Test-WslcPathOption {
    param(
        [string]$Name,
        [string]$Description
    )

    $leaf = $Name -replace '^-+', ''
    if ($leaf -in @('file', 'cidfile', 'iidfile', 'env-file')) {
        return $true
    }

    # export/save write a file; build --output takes a buildx spec.
    if ($Name -eq '--output') {
        return ($Description -notmatch '(?i)\bspec\b')
    }

    if ($Name -in @('--publish', '--mount', '--tmpfs', '--volume', '--secret')) {
        return $false
    }

    return ($Description -match '(?i)\bpath\b' -and $Description -notmatch '(?i)publish')
}

function Get-WslcValueKind {
    param(
        [string]$Name,
        [string]$Description,
        [bool]$IsPath
    )

    $leaf = $Name -replace '^-+', ''
    if ($Name -in @('--password')) {
        return 'secret'
    }

    if ($Name -eq '--session') {
        return 'session'
    }

    if ($Name -eq '--network') {
        return 'network'
    }

    if ($Name -in @('-v', '--volume')) {
        return 'volume'
    }

    if ($Name -in @('-p', '--publish')) {
        return 'publish'
    }

    if ($Name -in @('-e', '--env', '--build-arg', '-l', '--label')) {
        return 'keyvalue'
    }

    if ($Name -eq '--name') {
        return 'newname'
    }

    if ($IsPath) {
        return 'path'
    }

    if ($leaf -eq 'filter') {
        return 'filter'
    }

    return 'placeholder'
}

function Get-WslcOperandKind {
    param([string]$Name)

    $leaf = $Name.ToLowerInvariant()
    switch -Regex ($leaf) {
        'container' { return 'container' }
        'image|source|target' { return 'image' }
        'network' { return 'network' }
        'volume' { return 'volume' }
        'session' { return 'session' }
        'path|file|tarball|context' { return 'path' }
        'server' { return 'server' }
        'command' { return 'command' }
        'argument' { return 'argument' }
        default { return 'placeholder' }
    }
}

function ConvertFrom-WslcHelp {
    param([string]$HelpText)

    $commands = New-Object System.Collections.Generic.List[object]
    $options = New-Object System.Collections.Generic.List[object]
    $operands = New-Object System.Collections.Generic.List[object]
    $seenCommands = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $seenOptions = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $argumentDescriptions = [System.Collections.Hashtable]::new([System.StringComparer]::Ordinal)
    $section = ''

    foreach ($line in @([regex]::Split([string]$HelpText, '\r?\n'))) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) {
            continue
        }

        if ($trimmed -match '^Commands?:\s*$') {
            $section = 'Commands'
            continue
        }

        if ($trimmed -match '^Options?:\s*$' -or $trimmed -match '^Global Options for .*:$') {
            $section = 'Options'
            continue
        }

        if ($trimmed -match '^Arguments?:\s*$') {
            $section = 'Arguments'
            continue
        }

        if ($trimmed -match '^Aliases?:\s*$' -or $trimmed -match '^Usage:' -or $trimmed -match '^For more details') {
            $section = ''
            if ($trimmed -match '^Usage:\s+(?<rest>.+)$') {
                $rest = $Matches.rest
                if ($rest -match '\[options\]\s*(?<tail>.*)$') {
                    $rest = $Matches.tail
                }

                foreach ($match in [regex]::Matches($rest, '<(?<name>[A-Za-z0-9_-]+)>(?<repeat>\.\.\.)?')) {
                    $operandName = $match.Groups['name'].Value
                    if ($operandName -in @('options', 'global-options')) {
                        continue
                    }

                    [void]$operands.Add([pscustomobject]@{
                            Name      = $operandName
                            Kind      = (Get-WslcOperandKind -Name $operandName)
                            IsPath    = ((Get-WslcOperandKind -Name $operandName) -eq 'path')
                            Repeating = [bool]$match.Groups['repeat'].Success
                        })
                }
            }

            continue
        }

        if ($section -eq 'Commands' -and $trimmed -match '^(?<name>[a-z][a-z0-9-]*)\s{2,}(?<desc>.+)$') {
            $name = $Matches.name
            if ($seenCommands.Add($name)) {
                [void]$commands.Add([pscustomobject]@{
                        Name        = $name
                        Description = $Matches.desc.Trim()
                    })
            }

            continue
        }

        if ($section -eq 'Arguments' -and $trimmed -match '^(?<name>[A-Za-z0-9_-]+)\s{2,}(?<desc>.+)$') {
            $argumentDescriptions[$Matches.name] = $Matches.desc.Trim()
            continue
        }

        if ($section -eq 'Options' -and $trimmed -match '^(?:(?<short>-[A-Za-z0-9?])\s+)?(?<long>--[A-Za-z0-9][A-Za-z0-9-]*)(?:\s+(?<desc>.*))?$') {
            $names = New-Object System.Collections.Generic.List[string]
            if ($Matches.ContainsKey('short') -and -not [string]::IsNullOrWhiteSpace($Matches.short)) {
                [void]$names.Add($Matches.short)
            }

            [void]$names.Add($Matches.long)
            $description = ''
            if ($Matches.ContainsKey('desc')) {
                $description = [string]$Matches.desc
            }

            $description = $description.Trim()
            $key = $names -join '|'
            if ($seenOptions.Add($key)) {
                $isPath = Test-WslcPathOption -Name $Matches.long -Description $description
                [void]$options.Add([pscustomobject]@{
                        Names       = @($names)
                        Description = $description
                        TakesValue  = (Test-WslcOptionTakesValue -Name $Matches.long -Description $description)
                        Enums       = @(Get-WslcEnumValues -Description $description -OptionName $Matches.long)
                        IsPath      = $isPath
                        ValueKind   = (Get-WslcValueKind -Name $Matches.long -Description $description -IsPath $isPath)
                    })
            }
        }
    }

    # Usage names alone are ambiguous: tag <source> is an image, container cp <source> is a path.
    foreach ($operand in $operands) {
        $description = [string]$argumentDescriptions[$operand.Name]
        if ($description -match '(?i)\bpath\b') {
            $operand.Kind = 'path'
            $operand.IsPath = $true
        }
    }

    $commandArray = @($commands.ToArray())
    $optionArray = @($options.ToArray())
    # In a dispatch group (a page with Commands:) <command> selects a subcommand; on a leaf page
    # it is the child command tail, after which wslc stops parsing options.
    $operandArray = @($operands.ToArray() | Where-Object { $commandArray.Count -eq 0 -or $_.Name -ne 'command' })
    return [pscustomobject]@{
        Commands = $commandArray
        Options  = $optionArray
        Operands = $operandArray
    }
}

function Get-WslcStaticRootCatalog {
    $commands = @(
        'container', 'image', 'network', 'registry', 'settings', 'system', 'volume',
        'attach', 'build', 'create', 'exec', 'events', 'export', 'images', 'import', 'info',
        'inspect', 'kill', 'list', 'load', 'login', 'logout', 'logs', 'pull', 'push', 'remove',
        'restart', 'rmi', 'run', 'save', 'start', 'stats', 'stop', 'tag', 'version', 'ls', 'ps'
    ) | ForEach-Object {
        [pscustomobject]@{ Name = $_; Description = $_ }
    }

    $options = @(
        [pscustomobject]@{ Names = @('-v', '--version'); Description = 'Show version information for this tool'; TakesValue = $false; Enums = @(); IsPath = $false; ValueKind = 'placeholder' }
        [pscustomobject]@{ Names = @('-?', '--help'); Description = 'Shows help about the selected command'; TakesValue = $false; Enums = @(); IsPath = $false; ValueKind = 'placeholder' }
        [pscustomobject]@{ Names = @('--session'); Description = 'Specify the session to use'; TakesValue = $true; Enums = @(); IsPath = $false; ValueKind = 'session' }
    )

    return [pscustomobject]@{
        Commands = @($commands)
        Options  = @($options)
        Operands = @()
    }
}

function Add-WslcCommandAliases {
    param(
        [object]$Catalog,
        [string[]]$Segments
    )

    # Parent help lists canonical names only; each alias appears on its target's own page.
    # Probe the usual spellings and keep one only when that page lists it under Aliases.
    $commands = New-Object System.Collections.Generic.List[object]
    foreach ($command in @($Catalog.Commands)) {
        [void]$commands.Add($command)
    }

    if ($commands.Count -eq 0) {
        return $Catalog
    }

    foreach ($alias in @('ls', 'ps', 'rm', 'delete')) {
        if ($null -ne (Find-WslcCommand -Catalog $Catalog -Name $alias)) {
            continue
        }

        $helpText = Invoke-WslcCapture -Arguments @($Segments + $alias + '--help') -TimeoutMs 4000
        $lines = @([regex]::Split([string]$helpText, '\r?\n') | ForEach-Object { $_.Trim() })
        $index = [array]::IndexOf($lines, 'Aliases:')
        if ($index -lt 0 -or $index + 1 -ge $lines.Count) {
            continue
        }

        $spelling = (@('wslc') + $Segments + $alias) -join ' '
        if (@($lines[$index + 1] -split '\s*,\s*') -cnotcontains $spelling) {
            continue
        }

        $target = $alias
        if ($helpText -match '(?m)^Usage:\s+wslc\s+(?<path>[a-z][a-z0-9 -]*?)\s+\[') {
            $target = @($Matches.path -split '\s+')[-1]
        }

        [void]$commands.Add([pscustomobject]@{ Name = $alias; Description = "Alias of $target" })
    }

    $Catalog.Commands = @($commands.ToArray())
    return $Catalog
}

function Get-WslcCommandCatalog {
    param([string[]]$Segments)

    $segmentList = @($Segments | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $key = $segmentList -join ' '
    $cache = Get-WslcHelpCache
    if ($cache.ContainsKey($key)) {
        $entry = $cache[$key]
        $fresh = $entry.Complete -or ($entry.Fetched -gt [datetime]::UtcNow.AddSeconds(-30))
        if ($fresh) {
            return $entry.Catalog
        }
    }

    $arguments = New-Object System.Collections.Generic.List[string]
    foreach ($segment in $segmentList) {
        [void]$arguments.Add($segment)
    }

    [void]$arguments.Add('--help')
    $helpText = Invoke-WslcCapture -Arguments @($arguments) -TimeoutMs 4000
    $catalog = $null
    $complete = $false
    if (-not [string]::IsNullOrWhiteSpace($helpText) -and $helpText -match '(?m)^Commands?:|^Options?:|^Usage:') {
        $catalog = Add-WslcCommandAliases -Catalog (ConvertFrom-WslcHelp -HelpText $helpText) -Segments $segmentList
        $complete = (@($catalog.Commands).Count -gt 0 -or @($catalog.Options).Count -gt 0)
    }

    if ($null -eq $catalog) {
        if ($segmentList.Count -eq 0) {
            $catalog = Get-WslcStaticRootCatalog
        }
        else {
            $catalog = [pscustomobject]@{ Commands = @(); Options = @(); Operands = @() }
        }
    }

    $cache[$key] = [pscustomobject]@{
        Catalog  = $catalog
        Complete = $complete
        Fetched  = [datetime]::UtcNow
    }

    return $catalog
}

function Find-WslcOption {
    param(
        [object]$Catalog,
        [string]$Name
    )

    foreach ($option in @($Catalog.Options)) {
        foreach ($spelling in @($option.Names)) {
            if ([string]::Equals($spelling, $Name, [System.StringComparison]::Ordinal)) {
                return $option
            }
        }
    }

    return $null
}

function Resolve-WslcOption {
    param(
        [object]$Catalog,
        [string]$Name
    )

    $option = Find-WslcOption -Catalog $Catalog -Name $Name
    if ($null -ne $option -or $Name -cnotmatch '^-[A-Za-z0-9?]{2,}$') {
        return $option
    }

    # Alias chain (-dp): every letter is a flag and only the last one may take a value.
    $last = $null
    for ($i = 1; $i -lt $Name.Length; $i++) {
        $last = Find-WslcOption -Catalog $Catalog -Name ('-' + $Name[$i])
        if ($null -eq $last -or ($last.TakesValue -and $i -lt $Name.Length - 1)) {
            return $null
        }
    }

    return $last
}

function Find-WslcCommand {
    param(
        [object]$Catalog,
        [string]$Name
    )

    foreach ($command in @($Catalog.Commands)) {
        if ([string]::Equals($command.Name, $Name, [System.StringComparison]::Ordinal)) {
            return $command
        }
    }

    return $null
}

function Get-WslcCommandTokens {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $tokens = New-Object System.Collections.Generic.List[string]
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        if ($null -eq $element -or $null -eq $element.Extent) {
            continue
        }

        # EndOffset and $cursorPosition are both absolute. The token under the cursor is not settled.
        if ($element.Extent.EndOffset -ge $CursorPosition) {
            continue
        }

        $text = $element.Extent.Text.Trim().Trim('"').Trim("'")
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            [void]$tokens.Add($text)
        }
    }

    return @($tokens)
}

function Get-WslcCompletionContext {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    if ($null -eq $CommandAst) {
        return $null
    }

    $elements = @($CommandAst.CommandElements)
    if ($elements.Count -lt 1) {
        return $null
    }

    $commandName = $elements[0].Extent.Text.Trim().Trim('"').Trim("'")
    if ($commandName -notin @('wslc', 'wslc.exe')) {
        return $null
    }

    $catalog = Get-WslcCommandCatalog -Segments @()
    $path = New-Object System.Collections.Generic.List[string]
    $tokens = @(Get-WslcCommandTokens -CommandAst $CommandAst -CursorPosition $CursorPosition)
    $operandCount = 0
    $pendingOption = ''
    $session = ''
    $inspectType = ''

    foreach ($token in $tokens) {
        if (-not [string]::IsNullOrEmpty($pendingOption)) {
            if ($pendingOption -eq '--session') {
                $session = $token
            }
            elseif ($pendingOption -eq '--type') {
                $inspectType = $token
            }

            $pendingOption = ''
            continue
        }

        if ($token.StartsWith('-')) {
            if ($token.StartsWith('--session=')) {
                $session = $token.Substring('--session='.Length)
            }
            elseif (-not $token.Contains('=')) {
                $option = Resolve-WslcOption -Catalog $catalog -Name $token
                if ($null -ne $option -and $option.TakesValue) {
                    $pendingOption = @($option.Names)[-1]
                }
            }
            elseif ($token -match '^(?<name>-[^=]+)=(?<value>.*)$') {
                # --type=network, -t=network and -st=network all set the inspect type.
                $value = $Matches.value
                $option = Resolve-WslcOption -Catalog $catalog -Name $Matches.name
                if ($null -ne $option -and @($option.Names)[-1] -eq '--type') {
                    $inspectType = $value
                }
            }

            continue
        }

        $match = Find-WslcCommand -Catalog $catalog -Name $token
        if ($null -ne $match) {
            [void]$path.Add($token)
            $catalog = Get-WslcCommandCatalog -Segments @($path)
            continue
        }

        $operandCount++
    }

    $previous = ''
    if ($tokens.Count -gt 0) {
        $previous = [string]$tokens[$tokens.Count - 1]
    }

    # run/create/exec and session run stop parsing options at the first operand; the rest belongs to <command>.
    $passthrough = $operandCount -gt 0 -and @($catalog.Operands | Where-Object { $_.Name -eq 'command' }).Count -gt 0

    return [pscustomobject]@{
        Tokens       = $tokens
        Path         = @($path)
        Catalog      = $catalog
        Previous     = $previous
        OperandCount = $operandCount
        Session      = $session
        InspectType  = $inspectType
        Passthrough  = $passthrough
    }
}

function Get-WslcPropertyText {
    param(
        [object]$Item,
        [string]$Name
    )

    if ($null -eq $Item) {
        return ''
    }

    $property = $Item.PSObject.Properties[$Name]
    if ($null -eq $property -or $null -eq $property.Value) {
        return ''
    }

    $value = $property.Value
    if ($value -is [string]) {
        return $value.Trim()
    }

    if ($value -is [System.Collections.IEnumerable]) {
        $parts = New-Object System.Collections.Generic.List[string]
        foreach ($part in @($value)) {
            $text = [string]$part
            if (-not [string]::IsNullOrWhiteSpace($text)) {
                [void]$parts.Add($text.Trim())
            }
        }

        return ($parts -join ',')
    }

    return ([string]$value).Trim()
}

function Get-WslcSessionNames {
    param([switch]$Fresh)

    $cache = Get-WslcListCache
    $now = [datetime]::UtcNow
    if (-not $Fresh -and $cache.ContainsKey('list:session')) {
        $entry = $cache['list:session']
        if ($entry.Expires -gt $now) {
            return @($entry.Values)
        }
    }

    # 'system session list' has no --format; parse the Display Name column of its table.
    # It only reads state, unlike the object lists, which start the default session.
    $values = New-Object System.Collections.Generic.List[string]
    $text = Invoke-WslcCapture -Arguments @('system', 'session', 'list') -TimeoutMs 3000
    $column = -1
    foreach ($line in @([regex]::Split([string]$text, '\r?\n'))) {
        if ($column -lt 0) {
            $column = $line.IndexOf('Display Name', [System.StringComparison]::Ordinal)
            continue
        }

        if ($line.Length -gt $column) {
            $name = $line.Substring($column).Trim()
            if (-not [string]::IsNullOrWhiteSpace($name) -and -not $values.Contains($name)) {
                [void]$values.Add($name)
            }
        }
    }

    $cache['list:session'] = [pscustomobject]@{
        Expires = $now.AddSeconds(8)
        Values  = @($values)
    }

    return @($values)
}

function Get-WslcDefaultSessionName {
    # Without --session the CLI uses wslc-cli-<user>; wslservice.exe names the elevated one wslc-cli-admin.
    $cache = Get-WslcListCache
    if (-not $cache.ContainsKey('default-session')) {
        $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        try {
            $elevated = [System.Security.Principal.WindowsPrincipal]::new($identity).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
        }
        finally {
            $identity.Dispose()
        }

        $prefix = if ($elevated) { 'wslc-cli-admin-' } else { 'wslc-cli-' }
        $cache['default-session'] = $prefix + [System.Environment]::UserName
    }

    return $cache['default-session']
}

function Get-WslcDynamicNames {
    param(
        [string]$Kind,
        [string]$Session,
        [hashtable]$RunningCheck
    )

    if ($Kind -eq 'session') {
        return @(Get-WslcSessionNames)
    }

    # Listing objects boots the target session when it is not running (about 2 s). Completion must not do that.
    # Without --session the list targets the default session, so that one must be running, not just any session.
    $target = $Session
    if ([string]::IsNullOrEmpty($target)) {
        $target = Get-WslcDefaultSessionName
    }

    $cache = Get-WslcListCache
    $key = 'list:' + $Kind + ':' + $Session
    $stallKey = 'stall:' + $target
    $now = [datetime]::UtcNow
    if ($cache.ContainsKey($stallKey) -and $cache[$stallKey] -gt $now) {
        return @()
    }

    # The running check is a fresh 'system session list', never the session-name cache: a session
    # that stopped since that cache was filled would be started by the list, and its cached names
    # are stale. It runs once per Tab, shared by every kind through $RunningCheck. A session that
    # is not running, or a check that fails or times out, skips every list for it for 4 s.
    if (-not $RunningCheck.ContainsKey($target)) {
        $RunningCheck[$target] = @(Get-WslcSessionNames -Fresh) -ccontains $target
    }

    if (-not $RunningCheck[$target]) {
        $cache[$stallKey] = $now.AddSeconds(4)
        return @()
    }

    if ($cache.ContainsKey($key)) {
        $entry = $cache[$key]
        if ($entry.Expires -gt $now) {
            return @($entry.Values)
        }
    }

    $arguments = switch ($Kind) {
        'container' { @('list', '--all', '--format', 'json') }
        'image' { @('images', '--format', 'json') }
        'network' { @('network', 'list', '--format', 'json') }
        'volume' { @('volume', 'list', '--format', 'json') }
        default { @() }
    }

    if (-not [string]::IsNullOrEmpty($Session)) {
        $arguments = @('--session', $Session) + $arguments
    }

    $values = New-Object System.Collections.Generic.List[string]
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    if (@($arguments).Count -gt 0) {
        # A list takes ~70 ms, but the first one after ~30 s without a wslc call wakes the session (~3 s).
        # Give up after 800 ms and skip every list for this session for 4 s rather than stall each
        # keystroke; the session keeps waking after the client is killed and is ready by then.
        $text = Invoke-WslcCapture -Arguments $arguments -TimeoutMs 800
        if ([string]::IsNullOrEmpty($text)) {
            $cache[$stallKey] = $now.AddSeconds(4)
            return @()
        }

        foreach ($line in @([regex]::Split([string]$text, '\r?\n'))) {
            $trimmed = $line.Trim()
            if (-not $trimmed.StartsWith('{')) {
                continue
            }

            $item = $null
            try {
                $item = $trimmed | ConvertFrom-Json -ErrorAction Stop
            }
            catch {
                continue
            }

            $picked = New-Object System.Collections.Generic.List[string]
            switch ($Kind) {
                'image' {
                    $repo = Get-WslcPropertyText -Item $item -Name 'Repository'
                    $tag = Get-WslcPropertyText -Item $item -Name 'Tag'
                    if (-not [string]::IsNullOrWhiteSpace($repo) -and -not [string]::IsNullOrWhiteSpace($tag) -and $tag -ne '<none>') {
                        [void]$picked.Add($repo + ':' + $tag)
                    }
                    elseif (-not [string]::IsNullOrWhiteSpace($repo)) {
                        [void]$picked.Add($repo)
                    }

                    foreach ($field in @('ID', 'Id')) {
                        $id = Get-WslcPropertyText -Item $item -Name $field
                        if (-not [string]::IsNullOrWhiteSpace($id)) {
                            [void]$picked.Add($id)
                        }
                    }
                }
                default {
                    foreach ($field in @('Names', 'Name', 'ID', 'Id')) {
                        $textValue = Get-WslcPropertyText -Item $item -Name $field
                        if (-not [string]::IsNullOrWhiteSpace($textValue)) {
                            [void]$picked.Add($textValue.TrimStart('/'))
                            if ($Kind -in @('network', 'volume')) {
                                break
                            }
                        }
                    }
                }
            }

            foreach ($name in @($picked)) {
                if (-not [string]::IsNullOrWhiteSpace($name) -and $seen.Add($name)) {
                    [void]$values.Add($name)
                }
            }
        }
    }

    $cache[$key] = [pscustomobject]@{
        Expires = $now.AddSeconds(30)
        Values  = @($values)
    }

    return @($values)
}

function Test-WslcPathLikeWord {
    param([string]$Word)

    if ([string]::IsNullOrEmpty($Word)) {
        return $false
    }

    return ($Word -match '^[.~]|[\\/]|^[A-Za-z]:')
}

function Get-WslcCurrentWord {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition,
        [string]$WordToComplete
    )

    # PowerShell hands a quoted word over re-quoted ("'ti" arrives as "'ti'") and drops the quote
    # inside an attached "--input='ti", while it replaces the whole word as typed; so the word is
    # read from the element under the cursor. A comma list is the exception: only its last segment
    # is replaced.
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            if ($element -is [System.Management.Automation.Language.ArrayLiteralAst] -or $element -is [System.Management.Automation.Language.ErrorExpressionAst]) {
                return $WordToComplete
            }

            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    return ''
}

function ConvertFrom-WslcTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes.
    param([string]$Value)

    if ($Value -notmatch '^[''"\u2018-\u201E]') {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    return $tokens[0].Value
}

function ConvertTo-WslcQuotedValue {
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

    return $QuoteChar + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $QuoteChar
}

function Get-WslcPathCompletions {
    param(
        [string]$Word,
        [string]$Prefix = ''
    )

    # CompleteFilename escapes [ ] and ` in the typed value itself and returns each path quoted
    # and wildcard-escaped for PowerShell (tick````x.txt). wslc takes literal paths, so each
    # result is unwrapped by the tokenizer and unescaped, then quoted once in the style the user
    # typed. After a short option (-i=) PowerShell ends the parameter token at a dot or slash and
    # passes the rest as a separate argument, so that value is always quoted.
    $quoteChar = if ($Word -match '^[''"\u2018-\u201E]') { $Word.Substring(0, 1) } elseif ($Prefix -match '^-[^-]') { "'" } else { '' }
    $value = ConvertFrom-WslcTypedWord -Value $Word
    $results = New-Object System.Collections.Generic.List[object]
    foreach ($item in @([System.Management.Automation.CompletionCompleters]::CompleteFilename($value))) {
        $path = [System.Management.Automation.WildcardPattern]::Unescape((ConvertFrom-WslcTypedWord -Value $item.CompletionText))
        $isContainer = [string]$item.ResultType -eq 'ProviderContainer'
        if ($isContainer -and $path -notmatch '[\\/]$') {
            $path += [System.IO.Path]::DirectorySeparatorChar
        }

        $listItemText = [System.Management.Automation.WildcardPattern]::Unescape($item.ListItemText)
        $completion = New-WslcCompletionResult -CompletionText ($Prefix + (ConvertTo-WslcQuotedValue -Value $path -QuoteChar $quoteChar)) -ResultType ([string]$item.ResultType) -ToolTip $item.ToolTip -ListItemText $listItemText
        if ($null -ne $completion) {
            [void]$results.Add($completion)
        }
    }

    return @($results.ToArray())
}

function Get-WslcPlaceholder {
    param([string]$Name)

    $leaf = ($Name -replace '^-+', '').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($leaf)) {
        return '<value>'
    }

    return '<' + $leaf + '>'
}

function Add-WslcFilteredResults {
    param(
        [System.Collections.Generic.List[object]]$Results,
        [System.Collections.Generic.HashSet[string]]$Seen,
        [string[]]$Candidates,
        [string]$Word,
        [string]$Prefix,
        [string]$ResultType,
        [string]$ToolTip,
        [string]$RawWord = '',
        [switch]$Literal
    )

    # Discovered names (-Literal) are matched on the decoded typed value and inserted as one
    # literal argument, in the quote the user typed; the option prefix stays in front.
    $quoteChar = ''
    if ($Literal) {
        $Word = ConvertFrom-WslcTypedWord -Value $RawWord
        if ($RawWord -match '^[''"\u2018-\u201E]') {
            $quoteChar = $RawWord.Substring(0, 1)
        }
    }

    foreach ($candidate in @($Candidates)) {
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            continue
        }

        if (-not $candidate.StartsWith($Word, [System.StringComparison]::Ordinal)) {
            continue
        }

        $completion = $Prefix + $candidate
        if ($Literal) {
            $completion = $Prefix + (ConvertTo-WslcQuotedValue -Value $candidate -QuoteChar $quoteChar)
        }

        if (-not $Seen.Add($completion)) {
            continue
        }

        $item = New-WslcCompletionResult -CompletionText $completion -ResultType $ResultType -ToolTip $ToolTip -ListItemText $candidate
        if ($null -ne $item) {
            [void]$Results.Add($item)
        }
    }
}

function Get-WslcKindValues {
    param(
        [string]$Kind,
        [string]$Word,
        [string]$Session
    )

    $values = New-Object System.Collections.Generic.List[string]
    $kinds = switch ($Kind) {
        'inspect' { @('container', 'image', 'network', 'volume') }
        { $_ -in @('container', 'image', 'network', 'volume', 'session') } { $Kind }
    }

    # A $null $kinds (no listable kind) iterates zero times. One running check serves every kind.
    $runningCheck = @{}
    foreach ($listKind in $kinds) {
        foreach ($name in @(Get-WslcDynamicNames -Kind $listKind -Session $Session -RunningCheck $runningCheck)) {
            [void]$values.Add($name)
        }
    }

    return @($values)
}

function Get-WslcKindPlaceholder {
    param([string]$Kind)

    switch ($Kind) {
        'container' { return '<container>' }
        'image' { return '<image>' }
        'network' { return '<network>' }
        'volume' { return '<volume>' }
        'session' { return '<session>' }
        'inspect' { return '<object-id>' }
        'secret' { return '<password>' }
        'server' { return '<server>' }
        'publish' { return '<host:container>' }
        'keyvalue' { return '<key=value>' }
        'newname' { return '<name>' }
        'filter' { return '<filter>' }
        'command' { return '<command>' }
        'argument' { return '<argument>' }
        'placeholder' { return '<value>' }
    }

    return ''
}

function Get-WslcOptionValueCompletions {
    param(
        [object]$Option,
        [string]$Word,
        [string]$Prefix,
        [string]$Session,
        [string]$RawWord
    )

    if ($null -eq $Option) {
        return @()
    }

    if ($Option.IsPath -or ($Option.ValueKind -eq 'path')) {
        return @(Get-WslcPathCompletions -Word $RawWord -Prefix $Prefix)
    }

    if ($Option.ValueKind -eq 'volume' -and (Test-WslcPathLikeWord -Word $Word)) {
        return @()
    }

    $results = New-Object System.Collections.Generic.List[object]
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $enums = @($Option.Enums)
    if ($enums.Count -gt 0) {
        Add-WslcFilteredResults -Results $results -Seen $seen -Candidates $enums -Word $Word -Prefix $Prefix -ResultType 'ParameterValue' -ToolTip $Option.Description
        return @($results.ToArray())
    }

    $kind = [string]$Option.ValueKind
    $candidates = @()
    if ($kind -ne 'placeholder') {
        $names = @(Get-WslcKindValues -Kind $kind -Word $Word -Session $Session)
        if ($names.Count -gt 0) {
            Add-WslcFilteredResults -Results $results -Seen $seen -Candidates $names -Word $Word -Prefix $Prefix -ResultType 'ParameterValue' -ToolTip $Option.Description -RawWord $RawWord -Literal
            return @($results.ToArray())
        }

        if ([string]::IsNullOrEmpty($Word)) {
            $candidates = @(Get-WslcKindPlaceholder -Kind $kind | Where-Object { $_ })
        }
    }

    if ($candidates.Count -eq 0 -and ($kind -eq 'placeholder' -or [string]::IsNullOrEmpty($Word))) {
        $candidates = @((Get-WslcPlaceholder -Name @($Option.Names)[-1]))
    }

    Add-WslcFilteredResults -Results $results -Seen $seen -Candidates $candidates -Word $Word -Prefix $Prefix -ResultType 'ParameterValue' -ToolTip $Option.Description
    return @($results.ToArray())
}

function Get-WslcOperandCompletions {
    param(
        [object]$Catalog,
        [int]$OperandCount,
        [string]$Word,
        [string[]]$Path,
        [string]$Session,
        [string]$InspectType,
        [string]$RawWord
    )

    $operands = @($Catalog.Operands)
    $operand = $null
    if ($OperandCount -lt $operands.Count) {
        $operand = $operands[$OperandCount]
    }
    elseif ($operands.Count -gt 0 -and $operands[$operands.Count - 1].Repeating) {
        $operand = $operands[$operands.Count - 1]
    }

    if ($null -eq $operand) {
        $leaf = ''
        $pathList = @($Path)
        if ($pathList.Count -gt 0) {
            $leaf = [string]$pathList[$pathList.Count - 1]
        }

        if ($leaf -in @('inspect', 'logs', 'start', 'stop', 'kill', 'remove', 'restart', 'attach', 'exec', 'export', 'stats')) {
            $operand = [pscustomobject]@{ Name = 'container-id'; Kind = 'container'; IsPath = $false; Repeating = $true }
        }
        elseif ($leaf -in @('rmi', 'push', 'pull', 'tag', 'save')) {
            $operand = [pscustomobject]@{ Name = 'image'; Kind = 'image'; IsPath = $false; Repeating = $true }
        }
    }

    if ($null -eq $operand) {
        return @()
    }

    if ($operand.IsPath -or $operand.Kind -eq 'path') {
        return @(Get-WslcPathCompletions -Word $RawWord)
    }

    $kind = [string]$operand.Kind
    $pathText = (@($Path) -join ' ')
    if ($kind -eq 'placeholder' -and $pathText -match '(^| )inspect$' -and $operand.Name -match 'object|id|name') {
        $kind = 'inspect'
        if ($InspectType -cin @('image', 'container', 'network', 'volume')) {
            $kind = $InspectType
        }
    }

    $results = New-Object System.Collections.Generic.List[object]
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $candidates = @()
    # network/volume create name a new object, so existing names are taken; offer the operand placeholder.
    $newObject = $kind -in @('network', 'volume') -and $pathText -match '(^| )create$'
    if (-not $newObject) {
        $names = @(Get-WslcKindValues -Kind $kind -Word $Word -Session $Session)
        if ($names.Count -gt 0) {
            Add-WslcFilteredResults -Results $results -Seen $seen -Candidates $names -Word $Word -Prefix '' -ResultType 'ParameterValue' -ToolTip $operand.Name -RawWord $RawWord -Literal
            return @($results.ToArray())
        }

        if ([string]::IsNullOrEmpty($Word)) {
            $candidates = @(Get-WslcKindPlaceholder -Kind $kind | Where-Object { $_ })
        }
    }

    if ($candidates.Count -eq 0 -and [string]::IsNullOrEmpty($Word)) {
        $candidates = @((Get-WslcPlaceholder -Name $operand.Name))
    }

    Add-WslcFilteredResults -Results $results -Seen $seen -Candidates $candidates -Word $Word -Prefix '' -ResultType 'ParameterValue' -ToolTip $operand.Name
    return @($results.ToArray())
}

function Complete-Wslc {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $context = Get-WslcCompletionContext -CommandAst $commandAst -CursorPosition $cursorPosition
    if ($null -eq $context) {
        return @()
    }

    $word = if ($null -eq $wordToComplete) { '' } else { [string]$wordToComplete }
    $rawWord = Get-WslcCurrentWord -CommandAst $commandAst -CursorPosition $cursorPosition -WordToComplete $word
    $results = New-Object System.Collections.Generic.List[object]
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

    if ($context.Passthrough) {
        if ($word.StartsWith('-') -or (Test-WslcPathLikeWord -Word $word)) {
            return @()
        }

        return @(Get-WslcOperandCompletions -Catalog $context.Catalog -OperandCount $context.OperandCount -Word $word -Path $context.Path -Session $context.Session -InspectType $context.InspectType -RawWord $rawWord)
    }

    if ($word -match '^(?<name>--?[A-Za-z0-9?][A-Za-z0-9-]*)=(?<value>.*)$') {
        $option = Resolve-WslcOption -Catalog $context.Catalog -Name $Matches.name
        if ($null -ne $option -and $option.TakesValue) {
            $prefix = $Matches.name + '='
            $rawValue = if ($rawWord.StartsWith($prefix, [System.StringComparison]::Ordinal)) { $rawWord.Substring($prefix.Length) } else { $Matches.value }
            return @(Get-WslcOptionValueCompletions -Option $option -Word $Matches.value -Prefix $prefix -Session $context.Session -RawWord $rawValue)
        }

        return @()
    }

    if ($word.StartsWith('-')) {
        $pattern = [System.Management.Automation.WildcardPattern]::Escape($word) + '*'
        $shortWord = $word -match '^-[A-Za-z0-9?]$'
        foreach ($option in @($context.Catalog.Options)) {
            $matched = $false
            foreach ($name in @($option.Names)) {
                if ($name -clike $pattern) {
                    $matched = $true
                    break
                }
            }

            if (-not $matched) {
                continue
            }

            foreach ($name in @($option.Names)) {
                $include = $name -clike $pattern
                if (-not $include -and $shortWord -and $name.StartsWith('--')) {
                    $include = $true
                }

                if ($include -and $seen.Add($name)) {
                    $item = New-WslcCompletionResult -CompletionText $name -ResultType 'ParameterName' -ToolTip $option.Description -ListItemText $name
                    if ($null -ne $item) {
                        [void]$results.Add($item)
                    }
                }
            }
        }

        return @($results.ToArray())
    }

    if ($context.Previous.StartsWith('-') -and -not $context.Previous.Contains('=')) {
        $option = Resolve-WslcOption -Catalog $context.Catalog -Name $context.Previous
        if ($null -ne $option -and $option.TakesValue) {
            return @(Get-WslcOptionValueCompletions -Option $option -Word $word -Prefix '' -Session $context.Session -RawWord $rawWord)
        }
    }

    # A word that looks like a path gets no command or option names, but the operand slot still
    # decides its kind: an image slot matches registry.example/team/demo, a path slot completes paths.
    if (Test-WslcPathLikeWord -Word $word) {
        return @(Get-WslcOperandCompletions -Catalog $context.Catalog -OperandCount $context.OperandCount -Word $word -Path $context.Path -Session $context.Session -InspectType $context.InspectType -RawWord $rawWord)
    }

    if ($context.OperandCount -eq 0) {
        foreach ($command in @($context.Catalog.Commands)) {
            if ($command.Name.StartsWith($word, [System.StringComparison]::Ordinal) -and $seen.Add($command.Name)) {
                $item = New-WslcCompletionResult -CompletionText $command.Name -ResultType 'ParameterValue' -ToolTip $command.Description -ListItemText $command.Name
                if ($null -ne $item) {
                    [void]$results.Add($item)
                }
            }
        }
    }

    foreach ($item in @(Get-WslcOperandCompletions -Catalog $context.Catalog -OperandCount $context.OperandCount -Word $word -Path $context.Path -Session $context.Session -InspectType $context.InspectType -RawWord $rawWord)) {
        if ($null -ne $item -and $seen.Add($item.CompletionText)) {
            [void]$results.Add($item)
        }
    }

    if ($context.OperandCount -eq 0) {
        $pattern = [System.Management.Automation.WildcardPattern]::Escape($word) + '*'
        foreach ($option in @($context.Catalog.Options)) {
            foreach ($name in @($option.Names)) {
                if ($name -clike $pattern -and $seen.Add($name)) {
                    $item = New-WslcCompletionResult -CompletionText $name -ResultType 'ParameterName' -ToolTip $option.Description -ListItemText $name
                    if ($null -ne $item) {
                        [void]$results.Add($item)
                    }
                }
            }
        }
    }

    return @($results.ToArray())
}

Register-ArgumentCompleter -Native -CommandName @('wslc', 'wslc.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Wslc -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
