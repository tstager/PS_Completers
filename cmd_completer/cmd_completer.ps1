Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name CmdPathCommandCache -Scope Script -ErrorAction Ignore)) {
    $script:CmdPathCommandCache = @{
        Key      = $null
        Expires  = 0
        Commands = @()
    }
}

if ($true) {
function New-CmdCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ToolTip,
        [string]$ResultType = 'ParameterValue',
        [string]$ListItemText
    )

    if ([string]::IsNullOrWhiteSpace($ToolTip)) {
        $ToolTip = $CompletionText
    }

    if ([string]::IsNullOrWhiteSpace($ListItemText)) {
        $ListItemText = $CompletionText
    }

    [System.Management.Automation.CompletionResult]::new(
        $CompletionText,
        $ListItemText,
        $ResultType,
        $ToolTip
    )
}

function Test-CmdStartsWith {
    param(
        [string]$Candidate,
        [string]$Prefix
    )

    [string]::IsNullOrEmpty($Prefix) -or $Candidate.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-CmdSwitchSpecs {
    @(
        [pscustomobject]@{ Token = '/A'; Description = 'Use ANSI output for internal command output redirected to a pipe or file.' }
        [pscustomobject]@{ Token = '/U'; Description = 'Use Unicode output for internal command output redirected to a pipe or file.' }
        [pscustomobject]@{ Token = '/Q'; Description = 'Turn echo off.' }
        [pscustomobject]@{ Token = '/D'; Description = 'Disable AutoRun command execution from the registry.' }
        [pscustomobject]@{ Token = '/S'; Description = 'Modify quote handling after /C or /K.' }
        [pscustomobject]@{ Token = '/C'; Description = 'Run the following command string, then terminate.' }
        [pscustomobject]@{ Token = '/K'; Description = 'Run the following command string and remain open.' }
        [pscustomobject]@{ Token = '/R'; Description = 'Compatibility alias for /C.' }
        [pscustomobject]@{ Token = '/X'; Description = 'Compatibility alias for /E:ON.' }
        [pscustomobject]@{ Token = '/Y'; Description = 'Compatibility alias for /E:OFF.' }
        [pscustomobject]@{ Token = '/E:ON'; Description = 'Enable command extensions.' }
        [pscustomobject]@{ Token = '/E:OFF'; Description = 'Disable command extensions.' }
        [pscustomobject]@{ Token = '/F:ON'; Description = 'Enable file and directory completion characters.' }
        [pscustomobject]@{ Token = '/F:OFF'; Description = 'Disable file and directory completion characters.' }
        [pscustomobject]@{ Token = '/V:ON'; Description = 'Enable delayed environment variable expansion.' }
        [pscustomobject]@{ Token = '/V:OFF'; Description = 'Disable delayed environment variable expansion.' }
        [pscustomobject]@{ Token = '/T:'; Description = 'Set initial foreground/background console colors.' }
        [pscustomobject]@{ Token = '/?'; Description = 'Display cmd.exe help.' }
    )
}

function Remove-CmdOuterQuotes {
    param([string]$Value)

    if ($null -eq $Value) {
        return ''
    }

    # PowerShell also reads U+2018..U+201E as quotes.
    $Value.Trim([char[]](@(34, 39) + @(0x2018..0x201E)))
}

function ConvertTo-CmdQuotedValue {
    # Bare when safe and no quote was typed; otherwise in the typed quote style (single by
    # default). Whitespace and argument-mode metacharacters (typographic quotes included)
    # end or split a bare word, a leading '@' or '#' starts a splat or a comment, and a
    # leading dash starts a parameter.
    param(
        [string]$Value,
        [string]$Quote = ''
    )

    if (-not $Quote) {
        if ($Value -notmatch '[\s{}();,|&<>''"`$\u2018-\u201E]' -and $Value -notmatch '^[@#\u2013-\u2015-]') {
            return $Value
        }

        $Quote = "'"
    }

    if ($Quote -eq "'") {
        return "'" + ($Value -replace '([''\u2018-\u201B])', '$1$1') + "'"
    }

    '"' + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + '"'
}

function Test-CmdLocalDirectory {
    # PATH entries naming a share (\\server\share, //server/share) or a mapped network drive
    # are rejected from the text and the drive type alone, before any filesystem call.
    param([string]$Directory)

    if ($Directory -match '^[\\/]{2}') {
        return $false
    }

    $fullPath = [System.IO.Path]::GetFullPath($Directory)
    if ($fullPath -notmatch '^[A-Za-z]:') {
        return $false
    }

    [System.IO.DriveInfo]::new($fullPath.Substring(0, 1)).DriveType -ne [System.IO.DriveType]::Network
}

function Test-CmdPathLike {
    param([string]$Value)

    $clean = Remove-CmdOuterQuotes -Value $Value
    -not [string]::IsNullOrWhiteSpace($clean) -and $clean -match '^(?:\.{1,2}[\\/]|~[\\/]|[A-Za-z]:[\\/]|\\\\|[\\/])'
}

function Test-CmdLocalTypedPath {
    # True when the folder part of a typed word (through its last '\', '/' or ':', else the
    # current location) resolves, as text, to a local FileSystem location. A UNC folder in
    # either spelling (\\ or //, also after FileSystem::), a mapped network drive and a
    # non-FileSystem provider are ruled out before any provider call could reach them.
    param([string]$Value)

    $clean = Remove-CmdOuterQuotes -Value $Value
    $folder = $clean.Substring(0, $clean.LastIndexOfAny([char[]]'\/:') + 1)
    if (-not $folder) {
        $folder = '.'
    }

    if ($folder -match '^[\\/]{2}') {
        return $false
    }

    $provider = $null
    $drive = $null
    $errorCountBefore = $Error.Count
    try {
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($folder, [ref]$provider, [ref]$drive)
    } catch {
        # An unknown drive is an expected miss while completing, not a fault to leave in $Error.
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

function Get-CmdPathCompletions {
    param([string]$InputPath)

    # Only a local folder is enumerated.
    if (-not (Test-CmdLocalTypedPath -Value $InputPath)) {
        return
    }

    $results = [System.Collections.Generic.List[System.Management.Automation.CompletionResult]]::new()
    foreach ($item in [System.Management.Automation.CompletionCompleters]::CompleteFilename($InputPath)) {
        $results.Add([System.Management.Automation.CompletionResult]::new(
            $item.CompletionText,
            $item.CompletionText,
            $item.ResultType,
            $item.ToolTip
        ))
    }

    $results
}

function Get-CmdArgumentTokens {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in $CommandAst.CommandElements | Select-Object -Skip 1) {
        if ($element.Extent.EndOffset -lt $CursorPosition) {
            if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                $element.Value
            } else {
                $element.Extent.Text
            }
        }
    }
}

function Get-CmdColorTable {
    # The digit table printed by COLOR /?; /T:fg takes either one digit (foreground)
    # or two (background then foreground).
    [ordered]@{
        '0' = 'Black';  '1' = 'Blue';         '2' = 'Green';        '3' = 'Aqua'
        '4' = 'Red';    '5' = 'Purple';       '6' = 'Yellow';       '7' = 'White'
        '8' = 'Gray';   '9' = 'Light Blue';   'A' = 'Light Green';  'B' = 'Light Aqua'
        'C' = 'Light Red'; 'D' = 'Light Purple'; 'E' = 'Light Yellow'; 'F' = 'Bright White'
    }
}

function Get-CmdColorCompletion {
    param([string]$TypedValue)

    $names = Get-CmdColorTable
    if ([string]::IsNullOrEmpty($TypedValue)) {
        foreach ($digit in $names.Keys) {
            New-CmdCompletionResult -CompletionText ('/T:' + $digit) -ToolTip ('Foreground ' + $names[$digit] + ' (add a second digit for background/foreground).') -ResultType 'ParameterName'
        }

        return
    }

    $first = $TypedValue.Substring(0, 1).ToUpperInvariant()
    if (-not $names.Contains($first)) {
        return
    }

    if ($TypedValue.Length -eq 1) {
        New-CmdCompletionResult -CompletionText ('/T:' + $first) -ToolTip ('Foreground ' + $names[$first] + '.') -ResultType 'ParameterName'
    }

    $second = if ($TypedValue.Length -ge 2) { $TypedValue.Substring(1, 1).ToUpperInvariant() } else { '' }
    foreach ($digit in $names.Keys) {
        if ($second -and -not $digit.StartsWith($second)) {
            continue
        }

        New-CmdCompletionResult -CompletionText ('/T:' + $first + $digit) -ToolTip ($names[$digit] + ' on ' + $names[$first] + '.') -ResultType 'ParameterName'
    }
}

function Get-CmdInternalCommands {
    @(
        'ASSOC', 'BREAK', 'CALL', 'CD', 'CHCP', 'CHDIR', 'CLS', 'COLOR', 'COPY', 'DATE',
        'DEL', 'DIR', 'DPATH', 'ECHO', 'ENDLOCAL', 'ERASE', 'EXIT', 'FOR', 'FTYPE', 'GOTO',
        'IF', 'KEYS', 'MD', 'MKDIR', 'MKLINK', 'MOVE', 'PATH', 'PAUSE', 'POPD', 'PROMPT', 'PUSHD',
        'RD', 'REM', 'REN', 'RENAME', 'RMDIR', 'SET', 'SETLOCAL', 'SHIFT',
        'START', 'TIME', 'TITLE', 'TYPE', 'VER', 'VERIFY', 'VOL'
    )
}

function Get-CmdPathCommandList {
    # Applications (%PATHEXT%) and PowerShell scripts (.ps1) on %PATH%, first match in
    # PATH order winning, sorted by name. Cached per PATH/PATHEXT value with a short TTL
    # so files installed into an existing PATH directory still show up.
    $cache = $script:CmdPathCommandCache
    $key = [string]$env:PATH + '|' + [string]$env:PATHEXT
    if ($cache.Key -ceq $key -and $cache.Expires -gt [System.Environment]::TickCount64) {
        return $cache.Commands
    }

    $extensions = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($extension in @(([string]$env:PATHEXT).Split(';')) + '.ps1') {
        if (-not [string]::IsNullOrWhiteSpace($extension)) {
            [void]$extensions.Add($extension.Trim())
        }
    }

    $options = [System.IO.EnumerationOptions]::new()
    $options.AttributesToSkip = [System.IO.FileAttributes]::None
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $commands = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in ([string]$env:PATH).Split(';')) {
        $directory = [System.Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"'))
        if ([string]::IsNullOrWhiteSpace($directory) -or -not (Test-CmdLocalDirectory -Directory $directory) -or -not [System.IO.Directory]::Exists($directory)) {
            continue
        }

        foreach ($file in [System.IO.Directory]::EnumerateFiles($directory, '*', $options)) {
            $name = [System.IO.Path]::GetFileName($file)
            if ($extensions.Contains([System.IO.Path]::GetExtension($name)) -and $seen.Add($name)) {
                $commands.Add([pscustomobject]@{ Name = $name; Source = $file })
            }
        }
    }

    $cache.Commands = @($commands | Sort-Object -Property Name)
    $cache.Key = $key
    $cache.Expires = [System.Environment]::TickCount64 + 60000
    $cache.Commands
}

function Get-CmdCommandCompletions {
    param([string]$CurrentWord)

    # A quoted tail word ('cmd /c "dir') is matched without its quotes and the
    # completion keeps that quote style; an unquoted name that needs quoting is
    # single-quoted, so each candidate stays one literal argument.
    $quote = if ($CurrentWord -match '^[''"]') { $CurrentWord.Substring(0, 1) } else { '' }
    $cleanWord = Remove-CmdOuterQuotes -Value $CurrentWord

    foreach ($command in Get-CmdInternalCommands) {
        if (Test-CmdStartsWith -Candidate $command -Prefix $cleanWord) {
            New-CmdCompletionResult -CompletionText (ConvertTo-CmdQuotedValue -Value $command -Quote $quote) -ListItemText $command -ToolTip 'cmd.exe internal command.'
        }
    }

    if (Test-CmdPathLike -Value $CurrentWord) {
        foreach ($item in Get-CmdPathCompletions -InputPath $CurrentWord) {
            $item
        }
    }

    foreach ($command in @(Get-CmdPathCommandList | Where-Object { $_.Name.StartsWith($cleanWord, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 30)) {
        New-CmdCompletionResult -CompletionText (ConvertTo-CmdQuotedValue -Value $command.Name -Quote $quote) -ListItemText $command.Name -ToolTip $command.Source
    }

    if ([string]::IsNullOrWhiteSpace($CurrentWord)) {
        # Bare <command> would be redirection; the placeholder is inserted as a quoted literal.
        New-CmdCompletionResult -CompletionText "'<command>'" -ListItemText '<command>' -ToolTip 'Command string passed to cmd.exe.'
    }
}

function Get-CmdCommandTailState {
    param([string[]]$TokensBeforeCurrent)

    # Everything after /C, /K or /R is the command string: its first word is the
    # command, the rest are that command's own arguments.
    $active = $false
    $tailWordCount = 0
    foreach ($token in $TokensBeforeCurrent) {
        if ($active) {
            $tailWordCount++
            continue
        }

        if ($token.Equals('/C', [System.StringComparison]::OrdinalIgnoreCase) -or
            $token.Equals('/K', [System.StringComparison]::OrdinalIgnoreCase) -or
            $token.Equals('/R', [System.StringComparison]::OrdinalIgnoreCase)) {
            $active = $true
        }
    }

    [pscustomobject]@{
        Active        = $active
        TailWordCount = $tailWordCount
    }
}

function Get-CmdCommandArgumentCompletion {
    param([string]$CurrentWord)

    if ([string]::IsNullOrWhiteSpace($CurrentWord)) {
        return @(New-CmdCompletionResult -CompletionText "'<argument>'" -ListItemText '<argument>' -ToolTip 'Argument for the command run by cmd.exe.')
    }

    if ($CurrentWord.StartsWith('/')) {
        # A slash here belongs to the inner command's switches, which this
        # completer does not model; keep the typed text rather than offering
        # filesystem roots for it.
        return @(New-CmdCompletionResult -CompletionText $CurrentWord -ListItemText '<switch>' -ToolTip 'Switch of the command run by cmd.exe; see that command''s /? help.')
    }

    if (Test-CmdPathLike -Value $CurrentWord) {
        return @(Get-CmdPathCompletions -InputPath $CurrentWord)
    }

    @()
}

function Get-CmdSwitchCompletions {
    param([string]$CurrentWord)

    if ($CurrentWord -match '^/(?<name>[EFV]):(?<value>.*)$') {
        $prefix = '/' + $Matches.name + ':'
        foreach ($value in @('ON', 'OFF')) {
            $completionText = "$prefix$value"
            if (Test-CmdStartsWith -Candidate $completionText -Prefix $CurrentWord) {
                New-CmdCompletionResult -CompletionText $completionText -ToolTip "$prefix$value" -ResultType 'ParameterName'
            }
        }

        return
    }

    if ($CurrentWord -match '^(?i)/T:(?<value>.*)$') {
        Get-CmdColorCompletion -TypedValue $Matches.value
        return
    }

    foreach ($spec in Get-CmdSwitchSpecs) {
        if (Test-CmdStartsWith -Candidate $spec.Token -Prefix $CurrentWord) {
            New-CmdCompletionResult -CompletionText $spec.Token -ToolTip $spec.Description -ResultType 'ParameterName'
        }
    }
}

function Complete-Cmd {
    param(
        [string]$WordToComplete,
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $currentWord = if ($null -eq $WordToComplete) { '' } else { $WordToComplete }
    $tokensBeforeCurrent = @(Get-CmdArgumentTokens -CommandAst $CommandAst -CursorPosition $CursorPosition)

    $tailState = Get-CmdCommandTailState -TokensBeforeCurrent $tokensBeforeCurrent
    $results = @(
        if ($tailState.Active) {
            if ($tailState.TailWordCount -eq 0) {
                Get-CmdCommandCompletions -CurrentWord $currentWord
            } else {
                Get-CmdCommandArgumentCompletion -CurrentWord $currentWord
            }
        } elseif (-not [string]::IsNullOrEmpty($currentWord) -and $currentWord.StartsWith('/')) {
            Get-CmdSwitchCompletions -CurrentWord $currentWord
        } elseif (Test-CmdPathLike -Value $currentWord) {
            Get-CmdPathCompletions -InputPath $currentWord
        } elseif ([string]::IsNullOrWhiteSpace($currentWord)) {
            Get-CmdSwitchCompletions -CurrentWord $currentWord
        } else {
            Get-CmdCommandCompletions -CurrentWord $currentWord
        }
    )

    # With no candidate PowerShell would retry the word as a file path. A word whose folder is a
    # share (\\host\share, //host/share, FileSystem::\\host\share), a mapped network drive or
    # another provider gets $null instead, a handled no-result, so that location is not listed.
    if ($results.Count -eq 0 -and -not (Test-CmdLocalTypedPath -Value $currentWord)) {
        return $null
    }

    $results
}
}

Register-ArgumentCompleter -Native -CommandName @('cmd', 'cmd.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Cmd -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
