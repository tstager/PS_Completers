<#
.SYNOPSIS
    Registers a native PowerShell argument completer for attrib.

.DESCRIPTION
    Provides a static-first native completer for `attrib` and `attrib.exe`.

    The completer covers:
    - whole-token attribute toggles such as `+R` and `-H`
    - slash-style switches `/S`, `/D`, `/L`, and `/?`
    - local filesystem path and wildcard operand completion

    The script keeps its top level compatible with `Import-CompleterScript`.
#>

Set-StrictMode -Version 2.0

function New-AttribCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType = 'ParameterValue',
        [string]$ToolTip,
        [string]$ListItemText
    )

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

function Test-AttribStartsWith {
    param(
        [string]$Candidate,
        [string]$Prefix
    )

    [string]::IsNullOrEmpty($Prefix) -or $Candidate.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-AttribAttributeSpecs {
    @(
        [pscustomobject]@{ Token = '+R'; Description = 'Sets the read-only file attribute.' }
        [pscustomobject]@{ Token = '-R'; Description = 'Clears the read-only file attribute.' }
        [pscustomobject]@{ Token = '+A'; Description = 'Sets the archive file attribute.' }
        [pscustomobject]@{ Token = '-A'; Description = 'Clears the archive file attribute.' }
        [pscustomobject]@{ Token = '+S'; Description = 'Sets the system file attribute.' }
        [pscustomobject]@{ Token = '-S'; Description = 'Clears the system file attribute.' }
        [pscustomobject]@{ Token = '+H'; Description = 'Sets the hidden file attribute.' }
        [pscustomobject]@{ Token = '-H'; Description = 'Clears the hidden file attribute.' }
        [pscustomobject]@{ Token = '+O'; Description = 'Sets the offline attribute.' }
        [pscustomobject]@{ Token = '-O'; Description = 'Clears the offline attribute.' }
        [pscustomobject]@{ Token = '+I'; Description = 'Sets the not-content-indexed file attribute.' }
        [pscustomobject]@{ Token = '-I'; Description = 'Clears the not-content-indexed file attribute.' }
        [pscustomobject]@{ Token = '+X'; Description = 'Sets the no-scrub file attribute.' }
        [pscustomobject]@{ Token = '-X'; Description = 'Clears the no-scrub file attribute.' }
        [pscustomobject]@{ Token = '+P'; Description = 'Sets the pinned attribute.' }
        [pscustomobject]@{ Token = '-P'; Description = 'Clears the pinned attribute.' }
        [pscustomobject]@{ Token = '+U'; Description = 'Sets the unpinned attribute.' }
        [pscustomobject]@{ Token = '-U'; Description = 'Clears the unpinned attribute.' }
        [pscustomobject]@{ Token = '+B'; Description = 'Sets the SMR blob attribute.' }
        [pscustomobject]@{ Token = '-B'; Description = 'Clears the SMR blob attribute.' }
        [pscustomobject]@{ Token = '+V'; Description = 'Sets the integrity attribute.' }
        [pscustomobject]@{ Token = '-V'; Description = 'Clears the integrity attribute.' }
    )
}

function Get-AttribSlashSwitchSpecs {
    @(
        [pscustomobject]@{ Token = '/S'; Description = 'Processes matching files in the current folder and all subfolders.' }
        [pscustomobject]@{ Token = '/D'; Description = 'Processes folders as well.' }
        [pscustomobject]@{ Token = '/L'; Description = 'Works on symbolic link attributes instead of the target.' }
        [pscustomobject]@{ Token = '/?'; Description = 'Displays attrib help.' }
    )
}

function Get-AttribCurrentWord {
    # The source text of the element holding the cursor, up to the cursor. The parser
    # keeps a backtick-escaped space and the inside of an open quote in that one
    # element, which is also the span PowerShell replaces.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Get-AttribToggleCompletions {
    param([string]$CurrentWord)

    $results = New-Object System.Collections.Generic.List[System.Management.Automation.CompletionResult]
    $sign = if ($CurrentWord.StartsWith('-')) { '-' } else { '+' }

    foreach ($spec in Get-AttribAttributeSpecs) {
        if (-not $spec.Token.StartsWith($sign, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        if (Test-AttribStartsWith -Candidate $spec.Token -Prefix $CurrentWord) {
            [void]$results.Add((New-AttribCompletionResult -CompletionText $spec.Token -ResultType 'ParameterName' -ToolTip $spec.Description))
        }
    }

    if ($results.Count -eq 0) {
        [void]$results.Add((New-AttribCompletionResult -CompletionText $CurrentWord -ResultType 'ParameterName' -ToolTip 'Attribute toggle.'))
    }

    @($results.ToArray())
}

function Get-AttribSlashCompletions {
    param([string]$CurrentWord)

    $results = New-Object System.Collections.Generic.List[System.Management.Automation.CompletionResult]

    foreach ($spec in Get-AttribSlashSwitchSpecs) {
        if (Test-AttribStartsWith -Candidate $spec.Token -Prefix $CurrentWord) {
            [void]$results.Add((New-AttribCompletionResult -CompletionText $spec.Token -ResultType 'ParameterName' -ToolTip $spec.Description))
        }
    }

    if ($results.Count -eq 0) {
        [void]$results.Add((New-AttribCompletionResult -CompletionText $CurrentWord -ResultType 'ParameterName' -ToolTip 'attrib slash switch.'))
    }

    @($results.ToArray())
}

function Get-AttribPathCompletions {
    param([string]$CurrentWord)

    $results = New-Object System.Collections.Generic.List[System.Management.Automation.CompletionResult]
    $typedWord = if ($null -eq $CurrentWord) { '' } else { $CurrentWord }
    $inputPath = $typedWord

    # CompleteFilename reads quotes but not backtick escapes in a bare word, so a bare word
    # goes in as the literal value the tokenizer reads ('C:\Program` Fi' is 'C:\Program Fi').
    # Only the lookup uses that value; the no-match echo keeps the typed escapes.
    if ($inputPath.Contains('`') -and $inputPath -notmatch '^[''"\u2018-\u201E]') {
        $tokens = $null
        $parseErrors = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($inputPath, [ref]$tokens, [ref]$parseErrors)
        if ($tokens[0] -is [System.Management.Automation.Language.StringLiteralToken]) {
            $inputPath = $tokens[0].Value
        }
    }

    foreach ($item in [System.Management.Automation.CompletionCompleters]::CompleteFilename($inputPath)) {
        [void]$results.Add([System.Management.Automation.CompletionResult]::new(
                $item.CompletionText,
                $item.CompletionText,
                $item.ResultType,
                $item.ToolTip
            ))
    }

    if ($results.Count -eq 0) {
        $fallback = if ([string]::IsNullOrWhiteSpace($typedWord)) { '<path>' } else { $typedWord }
        [void]$results.Add((New-AttribCompletionResult -CompletionText $fallback -ResultType 'ParameterValue' -ToolTip 'File or directory path or wildcard operand.'))
    }

    @($results.ToArray())
}

function Complete-Attrib {
    param(
        [string]$wordToComplete,
        [System.Management.Automation.Language.CommandAst]$commandAst,
        [int]$cursorPosition
    )

    $currentWord = Get-AttribCurrentWord -CommandAst $commandAst -CursorPosition $cursorPosition

    if ([string]::IsNullOrEmpty($currentWord)) {
        return @(Get-AttribPathCompletions -CurrentWord '')
    }

    if ($currentWord.StartsWith('+') -or $currentWord.StartsWith('-')) {
        return @(Get-AttribToggleCompletions -CurrentWord $currentWord)
    }

    if ($currentWord.StartsWith('/')) {
        return @(Get-AttribSlashCompletions -CurrentWord $currentWord)
    }

    @(Get-AttribPathCompletions -CurrentWord $currentWord)
}

Register-ArgumentCompleter -Native -CommandName @('attrib', 'attrib.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Attrib -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
