# where.exe tab completion for PowerShell
# Static switch catalog seeded from the documented where.exe /? surface, enriched from live help.
# Usage: . .\where_completer.ps1
# Note: PowerShell's built-in "where" alias resolves to Where-Object, so completion needs the where.exe spelling.

Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name WhereCompletionCatalog -Scope Script -ErrorAction Ignore)) {
    $script:WhereCompletionCatalog = @{
        Initialized     = $false
        Switches        = @()
        PathOptions     = @('/R')
        ExecutablePath  = $null
        Executables     = @()
    }
}

function Get-WhereStaticSwitchTable {
    @(
        [pscustomobject]@{ Token = '/R'; Description = 'Recursively searches and displays the files that match the given pattern starting from the specified directory.' }
        [pscustomobject]@{ Token = '/Q'; Description = 'Returns only the exit code, without displaying the list of matched files. (Quiet mode)' }
        [pscustomobject]@{ Token = '/F'; Description = 'Displays the matched filename in double quotes.' }
        [pscustomobject]@{ Token = '/T'; Description = 'Displays the file size, last modified date and time for all matched files.' }
        [pscustomobject]@{ Token = '/?'; Description = 'Displays this help message.' }
    )
}

function Invoke-WhereHelpText {
    if (-not (Get-Command -Name where.exe -CommandType Application -ErrorAction SilentlyContinue)) {
        return @()
    }

    try {
        @($null | & where.exe '/?' 2>$null)
    } catch {
        @()
    }
}

function Get-WhereSwitchTokensFromLines {
    param([string[]]$Lines)

    $tokens = foreach ($line in @($Lines)) {
        foreach ($match in [regex]::Matches($line, '(?<!\w)(/(?:\?|[A-Za-z][A-Za-z0-9]*):?)(?=[\s\]\}\|,]|$|<)')) {
            $match.Groups[1].Value
        }
    }

    @($tokens | Sort-Object -Unique)
}

function New-WhereCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType,
        [string]$ToolTip,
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

function Get-WhereCurrentToken {
    param(
        [string]$Line,
        [int]$CursorPosition,
        [string]$Fallback
    )

    if ([string]::IsNullOrWhiteSpace($Line)) {
        return $Fallback
    }

    if ($CursorPosition -gt $Line.Length) {
        return ''
    }

    $safeCursor = [Math]::Min([Math]::Max($CursorPosition, 0), $Line.Length)
    $prefix = $Line.Substring(0, $safeCursor)
    if ($prefix -match '\s$') {
        return ''
    }

    $parts = @([regex]::Matches($prefix, '"[^"]*"?|\S+') | ForEach-Object { $_.Value })
    if ($parts.Count -gt 0) {
        return $parts[-1]
    }

    $Fallback
}

function Get-WhereExpectedValueOption {
    param([string[]]$TokensBeforeCurrent)

    if (-not $TokensBeforeCurrent -or $TokensBeforeCurrent.Count -eq 0) {
        return $null
    }

    $lastToken = $TokensBeforeCurrent[$TokensBeforeCurrent.Count - 1]
    if ($lastToken.Equals('/R', [System.StringComparison]::OrdinalIgnoreCase)) {
        return '/R'
    }

    $null
}

