# psfile tab completion for PowerShell
# Static native completer for PsFile with non-enumerating remote and file-id/path hints.

Set-StrictMode -Version 2.0

function New-PsFileCompletionResult {
    param(
        [string]$CompletionText,
        [string]$ResultType,
        [string]$ToolTip,
        [string]$ListItemText
    )

    if ([string]::IsNullOrWhiteSpace($ListItemText)) { $ListItemText = $CompletionText }
    if ([string]::IsNullOrWhiteSpace($ToolTip)) { $ToolTip = $CompletionText }
    [System.Management.Automation.CompletionResult]::new($CompletionText, $ListItemText, $ResultType, $ToolTip)
}

function Get-PsFileSwitchCatalog {
    @(
        @{ Token = '-u'; Description = 'Specifies optional user name for login to the remote computer.'; NeedsRemote = $true; NeedsIdentifier = $false; SlashOnly = $false }
        @{ Token = '-p'; Description = 'Specifies password for the user name given with -u.'; NeedsRemote = $true; NeedsIdentifier = $false; SlashOnly = $false }
        @{ Token = '-c'; Description = 'Closes the file identified by the preceding file Id. Destructive; completion never runs it.'; NeedsRemote = $false; NeedsIdentifier = $true; SlashOnly = $false }
        @{ Token = '-nobanner'; Description = 'Do not display the startup banner and copyright message.'; NeedsRemote = $false; NeedsIdentifier = $false; SlashOnly = $false }
        @{ Token = '-accepteula'; Description = 'Suppress the first-run EULA dialog; required for unattended use.'; NeedsRemote = $false; NeedsIdentifier = $false; SlashOnly = $false }
        @{ Token = '-?'; Description = 'Display PsFile help.'; NeedsRemote = $false; NeedsIdentifier = $false; SlashOnly = $false }
        @{ Token = '/?'; Description = 'Display PsFile help.'; NeedsRemote = $false; NeedsIdentifier = $false; SlashOnly = $false }
        @{ Token = '/nobanner'; Description = 'Slash form of -nobanner.'; NeedsRemote = $false; NeedsIdentifier = $false; SlashOnly = $true }
        @{ Token = '/accepteula'; Description = 'Slash form of -accepteula.'; NeedsRemote = $false; NeedsIdentifier = $false; SlashOnly = $true }
    )
}

function Get-PsFileSwitchKey {
    param([string]$Token)

    if ([string]::IsNullOrEmpty($Token)) { return '' }
    # Two leading separators in either spelling name a computer or a UNC path, never a switch.
    if (-not ($Token.StartsWith('-') -or $Token.StartsWith('/')) -or $Token -match '^[\\/]{2}') { return '' }
    $Token.Substring(1).ToLowerInvariant()
}

function Get-PsFileElementValue {
    # The value PsFile receives for a settled element: a quoted or backtick-escaped constant
    # ('\\host', "-u") reads like the bare word. Anything that would need evaluating keeps its
    # source text and is never run.
    param([System.Management.Automation.Language.Ast]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $Element.Value }
    if ($Element -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -and $Element.NestedExpressions.Count -eq 0) { return $Element.Value }
    $Element.Extent.Text
}

function Get-PsFileArgumentState {
    param([System.Management.Automation.Language.CommandAst]$CommandAst, [int]$CursorPosition)

    # The word under the cursor is the element that contains it, cut at the cursor (an open
    # quote with a space in it is one element); SpanText is the whole element, which the
    # engine replaces. Settled state comes only from elements that end before that word, so
    # text right of the cursor never changes the slot.
    $currentWord = ''
    $spanText = ''
    $tokensBeforeCurrent = New-Object System.Collections.Generic.List[string]
    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $extent.EndOffset -ge $CursorPosition) {
            $currentWord = $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
            $spanText = $extent.Text
            break
        }
        if ($extent.EndOffset -ge $CursorPosition) { break }
        [void]$tokensBeforeCurrent.Add((Get-PsFileElementValue -Element $element))
    }

    [pscustomobject]@{
        CurrentWord         = $currentWord
        SpanText            = $spanText
        TokensBeforeCurrent = $tokensBeforeCurrent.ToArray()
    }
}

function Add-PsFileResult {
    param(
        [System.Collections.Generic.List[object]]$Results,
        [System.Collections.Generic.HashSet[string]]$Seen,
        [string]$CurrentWord,
        [string]$CompletionText,
        [string]$ResultType,
        [string]$ToolTip,
        [string]$ListItemText = $CompletionText
    )

    # Candidates are matched and kept apart by their menu text, which carries any metasyntax.
    if (-not [string]::IsNullOrEmpty($CurrentWord) -and
        -not $ListItemText.StartsWith($CurrentWord, [System.StringComparison]::OrdinalIgnoreCase)) {
        return
    }
    if (-not $Seen.Add($ListItemText)) { return }
    [void]$Results.Add((New-PsFileCompletionResult -CompletionText $CompletionText -ListItemText $ListItemText -ResultType $ResultType -ToolTip $ToolTip))
}

