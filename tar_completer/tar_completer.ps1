# tar tab completion for PowerShell
# Provides mode-aware completion for whichever tar resolves first: the static bsdtar catalog for
# Windows' libarchive build, or a catalog parsed live from 'tar --help' for GNU tar.

Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name TarCompletionCatalog -Scope Script -ErrorAction Ignore)) {
    $script:TarCompletionCatalog = @{
        Initialized       = $false
        CommandName       = $null
        CommandPath       = $null
        Flavor            = $null
        AllModes          = @('c', 'r', 't', 'u', 'x')
        ModeEntries       = @()
        ModeByAlias       = @{}
        OptionEntries     = @()
        OptionByAlias     = @{}
        ShortOptionByChar = @{}
        ShortValueByChar  = @{}
        FormatValues      = @('ustar', 'pax', 'paxr', 'cpio', 'odc', 'newc', 'shar', 'shardump', 'gnutar', 'v7tar', 'bsdtar', 'mtree', 'zip', '7zip', 'iso9660', 'xar', 'raw', 'warc')
        BlockSizeHints    = @('1', '10', '20', '64', '128')
        StripCountHints   = @('1', '2', '3')
        CompressProgramHints = @('gzip', 'bzip2', 'xz', 'zstd', 'lz4', 'lzop')
        DefaultPatterns   = @('*', '*/*', '*.txt', '*.log')
        StandaloneEntries = @()
    }
}

if (-not (Get-Variable -Name TarArchiveMemberCache -Scope Script -ErrorAction Ignore)) {
    # Member names per archive, keyed by tar binary + archive path + size + write time; failures cache as empty.
    $script:TarArchiveMemberCache = @{}
}

function Resolve-TarCommandName {
    if ($script:TarCompletionCatalog.CommandName) {
        return $script:TarCompletionCatalog.CommandName
    }

    # A native executable only: a tar function, alias, tar.ps1, tar.cmd or tar.bat (the last
    # two are Applications to PowerShell too) is never started on Tab.
    $command = Get-Command -Name tar.exe, tar -CommandType Application -ErrorAction Ignore |
        Where-Object { $_.Extension -eq '.exe' -or -not $_.Extension } |
        Select-Object -First 1
    if ($command) {
        $script:TarCompletionCatalog.CommandName = $command.Name
        $script:TarCompletionCatalog.CommandPath = if ($command.Source) { $command.Source } else { $command.Name }
    }

    $script:TarCompletionCatalog.CommandName
}

function Read-TarProcessOutput {
    # Runs the resolved tar with stdin closed and reads its stdout bounded while reading: one
    # 5-second deadline, a fixed 1 MB buffer and -MaxLines lines; the child is killed as soon as
    # any limit is reached. Complete is true only when tar closed its output first.
    param(
        [string[]]$ArgumentList,
        [string]$WorkingDirectory,
        [int]$MaxLines = [int]::MaxValue
    )

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $script:TarCompletionCatalog.CommandPath
    if ($WorkingDirectory) {
        $startInfo.WorkingDirectory = $WorkingDirectory
    }

    foreach ($argument in $ArgumentList) {
        [void]$startInfo.ArgumentList.Add($argument)
    }

    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $bytes = [byte[]]::new(1MB)
    $length = 0
    $lineCount = 0
    $complete = $false
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $process = [System.Diagnostics.Process]::Start($startInfo)
    try {
        $process.StandardInput.Close()
        [void]$process.StandardError.BaseStream.CopyToAsync([System.IO.Stream]::Null)
        $stdout = $process.StandardOutput.BaseStream
        while ($length -lt $bytes.Length -and $lineCount -lt $MaxLines) {
            $read = $stdout.ReadAsync($bytes, $length, $bytes.Length - $length)
            if (-not $read.Wait([int][Math]::Max(0, 5000 - $clock.ElapsedMilliseconds))) {
                break
            }

            if ($read.Result -eq 0) {
                $complete = $true
                break
            }

            $index = $length
            $length += $read.Result
            while (($index = [Array]::IndexOf($bytes, [byte]10, $index, $length - $index)) -ge 0) {
                $lineCount++
                $index++
            }
        }

        if (-not $complete) {
            try { $process.Kill($true) } catch { Write-Debug -Message $_.Exception.Message }
        }
    } finally {
        $process.Dispose()
    }

    [pscustomobject]@{
        Text     = [System.Text.Encoding]::UTF8.GetString($bytes, 0, $length)
        Complete = $complete
    }
}

function Get-TarFlavor {
    # 'gnu' or 'bsdtar', decided once per session from the resolved binary's --version banner.
    if ($script:TarCompletionCatalog.Flavor) {
        return $script:TarCompletionCatalog.Flavor
    }

    if (-not (Resolve-TarCommandName)) {
        return $null
    }

    $banner = ''
    try {
        $banner = ((Read-TarProcessOutput -ArgumentList '--version' -MaxLines 1).Text -split '\r?\n')[0]
    } catch {
        Write-Debug "tar --version probe failed: $($_.Exception.Message)"
    }

    $script:TarCompletionCatalog.Flavor = if ($banner -match 'GNU tar') { 'gnu' } else { 'bsdtar' }
    $script:TarCompletionCatalog.Flavor
}

function Get-TarGnuValueKind {
    param(
        [string]$Placeholder,
        [string]$Canonical
    )

    switch -Regex ($Placeholder) {
        '^(ARCHIVE|FILE|MEMBER-NAME)$' { return 'ArchivePath' }
        '^DIR$' { return 'DirectoryPath' }
        '^(DATE|DATE-OR-FILE)$' { return 'DateTime' }
        '^(PATTERN|MASK)$' { return 'Pattern' }
        '^PROG$' { return 'CompressProgram' }
        '^FORMAT$' { return 'Format' }
        '^BLOCKS$' { return 'BlockSize' }
        '^NUMBER$' { return 'StripCount' }
        '^NAME$' { return 'Name' }
        '^(ORDER|METHOD|STYLE|CONTROL|TYPE)$' { return 'Enum:' + $Canonical }
        '^$' { return $null }
        default { return 'Text:' + $Placeholder }
    }
}

function Get-TarGnuEnumValueList {
    param(
        [string]$Placeholder,
        [string[]]$QuotingStyles
    )

    switch ($Placeholder) {
        'ORDER' { return @('none', 'name', 'inode') }
        'METHOD' { return @('replace', 'system') }
        'STYLE' { if ($QuotingStyles.Count -gt 0) { return @($QuotingStyles) } else { return @('literal', 'shell', 'shell-always', 'shell-escape', 'shell-escape-always', 'c', 'c-maybe', 'escape', 'locale', 'clocale') } }
        'CONTROL' { return @('none', 'off', 't', 'numbered', 'nil', 'existing', 'never', 'simple') }
        'TYPE' { return @('raw', 'seek') }
    }

    @()
}

