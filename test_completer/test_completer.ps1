# test tab completion for PowerShell
# Static operator completion for the GNU/coreutils test(1) binary.
#
# test(1) has no help output by design: POSIX requires it to treat --help and
# --version as ordinary nonempty STRINGs, so both installed builds answer them
# with an empty stdout and exit 0. The catalog below is transcribed from the
# GNU coreutils test help printed by the sibling '[' binary and verified
# against the test.exe that Get-Command resolves.

Set-StrictMode -Version 2.0

function Get-TestOperatorCatalog {
    $cache = Get-Variable -Name 'TestOperatorCatalog' -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $null -ne $cache.Value) {
        return $cache.Value
    }

    $catalog = @(
        @{ Token = '-b'; ValueKind = 'File'; Description = 'FILE exists and is block special.' }
        @{ Token = '-c'; ValueKind = 'File'; Description = 'FILE exists and is character special.' }
        @{ Token = '-d'; ValueKind = 'File'; Description = 'FILE exists and is a directory.' }
        @{ Token = '-e'; ValueKind = 'File'; Description = 'FILE exists.' }
        @{ Token = '-f'; ValueKind = 'File'; Description = 'FILE exists and is a regular file.' }
        @{ Token = '-g'; ValueKind = 'File'; Description = 'FILE exists and is set-group-ID.' }
        @{ Token = '-h'; ValueKind = 'File'; Description = 'FILE exists and is a symbolic link (same as -L).' }
        @{ Token = '-L'; ValueKind = 'File'; Description = 'FILE exists and is a symbolic link (same as -h).' }
        @{ Token = '-n'; ValueKind = 'String'; Description = 'The length of STRING is nonzero.' }
        @{ Token = '-p'; ValueKind = 'File'; Description = 'FILE exists and is a named pipe.' }
        @{ Token = '-r'; ValueKind = 'File'; Description = 'FILE exists and read permission is granted.' }
        @{ Token = '-s'; ValueKind = 'File'; Description = 'FILE exists and has a size greater than zero.' }
        @{ Token = '-S'; ValueKind = 'File'; Description = 'FILE exists and is a socket.' }
        @{ Token = '-t'; ValueKind = 'Fd'; Description = 'File descriptor FD is opened on a terminal.' }
        @{ Token = '-u'; ValueKind = 'File'; Description = 'FILE exists and its set-user-ID bit is set.' }
        @{ Token = '-w'; ValueKind = 'File'; Description = 'FILE exists and write permission is granted.' }
        @{ Token = '-x'; ValueKind = 'File'; Description = 'FILE exists and execute (or search) permission is granted.' }
        @{ Token = '-z'; ValueKind = 'String'; Description = 'The length of STRING is zero.' }
        @{ Token = '-G'; ValueKind = 'File'; Description = 'FILE exists and is owned by the effective group ID.' }
        @{ Token = '-k'; ValueKind = 'File'; Description = 'FILE exists and has its sticky bit set.' }
        @{ Token = '-N'; ValueKind = 'File'; Description = 'FILE exists and has been modified since it was last read.' }
        @{ Token = '-O'; ValueKind = 'File'; Description = 'FILE exists and is owned by the effective user ID.' }
        @{ Token = '-ef'; ValueKind = 'File'; Description = 'FILE1 and FILE2 have the same device and inode numbers.' }
        @{ Token = '-nt'; ValueKind = 'File'; Description = 'FILE1 is newer (modification date) than FILE2.' }
        @{ Token = '-ot'; ValueKind = 'File'; Description = 'FILE1 is older than FILE2.' }
        @{ Token = '-eq'; ValueKind = 'Integer'; Description = 'INTEGER1 is equal to INTEGER2.' }
        @{ Token = '-ne'; ValueKind = 'Integer'; Description = 'INTEGER1 is not equal to INTEGER2.' }
        @{ Token = '-ge'; ValueKind = 'Integer'; Description = 'INTEGER1 is greater than or equal to INTEGER2.' }
        @{ Token = '-gt'; ValueKind = 'Integer'; Description = 'INTEGER1 is greater than INTEGER2.' }
        @{ Token = '-le'; ValueKind = 'Integer'; Description = 'INTEGER1 is less than or equal to INTEGER2.' }
        @{ Token = '-lt'; ValueKind = 'Integer'; Description = 'INTEGER1 is less than INTEGER2.' }
        @{ Token = '-a'; ValueKind = 'Expression'; Description = 'Both EXPRESSION1 and EXPRESSION2 are true.' }
        @{ Token = '-o'; ValueKind = 'Expression'; Description = 'Either EXPRESSION1 or EXPRESSION2 is true.' }
        @{ Token = '!'; ValueKind = 'Expression'; Description = 'EXPRESSION is false.' }
        @{ Token = '='; ValueKind = 'String'; Description = 'The strings are equal.' }
        @{ Token = '!='; ValueKind = 'String'; Description = 'The strings are not equal.' }
        @{ Token = '('; ValueKind = 'Expression'; Description = 'Start a grouped EXPRESSION (escape it for the shell).' }
        @{ Token = ')'; ValueKind = 'Expression'; Description = 'End a grouped EXPRESSION (escape it for the shell).' }
    )

    Set-Variable -Name 'TestOperatorCatalog' -Value $catalog -Scope Script
    $catalog
}