function Complete-PsFile {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'WordToComplete', Justification = 'The word is cut from the CommandAst element at the cursor; a registered completer receives WordToComplete with $name expanded.')]
    param(
        [string]$WordToComplete,
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $state = Get-PsFileArgumentState -CommandAst $CommandAst -CursorPosition $CursorPosition
    $currentWord = $state.CurrentWord
    $spanText = $state.SpanText
    $tokensBeforeCurrent = @($state.TokensBeforeCurrent)
    $used = @{}
    $valueContext = $null
    $remoteTarget = $null
    $identifier = $null
    $closeMode = $false

    for ($i = 0; $i -lt $tokensBeforeCurrent.Count; $i++) {
        $token = $tokensBeforeCurrent[$i]
        $key = Get-PsFileSwitchKey -Token $token
        if ($key -eq 'u') {
            $used['u'] = $true
            if ($i -eq ($tokensBeforeCurrent.Count - 1)) { $valueContext = 'User'; break }
            $i++
            continue
        }
        if ($key -eq 'p') {
            $used['p'] = $true
            if ($i -eq ($tokensBeforeCurrent.Count - 1)) { $valueContext = 'Password'; break }
            $i++
            continue
        }
        if ($key -eq 'c') {
            $used['c'] = $true
            $closeMode = $true
            continue
        }
        if ($key) {
            # Any other dash- or slash-prefixed token is a switch, never the file identifier.
            $used[$key] = $true
            continue
        }

        if (-not $remoteTarget -and $token -match '^[\\/]{2}') {
            $remoteTarget = $token
            continue
        }

        if (-not $identifier) {
            $identifier = $token
        }
    }

    switch ($valueContext) {
        'User' {
            # A typed user name is kept as it is; the placeholders are only for an empty word.
            if (-not [string]::IsNullOrWhiteSpace($spanText)) {
                return @(New-PsFileCompletionResult -CompletionText $spanText -ResultType 'ParameterValue' -ToolTip 'Remote user name.')
            }
            # A '<name>' placeholder is menu text only: '<' is a redirection, so an empty quoted
            # value is inserted for the user to fill in.
            return @(
                New-PsFileCompletionResult -CompletionText "''" -ListItemText '<username>' -ResultType 'ParameterValue' -ToolTip 'Remote user name.'
                New-PsFileCompletionResult -CompletionText "''" -ListItemText '<domain\user>' -ResultType 'ParameterValue' -ToolTip 'Remote user name in Domain\User syntax.'
            )
        }
        'Password' {
            # A password slot, typed or empty, is a handled no-result: nothing echoes the
            # secret and filename fallback cannot run.
            return $null
        }
    }

    $results = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    # Usage: psfile [\\RemoteComputer [-u Username [-p Password]]] [[Id | path] [-c]]
    # The remote target is only legal before the file identifier.
    if (-not $remoteTarget -and -not $identifier -and -not $closeMode) {
        # '\\<RemoteComputer>' inserts the '\\' to type the name after.
        foreach ($target in @('\\<RemoteComputer>', '\\localhost', '\\*')) {
            $targetText = if ($target -eq '\\<RemoteComputer>') { '\\' } else { $target }
            Add-PsFileResult -Results $results -Seen $seen -CurrentWord $currentWord -CompletionText $targetText -ListItemText $target -ResultType 'ParameterValue' -ToolTip 'Remote computer placeholder for PsFile.'
        }
    }

    foreach ($switchSpec in Get-PsFileSwitchCatalog) {
        if ($used.ContainsKey((Get-PsFileSwitchKey -Token $switchSpec.Token))) { continue }
        if ($switchSpec.NeedsRemote -and -not $remoteTarget) { continue }
        # -p is the password for the user name given with -u.
        if ($switchSpec.Token -eq '-p' -and -not $used.ContainsKey('u')) { continue }
        if ($switchSpec.NeedsIdentifier -and -not $identifier) { continue }
        if ($switchSpec.SlashOnly -and -not $currentWord.StartsWith('/')) { continue }
        Add-PsFileResult -Results $results -Seen $seen -CurrentWord $currentWord -CompletionText $switchSpec.Token -ResultType 'ParameterName' -ToolTip $switchSpec.Description
    }

    if (-not $identifier -and -not $closeMode) {
        foreach ($value in @('<file-id>', '<path>', '"C:\path\fragment*"')) {
            $valueText = if ($value.StartsWith('<')) { "''" } else { $value }
            Add-PsFileResult -Results $results -Seen $seen -CurrentWord $currentWord -CompletionText $valueText -ListItemText $value -ResultType 'ParameterValue' -ToolTip 'PsFile file identifier or path pattern.'
        }
    }

    # A typed UNC word nothing matched gets a handled no-result, so filename fallback does not
    # retry the host.
    if ($results.Count -eq 0 -and $currentWord -match '^[''"]?[\\/]{2}') {
        return $null
    }

    @($results.ToArray())
}


Register-ArgumentCompleter -Native -CommandName @('psfile', 'psfile.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-PsFile -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