function ConvertFrom-TarGnuHelp {
    # Parses GNU tar's --help into the same mode/option spec shape the static bsdtar catalog uses.
    param([string[]]$Lines)

    $modeSpecs = New-Object System.Collections.Generic.List[hashtable]
    $optionSpecs = New-Object System.Collections.Generic.List[hashtable]
    $formatValues = New-Object System.Collections.Generic.List[string]
    $quotingStyles = New-Object System.Collections.Generic.List[string]
    $section = ''
    $lastSpec = $null
    $inQuotingList = $false

    foreach ($line in @($Lines)) {
        if ($line -match '^ (?<section>[A-Z][A-Za-z ]+):\s*$') {
            $section = $Matches['section']
            $lastSpec = $null
            continue
        }

        if ($line -match '^Valid arguments for the --quoting-style option') {
            $inQuotingList = $true
            $lastSpec = $null
            continue
        }

        if ($inQuotingList) {
            if ($line -match '^\s{2}(?<style>[a-z][a-z-]*)\s*$') {
                $quotingStyles.Add($Matches['style'])
                continue
            }

            if (-not [string]::IsNullOrWhiteSpace($line)) {
                $inQuotingList = $false
            }
        }

        if ($section -eq 'Archive format selection' -and $line -match '^\s{4}(?<name>[a-z0-9]+)\s{2,}\S') {
            $formatValues.Add($Matches['name'])
            $lastSpec = $null
            continue
        }

        if ($line -match '^\s{2,6}(?<spec>-\S.*?)(?:\s{2,}(?<desc>\S.*))?\s*$') {
            $spec = $Matches['spec']
            $description = if ($Matches['desc']) { $Matches['desc'].Trim() } else { '' }
            # A few GNU lines (--exclude-caches-under, --ignore-command-error) leave only one space before the description.
            if ($spec -match '^(?<run>--?[A-Za-z?][A-Za-z0-9-]*(?:\[=[^\]]+\]|=[^\s,]+)?(?:,\s+--?[A-Za-z?][A-Za-z0-9-]*(?:\[=[^\]]+\]|=[^\s,]+)?)*)\s+(?<desc>\S.*)$') {
                $spec = $Matches['run']
                $description = $Matches['desc'].Trim()
            }
            $aliases = New-Object System.Collections.Generic.List[string]
            $shortName = $null
            $placeholder = ''
            $optionalValue = $false

            foreach ($part in ($spec -split ',\s+')) {
                if ($part -notmatch '^(?<token>--?[A-Za-z?][A-Za-z0-9-]*)(?<value>\[=[^\]]+\]|=\S+)?$') {
                    continue
                }

                $token = $Matches['token']
                $aliases.Add($token)
                if ($Matches['value']) {
                    $valueText = $Matches['value']
                    if ($valueText.StartsWith('[')) {
                        $optionalValue = $true
                        $valueText = $valueText.Substring(1).TrimEnd(']')
                    }
                    if (-not $placeholder) {
                        $placeholder = $valueText.TrimStart('=')
                    }
                }

                if ($token -match '^-([A-Za-z])$' -and -not $shortName) {
                    $shortName = $Matches[1]
                }
            }

            if ($aliases.Count -eq 0) {
                $lastSpec = $null
                continue
            }

            $canonical = if ($shortName) { '-' + $shortName } else { $aliases[0] }
            if ($section -eq 'Main operation mode') {
                $modeCanonical = if ($shortName) { $shortName } else { $aliases[0].TrimStart('-') }
                $lastSpec = @{ Canonical = $modeCanonical; Aliases = @($aliases.ToArray()); Description = $description }
                $modeSpecs.Add($lastSpec)
                continue
            }

            $lastSpec = @{
                Canonical   = $canonical
                Aliases     = @($aliases.ToArray())
                Modes       = @()
                Description = $description
                Placeholder = $placeholder
            }
            if ($shortName) {
                $lastSpec['ShortName'] = $shortName
            }

            $valueKind = Get-TarGnuValueKind -Placeholder $placeholder -Canonical $canonical
            if ($valueKind) {
                $lastSpec['ValueKind'] = $valueKind
                if ($optionalValue) {
                    $lastSpec['OptionalValue'] = $true
                }
            }

            if ($canonical -in @('--help', '--usage', '--version', '--show-defaults') -or $aliases -contains '--help') {
                $lastSpec['Standalone'] = $true
            }

            $optionSpecs.Add($lastSpec)
            continue
        }

        if ($null -ne $lastSpec -and $line -match '^\s{20,}(?<text>\S.*?)\s*$') {
            $lastSpec.Description = if ($lastSpec.Description) { $lastSpec.Description + ' ' + $Matches['text'] } else { $Matches['text'] }
            continue
        }

        $lastSpec = $null
    }

    foreach ($spec in $optionSpecs) {
        if ($spec.ContainsKey('ValueKind') -and $spec.ValueKind.StartsWith('Enum:')) {
            $spec['Values'] = @(Get-TarGnuEnumValueList -Placeholder $spec.Placeholder -QuotingStyles @($quotingStyles.ToArray()))
        }
    }

    [pscustomobject]@{
        ModeSpecs    = @($modeSpecs.ToArray())
        OptionSpecs  = @($optionSpecs.ToArray())
        FormatValues = @($formatValues.ToArray())
    }
}

function New-TarCompletionResult {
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

function Get-TarTypedQuote {
    # The quote character a typed word opens with (ASCII or typographic), or ''.
    param([string]$Value)

    if ($Value -match '^[''"\u2018-\u201E]') {
        return $Value.Substring(0, 1)
    }

    ''
}

function ConvertFrom-TarTypedWord {
    # The value of a typed word. A word opened with a quote (ASCII or typographic) is read by
    # the PowerShell tokenizer, which drops the quotes and undoes that quote style's escapes.
    param([string]$Value)

    if (-not (Get-TarTypedQuote -Value $Value)) {
        return $Value
    }

    $tokens = $null
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($Value, [ref]$tokens, [ref]$parseErrors)
    $tokens[0].Value
}

function ConvertTo-TarQuotedValue {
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

        $QuoteChar = if ($script:TarAvoidSingleQuote) { '"' } else { "'" }
    }

    if ($QuoteChar -match '^[''\u2018-\u201B]$') {
        return $QuoteChar + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $QuoteChar
    }

    $QuoteChar + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $QuoteChar
}