function Get-TestOperatorSpec {
    param([string]$Token)

    if ([string]::IsNullOrEmpty($Token)) { return $null }
    foreach ($spec in Get-TestOperatorCatalog) {
        if ([string]::Equals($spec.Token, $Token, [System.StringComparison]::Ordinal)) {
            return $spec
        }
    }

    $null
}

function New-TestCompletionResult {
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

function ConvertFrom-TestTypedWord {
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

function ConvertTo-TestQuotedValue {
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

function Get-TestLineState {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # Words come from the parser, so a quoted word with spaces (even an unterminated
    # one, which runs to the cursor) is one word.
    $currentWord = ''
    $currentElement = ''
    $operands = @()
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.EndOffset -lt $CursorPosition) {
            # A quoted or escaped word counts by the argument test receives ('-t' is -t).
            $operands += if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $element.Value } else { $extent.Text }
            continue
        }

        if ($extent.StartOffset -lt $CursorPosition) {
            $currentWord = $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
            $currentElement = $extent.Text
        }

        break
    }

    [pscustomobject]@{
        CurrentWord    = $currentWord
        CurrentElement = $currentElement
        Operands       = $operands
    }
}

function Get-TestPathCompletions {
    param([string]$InputPath)

    $cleanInput = ConvertFrom-TestTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # The typed directory part (up to the last separator) is kept exactly as typed,
    # so a typed .\ or ./ prefix survives.
    $lastSeparator = $cleanInput.LastIndexOfAny([char[]]@('\', '/'))
    if ($lastSeparator -ge 0) {
        $directoryText = $cleanInput.Substring(0, $lastSeparator + 1)
        $parent = $directoryText
        $leaf = $cleanInput.Substring($lastSeparator + 1)
    } else {
        $directoryText = ''
        $parent = '.'
        $leaf = $cleanInput
    }

    if (-not (Test-Path -LiteralPath $parent -PathType Container -ErrorAction Ignore)) {
        return @()
    }

    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore)
    $items = @($items | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name)

    foreach ($item in $items) {
        # A bare relative name starting with a dash would parse as a parameter, so it
        # gets the current-directory prefix, as PowerShell's own file completion does.
        $pathText = if ($directoryText -eq '' -and $item.Name -match '^[-\u2013-\u2015]') {
            '.' + [System.IO.Path]::DirectorySeparatorChar + $item.Name
        } else {
            $directoryText + $item.Name
        }

        if ($item.PSIsContainer -and -not $pathText.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
            $pathText += [System.IO.Path]::DirectorySeparatorChar
        }

        $completionText = ConvertTo-TestQuotedValue -Value $pathText -QuoteChar $quoteChar

        if ($item.PSIsContainer) {
            New-TestCompletionResult -CompletionText $completionText -ListItemText $pathText -ResultType 'ProviderContainer' -ToolTip $item.FullName
        } else {
            New-TestCompletionResult -CompletionText $completionText -ListItemText $pathText -ResultType 'ProviderItem' -ToolTip $item.FullName
        }
    }
}

function Get-TestPendingOperandKind {
    # The kind of operand the next word must be ('File', 'Fd', 'Integer', 'String'),
    # 'Operator' when it must be an operator (after a primary or a complete unary test), or
    # $null when it starts an expression. Settled words are walked by their role, so '-t'
    # after '-n' is the STRING of -n, not an operator, and the FILE after '-e' is a file even
    # when it starts with a dash.
    param([string[]]$Operands)

    $binary = @('-ef', '-nt', '-ot', '-eq', '-ne', '-ge', '-gt', '-le', '-lt', '=', '!=')
    $pendingKind = $null
    $expectPrimary = $true
    $afterValue = $false
    foreach ($word in $Operands) {
        if ($null -ne $pendingKind) {
            $pendingKind = $null
            $expectPrimary = $false
            $afterValue = $false
            continue
        }

        $spec = Get-TestOperatorSpec -Token $word
        if ($expectPrimary) {
            if ($word -ceq '!' -or $word -ceq '(') {
                continue
            }

            if ($null -ne $spec -and $spec.ValueKind -ne 'Expression' -and $word -cnotin $binary) {
                $pendingKind = $spec.ValueKind
                continue
            }

            $expectPrimary = $false
            $afterValue = $true
            continue
        }

        if ($afterValue -and $word -cin $binary) {
            $pendingKind = $spec.ValueKind
            $afterValue = $false
        } elseif ($word -ceq '-a' -or $word -ceq '-o') {
            $expectPrimary = $true
            $afterValue = $false
        } else {
            $afterValue = $false
        }
    }

    if ($null -eq $pendingKind -and -not $expectPrimary) {
        return 'Operator'
    }

    $pendingKind
}

function Get-TestOperandValueCompletions {
    param(
        [string]$ValueKind,
        [string]$CurrentWord,
        [string]$CurrentElement
    )

    # Only real values are inserted: the descriptors, and 0 as an editable INTEGER example
    # (listed as '<integer>'). A STRING has no example, so its empty slot gets nothing.
    $values = switch ($ValueKind) {
        'Fd' {
            @(
                @{ Text = '0'; List = '0'; ToolTip = 'Standard input is opened on a terminal.' }
                @{ Text = '1'; List = '1'; ToolTip = 'Standard output is opened on a terminal.' }
                @{ Text = '2'; List = '2'; ToolTip = 'Standard error is opened on a terminal.' }
            )
        }
        'Integer' { @(@{ Text = '0'; List = '<integer>'; ToolTip = 'INTEGER operand, for example 0.' }) }
        default { @() }
    }

    $results = @(
        foreach ($value in $values) {
            if ($value.Text.StartsWith($CurrentWord, [System.StringComparison]::Ordinal)) {
                New-TestCompletionResult -CompletionText $value.Text -ListItemText $value.List -ResultType 'ParameterValue' -ToolTip $value.ToolTip
            }
        }
    )
    if ($results.Count -gt 0) {
        return $results
    }

    # The slot belongs to the operator: a typed word is kept as it is, so PowerShell's
    # filename fallback cannot offer a file in its place. PowerShell 7.7+ reads a null result
    # as "no completions"; older versions cannot be stopped at an empty position.
    if (-not [string]::IsNullOrEmpty($CurrentWord)) {
        return @(New-TestCompletionResult -CompletionText $CurrentElement -ResultType 'ParameterValue' -ToolTip ($ValueKind.ToUpperInvariant() + ' operand.'))
    }

    if ($PSVersionTable.PSVersion -ge [version]'7.7') {
        return $null
    }

    @()
}

function Complete-Test {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $state = Get-TestLineState -CommandAst $commandAst -CursorPosition $cursorPosition
    $currentWord = $state.CurrentWord
    $operands = @($state.Operands)

    # An operator that takes an operand owns the slot after it: a FILE goes straight to path
    # completion (a dash-leading name included), the other kinds to their values.
    $pendingKind = Get-TestPendingOperandKind -Operands $operands
    if ($pendingKind -ceq 'File') {
        return Get-TestPathCompletions -InputPath $currentWord
    }

    if ($null -ne $pendingKind -and $pendingKind -cne 'Operator') {
        return Get-TestOperandValueCompletions -ValueKind $pendingKind -CurrentWord $currentWord -CurrentElement $state.CurrentElement
    }

    # The word is read by its value, so an open quote ('-) still starts an operator. '!', '=',
    # '!=', '(' and ')' are operators too, and never start with '-'. '(' and ')' only reach a
    # native completer in their quoted form, because PowerShell parses a bare parenthesis as
    # a sub-expression, so the typed quote is kept.
    $bareWord = ConvertFrom-TestTypedWord -Value $currentWord
    if (-not [string]::IsNullOrEmpty($bareWord)) {
        $quoteChar = if ($currentWord -match '^[''"\u2018-\u201E]') { $currentWord.Substring(0, 1) } else { '' }
        $dashWord = $bareWord.StartsWith('-')
        $operatorMatches = @(
            foreach ($spec in Get-TestOperatorCatalog) {
                if ($spec.Token.StartsWith('-') -ne $dashWord) { continue }
                if (-not $spec.Token.StartsWith($bareWord, [System.StringComparison]::Ordinal)) { continue }
                $text = if ($dashWord -and -not $quoteChar) { $spec.Token } else { ConvertTo-TestQuotedValue -Value $spec.Token -QuoteChar $quoteChar }
                New-TestCompletionResult -CompletionText $text -ListItemText $spec.Token -ResultType 'ParameterName' -ToolTip $spec.Description
            }
        )
        if ($operatorMatches.Count -gt 0 -or ($dashWord -and $pendingKind -cne 'Operator')) {
            return $operatorMatches
        }
    }

    # After a primary or a complete unary test only an operator may follow, never a file: a
    # typed word is kept as it is, and an empty slot gets a null result (no completions on
    # PowerShell 7.7+) instead of the filename fallback.
    if ($pendingKind -ceq 'Operator') {
        if (-not [string]::IsNullOrEmpty($currentWord)) {
            return @(New-TestCompletionResult -CompletionText $state.CurrentElement -ResultType 'ParameterValue' -ToolTip 'An operator is expected here.')
        }

        if ($PSVersionTable.PSVersion -ge [version]'7.7') {
            return $null
        }

        return @()
    }

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @()
    }

    Get-TestPathCompletions -InputPath $currentWord
}

Register-ArgumentCompleter -Native -CommandName 'test', 'test.exe' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Test -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