function Get-WhereTypedQuote {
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

function ConvertFrom-WhereTypedWord {
    # The value of a typed word: the tokenizer drops its quotes and undoes that quote
    # style's escapes, even while the quote is unterminated. A bare word is kept as typed.
    param([string]$Value)

    if ([string]::IsNullOrEmpty($Value) -or -not (Get-WhereTypedQuote -Value $Value)) {
        return [string]$Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    if ($tokens.Count -gt 0 -and $tokens[0] -is [System.Management.Automation.Language.StringToken]) {
        return $tokens[0].Value
    }

    $Value.Substring(1)
}

function ConvertTo-WhereQuotedText {
    # Renders a discovered name as one literal PowerShell argument: bare only when it holds
    # no whitespace or argument-mode metacharacter (; | & $ ` # @ , ( ) { } < > quotes,
    # typographic quotes included), otherwise in the quote the user typed (single by
    # default). Inside single quotes every single-quote character is doubled; inside double
    # quotes ` " $ and the typographic double quotes are backtick-escaped, so nothing expands.
    param(
        [string]$Text,
        [string]$Quote = ''
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return $Text
    }

    if (-not $Quote) {
        if ($Text -notmatch '[\s{}();,|&<>''"`$@#\u2018-\u201E]' -and $Text -notmatch '^[-\u2013-\u2015]') {
            return $Text
        }

        $Quote = "'"
    }

    if ($Quote -eq "'") {
        return "'" + ($Text -replace '([''\u2018-\u201B])', '$1$1') + "'"
    }

    '"' + ($Text -replace '([`"$\u201C-\u201E])', '`$1') + '"'
}

function Test-WhereLocalDirectory {
    # PATH entries naming a share (\\server\share, //server/share) or a mapped network drive
    # are rejected from the text and the drive type alone, before any filesystem call.
    param([string]$Directory)

    if ($Directory -match '^[\\/]{2}') {
        return $false
    }

    try {
        $fullPath = [System.IO.Path]::GetFullPath($Directory)
    } catch {
        return $false
    }

    if ($fullPath -notmatch '^[A-Za-z]:') {
        return $false
    }

    [System.IO.DriveInfo]::new($fullPath.Substring(0, 1)).DriveType -ne [System.IO.DriveType]::Network
}

function Get-WherePathCompletions {
    # InputPath is the typed word left of the cursor and is matched as a prefix; TypedWord
    # is the whole word, kept unchanged when no directory matches.
    param(
        [string]$InputPath,
        [string]$TypedWord
    )

    # /R takes a directory; keep whatever prefix the user typed (relative stays relative, C:\ stays C:\).
    $quote = Get-WhereTypedQuote -Value $InputPath
    $cleanInput = ConvertFrom-WhereTypedWord -Value $InputPath

    $separatorIndex = $cleanInput.LastIndexOfAny([char[]]@('\', '/'))
    if ($separatorIndex -ge 0) {
        $parentText = $cleanInput.Substring(0, $separatorIndex + 1)
        $leaf = $cleanInput.Substring($separatorIndex + 1)
    } else {
        $parentText = ''
        $leaf = $cleanInput
    }

    $parent = if ([string]::IsNullOrEmpty($parentText)) { '.' } else { $parentText }
    $pattern = [System.Management.Automation.WildcardPattern]::Escape($leaf) + '*'

    # Only a local filesystem parent is listed: a share or mapped network drive, typed or
    # reached through the current location, is rejected before any filesystem call.
    $provider = $null
    $drive = $null
    $parentPath = $null
    if ($parent -notmatch '^[\\/]{2}') {
        try {
            $parentPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($parent, [ref]$provider, [ref]$drive)
        } catch {
            $parentPath = $null
        }
    }

    $directories = @()
    if ($parentPath -and $provider.Name -eq 'FileSystem' -and (Test-WhereLocalDirectory -Directory $parentPath)) {
        $directories = @(Get-ChildItem -LiteralPath $parent -Directory -ErrorAction Ignore |
            Where-Object { $_.Name -like $pattern } |
            Sort-Object -Property Name)
    }

    if ($directories.Count -eq 0) {
        # <directory> is menu text only: accepting it keeps the typed word unchanged. An
        # empty slot gets no result.
        if (-not [string]::IsNullOrEmpty($TypedWord)) {
            New-WhereCompletionResult -CompletionText $TypedWord -ListItemText '<directory>' -ResultType 'ParameterValue' -ToolTip 'Directory to start the recursive search from.'
        }

        return
    }

    foreach ($directory in $directories) {
        $completionText = $parentText + $directory.Name + [System.IO.Path]::DirectorySeparatorChar
        New-WhereCompletionResult -CompletionText (ConvertTo-WhereQuotedText -Text $completionText -Quote $quote) -ListItemText $completionText -ResultType 'ParameterValue' -ToolTip $directory.FullName
    }
}

function Get-WherePathExtensionList {
    $extensions = @(([string]$env:PATHEXT).Split(';') |
        ForEach-Object { $_.Trim().ToLowerInvariant() } |
        Where-Object { $_ -match '^\.[a-z0-9]+$' })

    if ($extensions.Count -eq 0) {
        $extensions = @('.com', '.exe', '.bat', '.cmd')
    }

    $extensions
}

function Get-WhereExecutableNameList {
    # Names where.exe can resolve: files on %PATH% whose extension is in %PATHEXT%, cached per
    # PATH value (an empty list too). Network entries are skipped before any filesystem call.
    $pathValue = [string]$env:PATH
    if ($script:WhereCompletionCatalog.ExecutablePath -ceq $pathValue) {
        return $script:WhereCompletionCatalog.Executables
    }

    $extensions = Get-WherePathExtensionList
    $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in @($pathValue.Split(';'))) {
        $directory = [System.Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"'))
        if ([string]::IsNullOrWhiteSpace($directory) -or -not (Test-WhereLocalDirectory -Directory $directory) -or -not [System.IO.Directory]::Exists($directory)) {
            continue
        }

        try {
            foreach ($file in [System.IO.Directory]::EnumerateFiles($directory)) {
                $extension = [System.IO.Path]::GetExtension($file).ToLowerInvariant()
                if ($extensions -contains $extension) {
                    [void]$names.Add([System.IO.Path]::GetFileName($file))
                }
            }
        } catch {
            continue
        }
    }

    $script:WhereCompletionCatalog.Executables = @($names | Sort-Object)
    $script:WhereCompletionCatalog.ExecutablePath = $pathValue
    $script:WhereCompletionCatalog.Executables
}

function Get-WhereOperandCompletion {
    param([string]$CurrentWord)

    $cleanWord = ConvertFrom-WhereTypedWord -Value $CurrentWord
    $quote = Get-WhereTypedQuote -Value $CurrentWord

    # "$env:pattern", "path:pattern" and explicit paths are left to PowerShell's own completion.
    if ($cleanWord -match '[\\/:$]') {
        return @()
    }

    $results = New-Object System.Collections.Generic.List[object]

    # PATHEXT patterns plus *.dll, the pattern where.exe's own help uses as its example.
    foreach ($extension in @(Get-WherePathExtensionList) + @('.dll')) {
        $wildcard = '*' + $extension
        if ([string]::IsNullOrEmpty($cleanWord) -or $wildcard.StartsWith($cleanWord, [System.StringComparison]::OrdinalIgnoreCase)) {
            [void]$results.Add((New-WhereCompletionResult -CompletionText $wildcard -ResultType 'ParameterValue' -ToolTip "Every $extension file on the search path."))
        }
    }

    if (-not [string]::IsNullOrEmpty($cleanWord) -and -not $cleanWord.StartsWith('*')) {
        foreach ($name in Get-WhereExecutableNameList) {
            if ($name.StartsWith($cleanWord, [System.StringComparison]::OrdinalIgnoreCase)) {
                [void]$results.Add((New-WhereCompletionResult -CompletionText (ConvertTo-WhereQuotedText -Text $name -Quote $quote) -ListItemText $name -ResultType 'ParameterValue' -ToolTip 'Executable found on %PATH%.'))
            }
        }
    }

    @($results.ToArray())
}

function Initialize-WhereCompletion {
    if ($script:WhereCompletionCatalog.Initialized) {
        return
    }

    # The documented surface is always available; live help can only add to it.
    $switches = New-Object System.Collections.Generic.List[object]
    foreach ($switch in Get-WhereStaticSwitchTable) {
        [void]$switches.Add($switch)
    }

    foreach ($token in Get-WhereSwitchTokensFromLines -Lines (Invoke-WhereHelpText)) {
        $known = $false
        foreach ($switch in $switches) {
            if ($switch.Token.Equals($token, [System.StringComparison]::OrdinalIgnoreCase)) {
                $known = $true
                break
            }
        }

        if (-not $known) {
            [void]$switches.Add([pscustomobject]@{ Token = $token; Description = "where.exe switch $token" })
        }
    }

    $script:WhereCompletionCatalog.Switches = @($switches.ToArray())
    $script:WhereCompletionCatalog.Initialized = $true
}

function Get-WhereSwitchCompletion {
    param([string]$CurrentWord)

    $pattern = if ([string]::IsNullOrEmpty($CurrentWord)) { '*' } else { [System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*' }

    foreach ($switch in @($script:WhereCompletionCatalog.Switches)) {
        if ($switch.Token -like $pattern) {
            New-WhereCompletionResult -CompletionText $switch.Token -ResultType 'ParameterName' -ToolTip $switch.Description
        }
    }
}

function Complete-Where {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    Initialize-WhereCompletion

    $line = $commandAst.ToString()
    $currentWord = if ([string]::IsNullOrWhiteSpace($wordToComplete)) {
        Get-WhereCurrentToken -Line $line -CursorPosition ($cursorPosition - $commandAst.Extent.StartOffset) -Fallback $wordToComplete
    } else {
        $wordToComplete
    }

    # Settled words are the elements that end before the active word, located by extent;
    # a later pattern right of the cursor (`/R Te| *.exe`) never shifts the predecessor.
    $tokensBeforeCurrent = @(
        foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
            if ($element.Extent.EndOffset -lt $cursorPosition) {
                $element.Extent.Text
            }
        }
    )

    $expectedValueOption = Get-WhereExpectedValueOption -TokensBeforeCurrent $tokensBeforeCurrent
    if ($expectedValueOption -and ($script:WhereCompletionCatalog.PathOptions -contains $expectedValueOption)) {
        # PowerShell replaces the whole word under the cursor, so text kept unchanged is the
        # whole word, including any part right of the cursor.
        $typedWord = ''
        foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
            if ($element.Extent.StartOffset -lt $cursorPosition -and $cursorPosition -le $element.Extent.EndOffset) {
                $typedWord = $element.Extent.Text
            }
        }

        $directoryResults = @(Get-WherePathCompletions -InputPath $currentWord -TypedWord $typedWord)
        if ($directoryResults.Count -eq 0 -and $PSVersionTable.PSVersion -ge [version]'7.7') {
            # PowerShell 7.7+ reads a null result as "no completions" and skips its filename
            # fallback; older versions list files at an empty position.
            return $null
        }

        return $directoryResults
    }

    if (-not [string]::IsNullOrEmpty($currentWord) -and $currentWord.StartsWith('/')) {
        return @(Get-WhereSwitchCompletion -CurrentWord $currentWord)
    }

    if ([string]::IsNullOrWhiteSpace($currentWord)) {
        return @(Get-WhereSwitchCompletion -CurrentWord '') + @(Get-WhereOperandCompletion -CurrentWord '')
    }

    @(Get-WhereOperandCompletion -CurrentWord $currentWord)
}

# Register the completer for both where.exe and bare where.
# The built-in read-only alias named "where" still resolves to Where-Object,
# so the native completer only engages for bare where when that alias is absent.
Register-ArgumentCompleter -Native -CommandName @('where.exe', 'where') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-Where -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