function Test-TarStartsWith {
    param(
        [string]$Value,
        [string]$Prefix
    )

    if ([string]::IsNullOrEmpty($Prefix)) {
        return $true
    }

    $Value.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-TarValueKind {
    param([object]$InputObject)

    if ($null -eq $InputObject) {
        return $null
    }

    $property = $InputObject.PSObject.Properties['ValueKind']
    if ($property) {
        return [string]$property.Value
    }

    $null
}

function Initialize-TarCompletionCatalog {
    if ($script:TarCompletionCatalog.Initialized) {
        return
    }

    $modeSpecs = @(
        @{ Canonical = 'c'; Aliases = @('-c', '--create'); Description = 'Create a new archive.' }
        @{ Canonical = 'r'; Aliases = @('-r', '--append'); Description = 'Append files to an existing archive.' }
        @{ Canonical = 't'; Aliases = @('-t', '--list'); Description = 'List archive contents.' }
        @{ Canonical = 'u'; Aliases = @('-u', '--update'); Description = 'Update archive entries that are newer on disk.' }
        @{ Canonical = 'x'; Aliases = @('-x', '--extract'); Description = 'Extract files from an archive.' }
    )

    $optionSpecs = @(
        @{
            Canonical   = '-b'
            Aliases     = @('-b', '--block-size')
            ShortName   = 'b'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Use the specified number of 512-byte records per I/O block.'
            ValueKind   = 'BlockSize'
        }
        @{
            Canonical   = '-f'
            Aliases     = @('-f', '--file')
            ShortName   = 'f'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Read the archive from or write the archive to the specified file.'
            ValueKind   = 'ArchivePath'
        }
        @{
            Canonical   = '-v'
            Aliases     = @('-v')
            ShortName   = 'v'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Operate verbosely.'
        }
        @{
            Canonical   = '-w'
            Aliases     = @('-w')
            ShortName   = 'w'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Interactively confirm each action.'
        }
        @{
            Canonical   = '-C'
            Aliases     = @('-C', '--cd', '--directory')
            ShortName   = 'C'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Change to a directory before processing later files or before extracting.'
            ValueKind   = 'DirectoryPath'
        }
        @{
            Canonical   = '-a'
            Aliases     = @('-a', '--auto-compress')
            ShortName   = 'a'
            Modes       = @('c', 'x')
            Description = 'Choose compression from the archive file suffix.'
        }
        @{
            Canonical   = '-z'
            Aliases     = @('-z', '--gzip', '--gunzip')
            ShortName   = 'z'
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with gzip (or read a gzip archive).'
        }
        @{
            Canonical   = '-j'
            Aliases     = @('-j', '-y', '--bzip', '--bzip2', '--bunzip2')
            ShortName   = 'j'
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with bzip2 (or read a bzip2 archive).'
        }
        @{
            Canonical   = '-J'
            Aliases     = @('-J', '--xz')
            ShortName   = 'J'
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with xz (or read an xz archive).'
        }
        @{
            Canonical   = '--lzma'
            Aliases     = @('--lzma')
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with lzma (or read an lzma archive).'
        }
        @{
            Canonical   = '--zstd'
            Aliases     = @('--zstd')
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with zstd (or read a zstd archive).'
        }
        @{
            Canonical   = '--lz4'
            Aliases     = @('--lz4')
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with lz4 (or read an lz4 archive).'
        }
        @{
            Canonical   = '--lzop'
            Aliases     = @('--lzop')
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with lzop (or read an lzop archive).'
        }
        @{
            Canonical   = '--lrzip'
            Aliases     = @('--lrzip')
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with lrzip (or read an lrzip archive).'
        }
        @{
            Canonical   = '-Z'
            Aliases     = @('-Z', '--compress', '--uncompress')
            ShortName   = 'Z'
            Modes       = @('c', 't', 'x')
            Description = 'Compress the archive with compress (or read a .Z archive).'
        }
        @{
            Canonical   = '--uuencode'
            Aliases     = @('--uuencode')
            Modes       = @('c', 't', 'x')
            Description = 'Filter the archive through uuencode.'
        }
        @{
            Canonical   = '--b64encode'
            Aliases     = @('--b64encode')
            Modes       = @('c', 't', 'x')
            Description = 'Filter the archive through base64 encoding.'
        }
        @{
            Canonical   = '-I'
            Aliases     = @('-I', '--use-compress-program')
            ShortName   = 'I'
            Modes       = @('c', 't', 'x')
            Description = 'Pipe the archive through an external compression program.'
            ValueKind   = 'CompressProgram'
        }
        @{
            Canonical   = '--format'
            Aliases     = @('--format')
            Modes       = @('c', 'r', 'u')
            Description = 'Select the archive format.'
            ValueKind   = 'Format'
        }
        @{
            Canonical   = '--posix'
            Aliases     = @('--posix')
            Modes       = @('c', 'r', 'u')
            Description = 'Synonym for --format pax.'
        }
        @{
            Canonical   = '--exclude'
            Aliases     = @('--exclude')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Skip files or archive entries that match a pattern.'
            ValueKind   = 'Pattern'
        }
        @{
            Canonical   = '--include'
            Aliases     = @('--include')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Process only files or archive entries that match a pattern.'
            ValueKind   = 'Pattern'
        }
        @{
            Canonical   = '-T'
            Aliases     = @('-T', '--files-from')
            ShortName   = 'T'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Read names to process from a file, one per line.'
            ValueKind   = 'ArchivePath'
        }
        @{
            Canonical   = '-X'
            Aliases     = @('-X', '--exclude-from')
            ShortName   = 'X'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Read exclusion patterns from a file, one per line.'
            ValueKind   = 'ArchivePath'
        }
        @{
            Canonical   = '--exclude-vcs'
            Aliases     = @('--exclude-vcs')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Skip version control system files and directories.'
        }
        @{
            Canonical   = '--null'
            Aliases     = @('--null')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Names read with -T are NUL-terminated instead of newline-terminated.'
        }
        @{
            Canonical   = '--mtime'
            Aliases     = @('--mtime')
            Modes       = @('c', 'r', 'u')
            Description = 'Set modification times for added files.'
            ValueKind   = 'DateTime'
        }
        @{
            Canonical   = '--clamp-mtime'
            Aliases     = @('--clamp-mtime')
            Modes       = @('c', 'r', 'u')
            Description = 'Only apply --mtime when a file is newer than the requested time.'
        }
        @{
            Canonical   = '--newer'
            Aliases     = @('--newer', '--newer-ctime')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Only include entries newer than the given date (ctime).'
            ValueKind   = 'DateTime'
        }
        @{
            Canonical   = '--newer-mtime'
            Aliases     = @('--newer-mtime')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Only include entries whose modification time is newer than the given date.'
            ValueKind   = 'DateTime'
        }
        @{
            Canonical   = '--newer-than'
            Aliases     = @('--newer-than', '--newer-ctime-than')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Only include entries newer than the given file.'
            ValueKind   = 'ArchivePath'
        }
        @{
            Canonical   = '--newer-mtime-than'
            Aliases     = @('--newer-mtime-than')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Only include entries modified more recently than the given file.'
            ValueKind   = 'ArchivePath'
        }
        @{
            Canonical   = '--older'
            Aliases     = @('--older', '--older-ctime')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Only include entries older than the given date (ctime).'
            ValueKind   = 'DateTime'
        }
        @{
            Canonical   = '--older-mtime'
            Aliases     = @('--older-mtime')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Only include entries whose modification time is older than the given date.'
            ValueKind   = 'DateTime'
        }
        @{
            Canonical   = '--older-than'
            Aliases     = @('--older-than', '--older-ctime-than')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Only include entries older than the given file.'
            ValueKind   = 'ArchivePath'
        }
        @{
            Canonical   = '--older-mtime-than'
            Aliases     = @('--older-mtime-than')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Only include entries modified less recently than the given file.'
            ValueKind   = 'ArchivePath'
        }
        @{
            Canonical   = '--strip-components'
            Aliases     = @('--strip-components')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Remove the given number of leading path elements from entry names.'
            ValueKind   = 'StripCount'
        }
        @{
            Canonical   = '-P'
            Aliases     = @('-P', '--absolute-paths', '--insecure')
            ShortName   = 'P'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Preserve absolute path names and .. components.'
        }
        @{
            Canonical   = '-n'
            Aliases     = @('-n', '--norecurse', '--no-recursion')
            ShortName   = 'n'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Do not recurse into directories.'
        }
        @{
            Canonical   = '-q'
            Aliases     = @('-q', '--fast-read')
            ShortName   = 'q'
            Modes       = @('t', 'x')
            Description = 'Stop after the first archive entry that matches each pattern.'
        }
        @{
            Canonical   = '-L'
            Aliases     = @('-L', '--dereference')
            ShortName   = 'L'
            Modes       = @('c', 'r', 'u')
            Description = 'Archive the target of symbolic links instead of the link itself.'
        }
        @{
            Canonical   = '-U'
            Aliases     = @('-U', '--unlink', '--unlink-first')
            ShortName   = 'U'
            Modes       = @('x')
            Description = 'Unlink files before creating them when extracting.'
        }
        @{
            Canonical   = '-B'
            Aliases     = @('-B', '--read-full-blocks')
            ShortName   = 'B'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Ignored for compatibility with other tar implementations.'
        }
        @{
            Canonical   = '-S'
            Aliases     = @('-S')
            ShortName   = 'S'
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Extract files as sparse files.'
        }
        @{
            Canonical   = '--one-file-system'
            Aliases     = @('--one-file-system')
            Modes       = @('c', 'r', 'u')
            Description = 'Do not cross mount points.'
        }
        @{
            Canonical   = '--ignore-zeros'
            Aliases     = @('--ignore-zeros')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Continue reading past zero blocks (concatenated archives).'
        }
        @{
            Canonical   = '--numeric-owner'
            Aliases     = @('--numeric-owner')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Use numeric user and group IDs instead of names.'
        }
        @{
            Canonical   = '--no-same-owner'
            Aliases     = @('--no-same-owner')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Do not restore file ownership when extracting.'
        }
        @{
            Canonical   = '--same-owner'
            Aliases     = @('--same-owner')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Restore file ownership when extracting.'
        }
        @{
            Canonical   = '--no-same-permissions'
            Aliases     = @('--no-same-permissions')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Do not restore full permissions when extracting.'
        }
        @{
            Canonical   = '--keep-newer-files'
            Aliases     = @('--keep-newer-files')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Do not overwrite existing files that are newer than the archive entry.'
        }
        @{
            Canonical   = '--safe-writes'
            Aliases     = @('--safe-writes')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Extract to a temporary file and rename it into place atomically.'
        }
        @{
            Canonical   = '--no-safe-writes'
            Aliases     = @('--no-safe-writes')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Do not use atomic writes when extracting.'
        }
        @{
            Canonical   = '--acls'
            Aliases     = @('--acls')
            Modes       = @('c', 'r', 'u', 'x')
            Description = 'Archive or extract POSIX.1e or NFSv4 ACLs.'
        }
        @{
            Canonical   = '--no-acls'
            Aliases     = @('--no-acls')
            Modes       = @('c', 'r', 'u', 'x')
            Description = 'Do not archive or extract ACLs.'
        }
        @{
            Canonical   = '--xattrs'
            Aliases     = @('--xattrs')
            Modes       = @('c', 'r', 'u', 'x')
            Description = 'Archive or extract extended file attributes.'
        }
        @{
            Canonical   = '--no-xattrs'
            Aliases     = @('--no-xattrs')
            Modes       = @('c', 'r', 'u', 'x')
            Description = 'Do not archive or extract extended file attributes.'
        }
        @{
            Canonical   = '--fflags'
            Aliases     = @('--fflags')
            Modes       = @('c', 'r', 'u', 'x')
            Description = 'Archive or extract platform-specific file flags.'
        }
        @{
            Canonical   = '--no-fflags'
            Aliases     = @('--no-fflags')
            Modes       = @('c', 'r', 'u', 'x')
            Description = 'Do not archive or extract platform-specific file flags.'
        }
        @{
            Canonical   = '--totals'
            Aliases     = @('--totals')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Print the total bytes written after the archive is created.'
        }
        @{
            Canonical   = '--uid'
            Aliases     = @('--uid')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Use the given user ID for archived or extracted entries.'
            ValueKind   = 'Id'
        }
        @{
            Canonical   = '--gid'
            Aliases     = @('--gid')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Use the given group ID for archived or extracted entries.'
            ValueKind   = 'Id'
        }
        @{
            Canonical   = '--uname'
            Aliases     = @('--uname')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Use the given user name for archived or extracted entries.'
            ValueKind   = 'Name'
        }
        @{
            Canonical   = '--gname'
            Aliases     = @('--gname')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Use the given group name for archived or extracted entries.'
            ValueKind   = 'Name'
        }
        @{
            Canonical   = '--owner'
            Aliases     = @('--owner')
            Modes       = @('c', 'r', 'u')
            Description = 'Override the owner (name or name:id) of added entries.'
            ValueKind   = 'Name'
        }
        @{
            Canonical   = '--group'
            Aliases     = @('--group')
            Modes       = @('c', 'r', 'u')
            Description = 'Override the group (name or name:id) of added entries.'
            ValueKind   = 'Name'
        }
        @{
            Canonical   = '--options'
            Aliases     = @('--options')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Pass module-specific options (module:key=value, comma separated).'
            ValueKind   = 'Options'
        }
        @{
            Canonical   = '--passphrase'
            Aliases     = @('--passphrase')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Passphrase for encrypted zip archives.'
            ValueKind   = 'Passphrase'
        }
        @{
            Canonical   = '--read-sparse'
            Aliases     = @('--read-sparse')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Read sparse file holes efficiently when archiving.'
        }
        @{
            Canonical   = '--no-read-sparse'
            Aliases     = @('--no-read-sparse')
            Modes       = $script:TarCompletionCatalog.AllModes
            Description = 'Read sparse files as regular files when archiving.'
        }
        @{
            Canonical   = '-k'
            Aliases     = @('-k', '--keep-old-files')
            ShortName   = 'k'
            Modes       = @('x')
            Description = 'Do not overwrite existing files when extracting.'
        }
        @{
            Canonical   = '-m'
            Aliases     = @('-m', '--modification-time')
            ShortName   = 'm'
            Modes       = @('x')
            Description = 'Do not restore modification times when extracting.'
        }
        @{
            Canonical   = '-O'
            Aliases     = @('-O', '--to-stdout')
            ShortName   = 'O'
            Modes       = @('t', 'x')
            Description = 'Write extracted entries to stdout instead of restoring them to disk.'
        }
        @{
            Canonical   = '-p'
            Aliases     = @('-p', '--preserve-permissions', '--same-permissions')
            ShortName   = 'p'
            Modes       = @('x')
            Description = 'Restore permissions, owner data, ACLs, and file flags when extracting.'
        }
        @{
            Canonical   = '-o'
            Aliases     = @('-o')
            ShortName   = 'o'
            Modes       = @('c', 'r', 'u', 'x')
            Description = 'Create: use the ustar format; extract: do not restore owner (--no-same-owner).'
        }
        @{
            Canonical   = '--help'
            Aliases     = @('--help')
            Modes       = $script:TarCompletionCatalog.AllModes
            Standalone  = $true
            Description = 'Show the bsdtar usage summary and exit.'
        }
        @{
            Canonical   = '--version'
            Aliases     = @('--version')
            Modes       = $script:TarCompletionCatalog.AllModes
            Standalone  = $true
            Description = 'Show the bsdtar and libarchive version and exit.'
        }
    )

    # GNU tar rejects roughly a third of the bsdtar catalog and adds four modes of its own, so its
    # catalog is parsed from the live --help instead; the static table stays the bsdtar model.
    if ((Get-TarFlavor) -eq 'gnu') {
        $helpLines = @()
        try {
            # A help text cut short by a limit is not parsed: the static catalog stays.
            $help = Read-TarProcessOutput -ArgumentList '--help'
            if ($help.Complete) {
                $helpLines = @(($help.Text -replace '\e\[[0-9;?]*[ -/]*[@-~]', '') -split '\r?\n')
            }
        } catch {
            Write-Debug "tar --help probe failed: $($_.Exception.Message)"
        }

        $parsed = ConvertFrom-TarGnuHelp -Lines $helpLines
        if ($parsed.OptionSpecs.Count -gt 0 -and $parsed.ModeSpecs.Count -gt 0) {
            $modeSpecs = $parsed.ModeSpecs
            $script:TarCompletionCatalog.AllModes = @($modeSpecs | ForEach-Object { $_.Canonical })
            $optionSpecs = @(
                foreach ($spec in $parsed.OptionSpecs) {
                    $spec.Modes = $script:TarCompletionCatalog.AllModes
                    $spec
                }
            )
            $script:TarCompletionCatalog.FormatValues = if ($parsed.FormatValues.Count -gt 0) { $parsed.FormatValues } else { @('gnu', 'oldgnu', 'pax', 'posix', 'ustar', 'v7') }
        }
    }

    $modeEntries = @()
    $modeByAlias = @{}
    foreach ($modeSpec in $modeSpecs) {
        foreach ($alias in $modeSpec.Aliases) {
            $modeEntries += [pscustomobject]@{
                Canonical      = $modeSpec.Canonical
                CompletionText = $alias
                Description    = $modeSpec.Description
            }
            $modeByAlias[$alias.ToLowerInvariant()] = $modeSpec.Canonical
        }
    }

    $optionEntries = @()
    $standaloneEntries = @()
    $optionByAlias = @{}
    $shortOptionByChar = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
    $shortValueByChar = New-Object 'System.Collections.Generic.Dictionary[string, object]' ([System.StringComparer]::Ordinal)
    foreach ($optionSpec in $optionSpecs) {
        $specObject = [pscustomobject]$optionSpec
        foreach ($alias in $specObject.Aliases) {
            $valueKind = Get-TarValueKind -InputObject $specObject
            $entry = [pscustomobject]@{
                Canonical      = $specObject.Canonical
                CompletionText = $alias
                Description    = $specObject.Description
                Modes          = @($specObject.Modes)
                ValueKind      = $valueKind
                OptionalValue  = [bool]($optionSpec.ContainsKey('OptionalValue') -and $optionSpec.OptionalValue)
                Values         = @(if ($optionSpec.ContainsKey('Values')) { $optionSpec.Values })
            }
            $optionEntries += $entry
            $optionByAlias[$alias.ToLowerInvariant()] = $entry
            if ($optionSpec.ContainsKey('Standalone')) {
                $standaloneEntries += $entry
            }
        }

        if ($specObject.PSObject.Properties.Name -contains 'ShortName') {
            $shortName = [string]$specObject.ShortName
            if (-not [string]::IsNullOrWhiteSpace($shortName)) {
                $shortOptionByChar[$shortName] = $specObject
                if ($specObject.PSObject.Properties.Name -contains 'ValueKind') {
                    $shortValueByChar[$shortName] = $specObject
                }
            }
        }
    }

    $script:TarCompletionCatalog.ModeEntries = @($modeEntries)
    $script:TarCompletionCatalog.ModeByAlias = $modeByAlias
    $script:TarCompletionCatalog.OptionEntries = @($optionEntries)
    $script:TarCompletionCatalog.StandaloneEntries = @($standaloneEntries)
    $script:TarCompletionCatalog.OptionByAlias = $optionByAlias
    $script:TarCompletionCatalog.ShortOptionByChar = $shortOptionByChar
    $script:TarCompletionCatalog.ShortValueByChar = $shortValueByChar
    $script:TarCompletionCatalog.Initialized = $true
}

function Get-TarDateHintList {
    # Computed per completion so "today" stays today; only forms bsdtar's date parser accepts
    # (ISO 'T'-separated and round-trip timestamps are rejected with "bad date string").
    $now = Get-Date
    @(
        $now.ToString('yyyy-MM-dd')
        $now.ToString('yyyy-MM-dd HH:mm:ss')
        $now.AddDays(-1).ToString('yyyy-MM-dd')
        $now.AddDays(-7).ToString('yyyy-MM-dd')
        '2024-01-01'
        '2024-01-01 00:00:00'
        '@' + [System.DateTimeOffset]::new($now).ToUnixTimeSeconds()
    )
}

function Test-TarBareBundle {
    param(
        [string]$Token,
        [string]$KnownMode
    )

    if ([string]::IsNullOrWhiteSpace($Token) -or $Token.StartsWith('-', [System.StringComparison]::Ordinal)) {
        return $false
    }

    $mode = $KnownMode
    for ($index = 0; $index -lt $Token.Length; $index++) {
        $character = [string]$Token[$index]
        if ((-not $mode) -and $index -eq 0 -and $script:TarCompletionCatalog.AllModes -ccontains $character) {
            $mode = $character
            continue
        }

        if ($script:TarCompletionCatalog.ShortValueByChar.ContainsKey($character) -or $script:TarCompletionCatalog.ShortOptionByChar.ContainsKey($character)) {
            continue
        }

        return $false
    }

    $true
}

function Get-TarParsedTokenInfo {
    # -AllowBareBundle: the token is the first argument, the only place tar reads an old-style
    # bundle without a dash ('cvf').
    param(
        [string]$Token,
        [string]$KnownMode,
        [switch]$AllowBareBundle
    )

    $result = [ordered]@{
        Mode          = $KnownMode
        PendingValue  = $null
        PendingOption = $null
        ArchiveFile   = $null
        Directory     = $null
        IsPositional  = $true
    }

    if ([string]::IsNullOrWhiteSpace($Token)) {
        return [pscustomobject]$result
    }

    if ($Token.StartsWith('--', [System.StringComparison]::Ordinal)) {
        $match = [regex]::Match($Token, '^(--[^=]+)(?:=(.*))?$')
        if (-not $match.Success) {
            return [pscustomobject]$result
        }

        $name = $match.Groups[1].Value
        $lookup = $name.ToLowerInvariant()
        if ((-not $KnownMode) -and $script:TarCompletionCatalog.ModeByAlias.ContainsKey($lookup)) {
            $result.Mode = $script:TarCompletionCatalog.ModeByAlias[$lookup]
            $result.IsPositional = $false
            return [pscustomobject]$result
        }

        if ($script:TarCompletionCatalog.OptionByAlias.ContainsKey($lookup)) {
            $result.IsPositional = $false
            $option = $script:TarCompletionCatalog.OptionByAlias[$lookup]
            $valueKind = Get-TarValueKind -InputObject $option
            # An optional value (--occurrence[=NUMBER]) only ever arrives attached, never as the next token.
            if (-not [string]::IsNullOrWhiteSpace($valueKind) -and -not $match.Groups[2].Success -and -not $option.OptionalValue) {
                $result.PendingValue = $valueKind
                $result.PendingOption = $option.Canonical
            }

            if ($option.Canonical -ceq '-f' -and $match.Groups[2].Success) {
                $result.ArchiveFile = $match.Groups[2].Value
            }

            if ($option.Canonical -ceq '-C' -and $match.Groups[2].Success) {
                $result.Directory = $match.Groups[2].Value
            }

            return [pscustomobject]$result
        }

        return [pscustomobject]$result
    }

    if ($Token.StartsWith('-', [System.StringComparison]::Ordinal) -and -not $Token.StartsWith('--', [System.StringComparison]::Ordinal) -and $Token.Length -gt 1) {
        $result.IsPositional = $false
        $bundle = $Token.Substring(1)
        $mode = $KnownMode

        for ($index = 0; $index -lt $bundle.Length; $index++) {
            $character = [string]$bundle[$index]
            if ((-not $mode) -and $index -eq 0 -and $script:TarCompletionCatalog.AllModes -ccontains $character) {
                $mode = $character
                $result.Mode = $mode
                continue
            }

            if ($script:TarCompletionCatalog.ShortValueByChar.ContainsKey($character)) {
                $valueOption = $script:TarCompletionCatalog.ShortValueByChar[$character]
                if ($index -eq ($bundle.Length - 1)) {
                    $result.PendingValue = $valueOption.ValueKind
                    $result.PendingOption = $valueOption.Canonical
                }
                elseif ($valueOption.Canonical -ceq '-f') {
                    $result.ArchiveFile = $bundle.Substring($index + 1)
                }
                elseif ($valueOption.Canonical -ceq '-C') {
                    $result.Directory = $bundle.Substring($index + 1)
                }

                return [pscustomobject]$result
            }

            if ($script:TarCompletionCatalog.ShortOptionByChar.ContainsKey($character)) {
                continue
            }

            return [pscustomobject]$result
        }

        return [pscustomobject]$result
    }

    if ($AllowBareBundle -and (Test-TarBareBundle -Token $Token -KnownMode $KnownMode)) {
        $result.IsPositional = $false
        $bundle = $Token
        $mode = $KnownMode

        for ($index = 0; $index -lt $bundle.Length; $index++) {
            $character = [string]$bundle[$index]
            if ((-not $mode) -and $index -eq 0 -and $script:TarCompletionCatalog.AllModes -ccontains $character) {
                $mode = $character
                $result.Mode = $mode
                continue
            }

            if ($script:TarCompletionCatalog.ShortValueByChar.ContainsKey($character)) {
                if ($index -eq ($bundle.Length - 1)) {
                    $result.PendingValue = $script:TarCompletionCatalog.ShortValueByChar[$character].ValueKind
                    $result.PendingOption = $script:TarCompletionCatalog.ShortValueByChar[$character].Canonical
                }

                return [pscustomobject]$result
            }

            if ($script:TarCompletionCatalog.ShortOptionByChar.ContainsKey($character)) {
                continue
            }

            return [pscustomobject]$result
        }

        return [pscustomobject]$result
    }

    [pscustomobject]$result
}

function Join-TarDirectory {
    # A later -C is relative to the directory an earlier -C selected.
    param(
        [string]$Base,
        [string]$Directory
    )

    if ($Base -and -not [System.IO.Path]::IsPathRooted($Directory)) {
        return [System.IO.Path]::Combine($Base, $Directory)
    }

    $Directory
}

function Get-TarCompletionState {
    # $Tokens are the decoded values of the settled arguments.
    param([string[]]$Tokens)

    $state = [ordered]@{
        Mode             = $null
        PendingValue     = $null
        OptionTerminated = $false
        ArchiveFile      = $null
        Directory        = $null
        Positionals      = @()
    }

    $pendingOption = $null
    $positionals = New-Object System.Collections.Generic.List[string]
    $isFirst = $true
    foreach ($token in $Tokens) {
        $allowBareBundle = $isFirst
        $isFirst = $false
        if ($state.PendingValue) {
            if ($pendingOption -ceq '-f') {
                $state.ArchiveFile = $token
            }
            elseif ($pendingOption -ceq '-C') {
                $state.Directory = Join-TarDirectory -Base $state.Directory -Directory $token
            }

            $state.PendingValue = $null
            continue
        }

        if ($state.OptionTerminated) {
            $positionals.Add($token)
            continue
        }

        if ($token -eq '--') {
            $state.OptionTerminated = $true
            continue
        }

        $parsed = Get-TarParsedTokenInfo -Token $token -KnownMode $state.Mode -AllowBareBundle:$allowBareBundle
        if ($parsed.Mode) {
            $state.Mode = $parsed.Mode
        }

        if ($parsed.ArchiveFile) {
            $state.ArchiveFile = $parsed.ArchiveFile
        }

        if ($parsed.Directory) {
            $state.Directory = Join-TarDirectory -Base $state.Directory -Directory $parsed.Directory
        }

        if ($parsed.PendingValue) {
            $state.PendingValue = $parsed.PendingValue
            $pendingOption = $parsed.PendingOption
            continue
        }

        if ($parsed.IsPositional) {
            $positionals.Add($token)
        }
    }

    $state.Positionals = @($positionals)
    [pscustomobject]$state
}

function Get-TarCurrentValueContext {
    param(
        [string]$Token,
        [string]$KnownMode,
        [switch]$AllowBareBundle
    )

    if ([string]::IsNullOrWhiteSpace($Token)) {
        return $null
    }

    if ($Token.StartsWith('--', [System.StringComparison]::Ordinal)) {
        $match = [regex]::Match($Token, '^(--[^=]+)=(.*)$')
        if (-not $match.Success) {
            return $null
        }

        $lookup = $match.Groups[1].Value.ToLowerInvariant()
        if (-not $script:TarCompletionCatalog.OptionByAlias.ContainsKey($lookup)) {
            return $null
        }

        $option = $script:TarCompletionCatalog.OptionByAlias[$lookup]
        $valueKind = Get-TarValueKind -InputObject $option
        if ([string]::IsNullOrWhiteSpace($valueKind)) {
            return $null
        }

        return [pscustomobject]@{
            ValueKind    = $valueKind
            Prefix       = $match.Groups[1].Value + '='
            CurrentValue = $match.Groups[2].Value
            Mode         = $KnownMode
        }
    }

    if ($Token.StartsWith('-', [System.StringComparison]::Ordinal) -and -not $Token.StartsWith('--', [System.StringComparison]::Ordinal) -and $Token.Length -gt 1) {
        $bundle = $Token.Substring(1)
        $mode = $KnownMode

        for ($index = 0; $index -lt $bundle.Length; $index++) {
            $character = [string]$bundle[$index]
            if ((-not $mode) -and $index -eq 0 -and $script:TarCompletionCatalog.AllModes -ccontains $character) {
                $mode = $character
                continue
            }

            if (-not $script:TarCompletionCatalog.ShortValueByChar.ContainsKey($character)) {
                if ($script:TarCompletionCatalog.ShortOptionByChar.ContainsKey($character)) {
                    continue
                }

                return $null
            }

            $currentValue = ''
            if ($index -lt ($bundle.Length - 1)) {
                $currentValue = $bundle.Substring($index + 1)
            }

            return [pscustomobject]@{
                ValueKind    = $script:TarCompletionCatalog.ShortValueByChar[$character].ValueKind
                Prefix       = '-' + $bundle.Substring(0, $index + 1)
                CurrentValue = $currentValue
                Mode         = $mode
            }
        }
    }

    if ($AllowBareBundle -and (Test-TarBareBundle -Token $Token -KnownMode $KnownMode)) {
        $bundle = $Token
        $mode = $KnownMode

        for ($index = 0; $index -lt $bundle.Length; $index++) {
            $character = [string]$bundle[$index]
            if ((-not $mode) -and $index -eq 0 -and $script:TarCompletionCatalog.AllModes -ccontains $character) {
                $mode = $character
                continue
            }

            if (-not $script:TarCompletionCatalog.ShortValueByChar.ContainsKey($character)) {
                if ($script:TarCompletionCatalog.ShortOptionByChar.ContainsKey($character)) {
                    continue
                }

                return $null
            }

            $currentValue = ''
            if ($index -lt ($bundle.Length - 1)) {
                $currentValue = $bundle.Substring($index + 1)
            }

            return [pscustomobject]@{
                ValueKind    = $script:TarCompletionCatalog.ShortValueByChar[$character].ValueKind
                Prefix       = $bundle.Substring(0, $index + 1)
                CurrentValue = $currentValue
                Mode         = $mode
            }
        }
    }

    $null
}

function Get-TarModeCompletionResults {
    param([string]$CurrentValue)

    foreach ($entry in $script:TarCompletionCatalog.ModeEntries) {
        if (Test-TarStartsWith -Value $entry.CompletionText -Prefix $CurrentValue) {
            New-TarCompletionResult -CompletionText $entry.CompletionText -ResultType 'ParameterName' -ToolTip $entry.Description
        }
    }
}

function Get-TarOptionCompletionResults {
    param(
        [string]$Mode,
        [string]$CurrentValue
    )

    foreach ($entry in $script:TarCompletionCatalog.OptionEntries) {
        if (($entry.Modes -contains $Mode) -and (Test-TarStartsWith -Value $entry.CompletionText -Prefix $CurrentValue)) {
            New-TarCompletionResult -CompletionText $entry.CompletionText -ResultType 'ParameterName' -ToolTip $entry.Description
        }
    }
}

function Get-TarSimpleValueResults {
    param(
        [string[]]$Values,
        [string]$CurrentValue,
        [string]$ToolTipPrefix,
        [string]$Prefix
    )

    $quoteChar = Get-TarTypedQuote -Value $CurrentValue
    $cleanCurrent = ConvertFrom-TarTypedWord -Value $CurrentValue
    foreach ($value in ($Values | Sort-Object -Unique)) {
        # A placeholder such as <name> is menu text only: on an empty slot accepting it inserts
        # an empty quoted argument to fill in, so the metasyntax never reaches the command line.
        $isPlaceholder = $value -match '^<.+>$'
        if ($isPlaceholder -and -not [string]::IsNullOrEmpty($cleanCurrent)) {
            continue
        }

        if (Test-TarStartsWith -Value $value -Prefix $cleanCurrent) {
            $completionText = if ($isPlaceholder) {
                $emptyQuote = if ($quoteChar) { $quoteChar } elseif ($script:TarAvoidSingleQuote) { '"' } else { "'" }
                $emptyQuote + $emptyQuote
            } else {
                ConvertTo-TarQuotedValue -Value $value -QuoteChar $quoteChar
            }

            if ($Prefix) {
                $completionText = $Prefix + $completionText
            }

            $toolTip = if ([string]::IsNullOrWhiteSpace($ToolTipPrefix)) { $value } else { $ToolTipPrefix + ': ' + $value }
            $listText = if ($isPlaceholder) { $value } else { $completionText }
            New-TarCompletionResult -CompletionText $completionText -ListItemText $listText -ResultType 'ParameterValue' -ToolTip $toolTip
        }
    }
}

function Test-TarLocalDirectory {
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

function Get-TarPathCompletionResults {
    # -BaseDirectory: the directory a settled -C selected; a relative typed path is looked up
    # there (the shell location is not changed) and still inserted as typed. A base that is not
    # a local filesystem directory is never enumerated. An empty result under a base is settled
    # by Complete-Tar, which keeps the typed word. EchoText is the whole word PowerShell
    # replaces (Prefix and CurrentValue are cut at the cursor), so an echo keeps what follows
    # the cursor.
    param(
        [string]$CurrentValue,
        [string]$Prefix,
        [string]$ValuePrefix = '',
        [switch]$DirectoryOnly,
        [string]$ToolTipPrefix = 'Path',
        [string]$BaseDirectory,
        [string]$EchoText
    )

    # $Prefix stays outside the quotes (--file='a b'); $ValuePrefix goes inside them ('@a b'),
    # since a bare @ starts a splat.
    $quoteChar = Get-TarTypedQuote -Value $CurrentValue
    $pathText = (ConvertFrom-TarTypedWord -Value $CurrentValue).Substring($ValuePrefix.Length)
    # The typed directory part is kept verbatim (.\ ./ ..\ and the typed separators), so
    # accepting a candidate never deletes typed text.
    if ($pathText -match '^[A-Za-z]:$') {
        $parentText = $pathText + '\'
        $leaf = ''
    }
    else {
        $separatorIndex = $pathText.LastIndexOfAny([char[]]'\/')
        $parentText = $pathText.Substring(0, $separatorIndex + 1)
        $leaf = $pathText.Substring($separatorIndex + 1)
    }

    $searchBase = if ($parentText) { $parentText } else { '.' }
    if ($BaseDirectory -and -not [System.IO.Path]::IsPathRooted($parentText)) {
        if (-not (Test-TarLocalDirectory -Path $BaseDirectory)) {
            return
        }

        $searchBase = [System.IO.Path]::Combine($BaseDirectory, $parentText)
    }

    # Only a local file system directory is listed. A typed path that is not local (a UNC path
    # in either spelling included) keeps the typed word, so PowerShell's own file completion
    # does not retry the same location.
    if ($pathText -match '^[\\/]{2}' -or -not (Test-TarLocalDirectory -Path $searchBase)) {
        if ($CurrentValue) {
            New-TarCompletionResult -CompletionText $EchoText -ListItemText $EchoText -ResultType 'ParameterValue' -ToolTip $EchoText
        }

        return
    }

    $items = @(Get-ChildItem -LiteralPath $searchBase -ErrorAction Ignore |
            Sort-Object -Property @{ Expression = 'PSIsContainer'; Descending = $true }, Name)

    foreach ($item in $items) {
        if ($DirectoryOnly -and -not $item.PSIsContainer) {
            continue
        }

        if (-not (Test-TarStartsWith -Value $item.Name -Prefix $leaf)) {
            continue
        }

        $candidate = $parentText + $item.Name
        if (-not $parentText -and -not ($Prefix + $ValuePrefix) -and $item.Name -match '^[-\u2013-\u2015]') {
            # A word starting with a dash parses as a parameter; prefix .\ as PowerShell's file completion does.
            $candidate = '.' + [System.IO.Path]::DirectorySeparatorChar + $candidate
        }

        if ($item.PSIsContainer) {
            $candidate += [System.IO.Path]::DirectorySeparatorChar
        }

        $completionText = $Prefix + (ConvertTo-TarQuotedValue -Value ($ValuePrefix + $candidate) -QuoteChar $quoteChar)

        $toolTip = $ToolTipPrefix
        if ($item.PSIsContainer) {
            $toolTip += ' directory'
        }
        else {
            $toolTip += ' file'
        }

        New-TarCompletionResult -CompletionText $completionText -ListItemText $candidate -ResultType 'ProviderItem' -ToolTip $toolTip
    }
}

function Get-TarPatternCompletionResults {
    param(
        [string]$CurrentValue,
        [string]$Prefix,
        [string]$ToolTipPrefix = 'Pattern'
    )

    $quoteChar = Get-TarTypedQuote -Value $CurrentValue
    $cleanCurrent = ConvertFrom-TarTypedWord -Value $CurrentValue
    $suggestions = New-Object System.Collections.Generic.List[string]

    foreach ($defaultPattern in $script:TarCompletionCatalog.DefaultPatterns) {
        $suggestions.Add($defaultPattern)
    }

    if (-not [string]::IsNullOrWhiteSpace($cleanCurrent)) {
        $suggestions.Add($cleanCurrent)

        if ($cleanCurrent -notmatch '[\*\?\[]') {
            $suggestions.Add($cleanCurrent + '*')
            $suggestions.Add('*' + $cleanCurrent + '*')
            if ($cleanCurrent -notmatch '[/\\]$') {
                $suggestions.Add($cleanCurrent + '/*')
            }
        }
    }

    foreach ($value in ($suggestions | Sort-Object -Unique)) {
        if (Test-TarStartsWith -Value $value -Prefix $cleanCurrent) {
            $completionText = ConvertTo-TarQuotedValue -Value $value -QuoteChar $quoteChar
            if ($Prefix) {
                $completionText = $Prefix + $completionText
            }

            New-TarCompletionResult -CompletionText $completionText -ResultType 'ParameterValue' -ToolTip ($ToolTipPrefix + ': ' + $value)
        }
    }
}

function Invoke-TarValueCompletion {
    # -BaseDirectory: the directory earlier -C options selected; a later -C is relative to it,
    # while an archive path stays relative to the shell location.
    param(
        [string]$ValueKind,
        [string]$CurrentValue,
        [string]$Prefix,
        [string]$BaseDirectory,
        [string]$EchoText
    )

    switch ($ValueKind) {
        'ArchivePath' {
            Get-TarPathCompletionResults -CurrentValue $CurrentValue -Prefix $Prefix -ToolTipPrefix 'Archive path' -EchoText $EchoText
            break
        }
        'DirectoryPath' {
            Get-TarPathCompletionResults -CurrentValue $CurrentValue -Prefix $Prefix -DirectoryOnly -ToolTipPrefix 'Directory path' -BaseDirectory $BaseDirectory -EchoText $EchoText
            break
        }
        'Format' {
            Get-TarSimpleValueResults -Values $script:TarCompletionCatalog.FormatValues -CurrentValue $CurrentValue -ToolTipPrefix 'Archive format' -Prefix $Prefix
            break
        }
        'DateTime' {
            Get-TarSimpleValueResults -Values (Get-TarDateHintList) -CurrentValue $CurrentValue -ToolTipPrefix 'Date' -Prefix $Prefix
            break
        }
        'BlockSize' {
            Get-TarSimpleValueResults -Values $script:TarCompletionCatalog.BlockSizeHints -CurrentValue $CurrentValue -ToolTipPrefix '512-byte record count' -Prefix $Prefix
            break
        }
        'StripCount' {
            Get-TarSimpleValueResults -Values $script:TarCompletionCatalog.StripCountHints -CurrentValue $CurrentValue -ToolTipPrefix 'Leading path elements to strip' -Prefix $Prefix
            break
        }
        'CompressProgram' {
            Get-TarSimpleValueResults -Values $script:TarCompletionCatalog.CompressProgramHints -CurrentValue $CurrentValue -ToolTipPrefix 'Compression program' -Prefix $Prefix
            break
        }
        'Id' {
            Get-TarSimpleValueResults -Values @('0', '1000') -CurrentValue $CurrentValue -ToolTipPrefix 'Numeric ID' -Prefix $Prefix
            break
        }
        'Name' {
            Get-TarSimpleValueResults -Values @('<name>') -CurrentValue $CurrentValue -ToolTipPrefix 'Name' -Prefix $Prefix
            break
        }
        'Options' {
            Get-TarSimpleValueResults -Values @('<module:key=value>') -CurrentValue $CurrentValue -ToolTipPrefix 'Module option' -Prefix $Prefix
            break
        }
        'Pattern' {
            Get-TarPatternCompletionResults -CurrentValue $CurrentValue -Prefix $Prefix -ToolTipPrefix 'Pattern'
            break
        }
        default {
            if ($ValueKind -like 'Enum:*') {
                $lookup = $ValueKind.Substring(5).ToLowerInvariant()
                $values = @()
                if ($script:TarCompletionCatalog.OptionByAlias.ContainsKey($lookup)) {
                    $values = @($script:TarCompletionCatalog.OptionByAlias[$lookup].Values)
                }
                Get-TarSimpleValueResults -Values $values -CurrentValue $CurrentValue -ToolTipPrefix 'Value' -Prefix $Prefix
            } elseif ($ValueKind -like 'Text:*') {
                $placeholder = '<' + $ValueKind.Substring(5).ToLowerInvariant() + '>'
                Get-TarSimpleValueResults -Values @($placeholder) -CurrentValue $CurrentValue -ToolTipPrefix 'Value' -Prefix $Prefix
            }
            break
        }
    }
}

function Get-TarArchiveMemberList {
    # Lists the members of the archive named by -f with the resolved tar's own -t, read-only and
    # bounded while reading: one 5-second deadline, a fixed 1 MB buffer and 5000 entries; the
    # child is killed as soon as any limit is reached. Cached until the archive's size or write
    # time changes. $ArchiveFile is the decoded -f value.
    param([string]$ArchiveFile)

    $path = $ArchiveFile
    if ([string]::IsNullOrWhiteSpace($path) -or $path -eq '-') {
        return @()
    }

    $location = Get-Location -PSProvider FileSystem -ErrorAction Ignore
    if (-not $location) {
        return @()
    }

    # An archive that is not on a local drive (a UNC path in either spelling, a mapped network
    # drive) is never opened or listed.
    $archivePath = [System.IO.Path]::GetFullPath($path, $location.ProviderPath)
    if ($path -match '^[\\/]{2}' -or -not (Test-TarLocalDirectory -Path ([System.IO.Path]::GetDirectoryName($archivePath)))) {
        return @()
    }

    $archive = Get-Item -LiteralPath $archivePath -Force -ErrorAction Ignore
    if (-not $archive -or $archive.PSIsContainer) {
        return @()
    }

    $cacheKey = $script:TarCompletionCatalog.CommandPath + '|' + $archive.FullName + '|' + $archive.Length + '|' + $archive.LastWriteTimeUtc.Ticks
    if ($script:TarArchiveMemberCache.ContainsKey($cacheKey)) {
        return $script:TarArchiveMemberCache[$cacheKey]
    }

    $members = @()
    try {
        # GNU tar reads 'C:\...' as a remote host:path archive, so run beside the archive and pass a relative name.
        $maxEntries = 5000
        $listing = Read-TarProcessOutput -ArgumentList @('-tf', ('./' + $archive.Name)) -WorkingDirectory $archive.DirectoryName -MaxLines $maxEntries
        $text = $listing.Text
        $lines = @(($text -replace '\e\[[0-9;?]*[ -/]*[@-~]', '') -split '\r?\n')
        if ($lines.Count -gt 0) {
            # The text after the last newline is empty after a complete listing, and may be
            # cut mid-name after a stopped one.
            $lines = @($lines | Select-Object -First ($lines.Count - 1))
            if ($listing.Complete -and $text -notmatch '\n$') {
                $lines += ($text -split '\r?\n')[-1]
            }
        }

        $members = @($lines | Where-Object { $_ -ne '' } | Select-Object -First $maxEntries)
    } catch {
        Write-Debug "tar -tf probe failed: $($_.Exception.Message)"
        $members = @()
    }

    $script:TarArchiveMemberCache[$cacheKey] = $members
    $members
}

function Get-TarArchiveMemberCompletion {
    # A member whose name starts with a dash would reach tar as an option, quoted or not, and
    # tar matches members by exact name, so no anchor can be added: such members are offered
    # only once a settled '--' has ended the options (-OptionsEnded).
    param(
        [string]$ArchiveFile,
        [string]$CurrentValue,
        [switch]$OptionsEnded
    )

    # Inlined match and result construction: an archive can hold thousands of members.
    $cleanCurrent = [string](ConvertFrom-TarTypedWord -Value $CurrentValue)
    $quoteChar = Get-TarTypedQuote -Value $CurrentValue
    foreach ($member in (Get-TarArchiveMemberList -ArchiveFile $ArchiveFile)) {
        if (-not $OptionsEnded -and $member -match '^[-\u2013-\u2015]') {
            continue
        }

        if ($member.StartsWith($cleanCurrent, [System.StringComparison]::OrdinalIgnoreCase)) {
            $completionText = $member
            if ($quoteChar -or $member -match '[\s{}();,|&<>''"`$@#\u2018-\u201E]') {
                $completionText = ConvertTo-TarQuotedValue -Value $member -QuoteChar $quoteChar
            }

            [System.Management.Automation.CompletionResult]::new($completionText, $member, 'ParameterValue', 'Archive member: ' + $member)
        }
    }
}

function Invoke-TarPositionalCompletion {
    param(
        [string]$Mode,
        [string]$CurrentValue,
        [bool]$IncludeOptions,
        [string]$ArchiveFile,
        [bool]$OptionsEnded,
        [string]$BaseDirectory,
        [string]$EchoText
    )

    $results = [System.Collections.Generic.List[object]]::new()
    # Member names are case-sensitive: 'alpha' and 'Alpha' are two members.
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

    if ($Mode -in @('t', 'x', 'd', 'delete') -and -not [string]::IsNullOrWhiteSpace($ArchiveFile)) {
        foreach ($item in (Get-TarArchiveMemberCompletion -ArchiveFile $ArchiveFile -CurrentValue $CurrentValue -OptionsEnded:$OptionsEnded)) {
            if ($seen.Add($item.CompletionText)) {
                $results.Add($item)
            }
        }
    }

    if ($IncludeOptions) {
        foreach ($option in (Get-TarOptionCompletionResults -Mode $Mode -CurrentValue '')) {
            if ($seen.Add($option.CompletionText)) {
                $results.Add($option)
            }
        }
    }

    if ($Mode -in @('c', 'r', 'u', 'A')) {
        if ((ConvertFrom-TarTypedWord -Value $CurrentValue).StartsWith('@')) {
            foreach ($item in (Get-TarPathCompletionResults -CurrentValue $CurrentValue -ValuePrefix '@' -ToolTipPrefix 'Source archive' -BaseDirectory $BaseDirectory -EchoText $EchoText)) {
                if ($seen.Add($item.CompletionText)) {
                    $results.Add($item)
                }
            }
        }
        else {
            foreach ($item in (Get-TarPathCompletionResults -CurrentValue $CurrentValue -ToolTipPrefix 'Archive input' -BaseDirectory $BaseDirectory -EchoText $EchoText)) {
                if ($seen.Add($item.CompletionText)) {
                    $results.Add($item)
                }
            }
        }
    }
    elseif ($Mode -in @('t', 'x', 'd', 'delete')) {
        foreach ($item in (Get-TarPatternCompletionResults -CurrentValue $CurrentValue -ToolTipPrefix 'Archive entry pattern')) {
            if ($seen.Add($item.CompletionText)) {
                $results.Add($item)
            }
        }
    }

    @($results)
}

function Complete-Tar {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'wordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; wordToComplete spans past the cursor.')]
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    if (-not (Resolve-TarCommandName)) {
        return
    }

    Initialize-TarCompletionCatalog

    $line = $commandAst.ToString()

    # Words come from the parser, so a quoted word keeps its spaces and doubled quotes, and an
    # unterminated one runs to the cursor: whitespace inside an open quote belongs to the word
    # under the cursor.
    $elements = @($commandAst.CommandElements | Select-Object -Skip 1 | Where-Object { $_.Extent.StartOffset -lt $cursorPosition })
    $currentElement = $null
    if ($elements.Count -gt 0 -and $elements[-1].Extent.EndOffset -ge $cursorPosition) {
        $currentElement = $elements[-1]
        $elements = @($elements | Select-Object -SkipLast 1)
    }

    $hasTrailingSpace = -not $currentElement

    # A word glued to a closed single-quoted word (''sp) must not open with a single quote:
    # it would merge with that word.
    $script:TarAvoidSingleQuote = $currentElement -and $currentElement.Extent.StartOffset -gt $commandAst.Extent.StartOffset -and
        $line[$currentElement.Extent.StartOffset - $commandAst.Extent.StartOffset - 1] -match '[''\u2018-\u201B]'

    $currentToken = if ($currentElement) {
        $currentElement.Extent.Text.Substring(0, $cursorPosition - $currentElement.Extent.StartOffset)
    }
    else {
        ''
    }

    # PowerShell replaces the whole word, so an echo of it keeps the text after the cursor.
    $wholeWord = if ($currentElement) { $currentElement.Extent.Text } else { '' }

    # The parser splits '@//host/share' into '@' and '//host/share', while PowerShell replaces
    # both: the '@' (a source archive) belongs to the word under the cursor.
    if ($currentElement -and $elements.Count -gt 0 -and $wholeWord -match '^[\\/]' -and
        $elements[-1].Extent.Text -eq '@' -and $elements[-1].Extent.EndOffset -eq $currentElement.Extent.StartOffset) {
        $currentToken = '@' + $currentToken
        $wholeWord = '@' + $wholeWord
        $elements = @($elements | Select-Object -SkipLast 1)
    }

    # Settled arguments are read by their value ('-t' is the -t switch), never evaluated.
    [object[]]$completedTokens = @($elements | ForEach-Object {
            if ($_ -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $_.Value } else { $_.Extent.Text }
        })

    $state = Get-TarCompletionState -Tokens $completedTokens

    # A pending option value owns the word whatever it looks like ('--format f' is a format,
    # not a bundle), and after a settled '--' no word is an option or an attached value.
    $valueContext = if ($state.PendingValue) {
        [pscustomobject]@{ ValueKind = $state.PendingValue; CurrentValue = $currentToken; Prefix = '' }
    }
    elseif (-not $state.OptionTerminated -and -not $hasTrailingSpace) {
        Get-TarCurrentValueContext -Token $currentToken -KnownMode $state.Mode -AllowBareBundle:($completedTokens.Count -eq 0)
    }

    # A value slot owns its word, and so does a path looked up under a -C base, where the
    # filename fallback would list the shell location instead: a miss keeps the typed text,
    # and an empty slot gets a null result (no completions on PowerShell 7.7+).
    $ownedMiss = if ($currentElement) {
        [System.Management.Automation.CompletionResult]::new($wholeWord, $wholeWord, 'ParameterValue', $wholeWord)
    }
    elseif ($PSVersionTable.PSVersion -ge [version]'7.7') {
        $null
    }
    else {
        @()
    }

    if ($valueContext) {
        # A passphrase, typed or not, is never put into a completion; the null result is a
        # handled no-result, so PowerShell's filename fallback cannot run in its place.
        if ($valueContext.ValueKind -eq 'Passphrase') {
            return $null
        }

        $results = @(Invoke-TarValueCompletion -ValueKind $valueContext.ValueKind -CurrentValue $valueContext.CurrentValue -Prefix $valueContext.Prefix -BaseDirectory $state.Directory -EchoText $wholeWord)
        if ($results.Count -gt 0 -or $valueContext.ValueKind -eq 'ArchivePath' -or ($valueContext.ValueKind -eq 'DirectoryPath' -and -not $state.Directory)) {
            return $results
        }

        return $ownedMiss
    }

    if (-not $state.Mode) {
        # A UNC path in either spelling is no mode or option: it is kept as typed, so
        # PowerShell's own file completion never looks it up.
        if ((ConvertFrom-TarTypedWord -Value $currentToken) -match '^@?[\\/]{2}') {
            return $ownedMiss
        }

        Get-TarModeCompletionResults -CurrentValue $currentToken
        if ($currentToken.StartsWith('-')) {
            foreach ($entry in $script:TarCompletionCatalog.StandaloneEntries) {
                if (Test-TarStartsWith -Value $entry.CompletionText -Prefix $currentToken) {
                    New-TarCompletionResult -CompletionText $entry.CompletionText -ResultType 'ParameterName' -ToolTip $entry.Description
                }
            }
        }
        return
    }

    if ((-not $state.OptionTerminated) -and $currentToken.StartsWith('-')) {
        Get-TarOptionCompletionResults -Mode $state.Mode -CurrentValue $currentToken
        return
    }

    $results = @(Invoke-TarPositionalCompletion -Mode $state.Mode -CurrentValue $currentToken -IncludeOptions:((-not $state.OptionTerminated) -and [string]::IsNullOrEmpty($currentToken)) -ArchiveFile $state.ArchiveFile -OptionsEnded $state.OptionTerminated -BaseDirectory $state.Directory -EchoText $wholeWord)
    if ($results.Count -gt 0 -or -not $state.Directory) {
        return $results
    }

    $ownedMiss
}

Register-ArgumentCompleter -Native -CommandName 'tar', 'tar.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Tar -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
