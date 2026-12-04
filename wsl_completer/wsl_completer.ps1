# PowerShell Argument Completer for wsl.exe
# Provides tab completion for common wsl subcommands and options.
# This script is self‑contained and registers a native completer for the `wsl` command.

Set-StrictMode -Version Latest

function Get-WslDistributionNames {
    # One bounded `wsl.exe --list --quiet` per 15 seconds; a failed or timed-out list is cached too.
    $cache = Get-Variable -Name WslDistributionCache -Scope Script -ErrorAction Ignore
    if ($null -ne $cache -and $cache.Value.Expires -gt [datetime]::UtcNow) {
        return $cache.Value.Names
    }

    $names = @(Invoke-WslListQuiet)
    $script:WslDistributionCache = [pscustomobject]@{
        Expires = [datetime]::UtcNow.AddSeconds(15)
        Names   = $names
    }

    return $names
}

function Invoke-WslListQuiet {
    $command = Get-Command -Name 'wsl.exe' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if ($null -eq $command) {
        return
    }

    # WSL_UTF8 makes wsl.exe write UTF-8 instead of UTF-16. Stdin is closed, and one 2 second
    # deadline bounds the wait; output that fills either buffer counts as a failure.
    $process = [System.Diagnostics.Process]::new()
    try {
        $process.StartInfo = [System.Diagnostics.ProcessStartInfo]::new($command.Source)
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardInput = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        $process.StartInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $process.StartInfo.Environment['WSL_UTF8'] = '1'
        [void]$process.StartInfo.ArgumentList.Add('--list')
        [void]$process.StartInfo.ArgumentList.Add('--quiet')

        $deadline = [datetime]::UtcNow.AddMilliseconds(2000)
        [void]$process.Start()
        $process.StandardInput.Close()
        $buffer = [char[]]::new(65536)
        $read = $process.StandardOutput.ReadBlockAsync($buffer, 0, $buffer.Length)
        $errorBuffer = [char[]]::new(4096)
        [void]$process.StandardError.ReadBlockAsync($errorBuffer, 0, $errorBuffer.Length)

        $exited = $process.WaitForExit([int][Math]::Max(0, ($deadline - [datetime]::UtcNow).TotalMilliseconds))
        if (-not $exited -or -not $read.Wait([int][Math]::Max(0, ($deadline - [datetime]::UtcNow).TotalMilliseconds)) -or $read.Result -ge $buffer.Length) {
            try { $process.Kill($true) } catch { }
            return
        }

        if ($process.ExitCode -ne 0) {
            return
        }

        [string]::new($buffer, 0, $read.Result) -split '\r?\n' |
            ForEach-Object { $_.Trim() } |
            Where-Object { $_ }
    }
    catch {
        return
    }
    finally {
        $process.Dispose()
    }
}

function Get-WslDistributionIds {
    $lxssPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'

    if (-not (Test-Path -LiteralPath $lxssPath)) {
        return
    }

    Get-ChildItem -LiteralPath $lxssPath -ErrorAction SilentlyContinue |
        ForEach-Object {
            $distributionId = $_.PSChildName
            $parsedGuid = [guid]::Empty

            if ([guid]::TryParse($distributionId, [ref] $parsedGuid)) {
                $distributionId
            }
        }
}

function ConvertTo-WslLiteralArgument {
    # Renders a value as one literal PowerShell argument: bare only when every character is
    # inert, otherwise in the quote the user typed (single by default). PowerShell reads ' and
    # U+2018-U+201B as single quotes and " and U+201C-U+201E as double quotes.
    param(
        [string] $Value,
        [string] $Quote
    )

    if (-not $Quote) {
        if ($Value -match '^[\w.\\/:+=-]+$' -and -not $Value.StartsWith('-')) {
            return $Value
        }

        $Quote = "'"
    }

    if ($Quote -match "^['$([char]0x2018)-$([char]0x201B)]$") {
        return $Quote + ($Value -replace "['$([char]0x2018)-$([char]0x201B)]", '$0$0') + $Quote
    }

    $Quote + ($Value -replace "[```"`$$([char]0x201C)-$([char]0x201E)]", '`$0') + $Quote
}

function New-WslCompletionResult {
    param(
        [string[]] $Values,
        [string] $WordToComplete,
        [ValidateSet('ParameterName', 'ParameterValue')]
        [string] $ResultType = 'ParameterValue',
        [string] $Quote = ''
    )

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    foreach ($value in $Values) {
        if ([string]::IsNullOrWhiteSpace($value)) {
            continue
        }

        if (-not $value.StartsWith($WordToComplete, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        if (-not $seen.Add($value)) {
            continue
        }

        $completionText = $value
        if ($ResultType -eq 'ParameterValue') {
            $completionText = ConvertTo-WslLiteralArgument -Value $value -Quote $Quote
        }

        [System.Management.Automation.CompletionResult]::new($completionText, $value, $ResultType, $value)
    }
}

function Get-WslElementValue {
    # The literal value of a settled element; quotes and backtick escapes are decoded, nothing is evaluated.
    param([System.Management.Automation.Language.Ast] $Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Element.Value
    }

    $Element.Extent.Text
}

function Complete-WslNative {
    param($wordToComplete, $commandAst, $cursorPosition)

    # Ensure wsl.exe is available
    if (-not (Get-Command wsl -ErrorAction Ignore)) {
        return
    }

    $typedElement = $wordToComplete

    # Settled arguments are the elements that end before the cursor, read by literal value. The
    # active word is the element under the cursor, sliced at the cursor; text to its right is ignored.
    $argumentTokens = @()
    $wordToComplete = ''
    $quote = ''
    foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.EndOffset -lt $cursorPosition) {
            $argumentTokens += Get-WslElementValue -Element $element
            continue
        }

        if ($extent.StartOffset -lt $cursorPosition) {
            $typed = $extent.Text.Substring(0, $cursorPosition - $extent.StartOffset)
            $wordToComplete = $typed
            if ($typed -match "^['`"$([char]0x2018)-$([char]0x201E)]") {
                $quote = $typed.Substring(0, 1)
                $parsedTokens = $null
                $parseErrors = $null
                [void][System.Management.Automation.Language.Parser]::ParseInput($typed, [ref]$parsedTokens, [ref]$parseErrors)
                $wordToComplete = $parsedTokens[0].Value
            }
        }

        break
    }

    # Everything after -e, --exec or -- is the Linux command line, not wsl arguments. The typed
    # element is echoed unchanged so the engine's Windows file fallback (.\name) does not run.
    if (@($argumentTokens | Where-Object { $_ -ceq '-e' -or $_ -ceq '--exec' -or $_ -ceq '--' }).Count -gt 0) {
        $echo = if ([string]::IsNullOrEmpty($typedElement)) { ' ' } else { $typedElement }
        [System.Management.Automation.CompletionResult]::new($echo, $echo, 'ParameterValue', 'Linux command line; not completed.')
        return
    }

    $previousToken = if ($argumentTokens.Count -gt 0) { $argumentTokens[-1] } else { '' }

    $topLevelSwitches = @(
        '--', '--cd', '--debug-shell', '--distribution', '-d', '--distribution-id', '--exec', '-e', '--export', '--help',
        '--import', '--import-in-place', '--install', '--list', '-l', '--manage', '--mount', '--set-default', '-s',
        '--set-default-version', '--set-version', '--shell-type', '--shutdown', '--status', '--system', '--terminate', '-t',
        '--uninstall', '--unmount', '--unregister', '--update', '--user', '-u', '--version', '-v'
    )

    $listSwitches = @('--all', '--running', '--quiet', '-q', '--verbose', '-v', '--online', '-o')
    $modeSwitches = @{
        '--install'  = @('--no-launch', '--web-download', '--no-distribution', '--enable-wsl1', '--from-file', '--name', '--location', '--version', '--legacy')
        '--mount'    = @('--vhd', '--bare', '--name', '--type', '--options', '--partition')
        '--export'   = @('--vhd', '--format')
        '--import'   = @('--version', '--vhd')
        '--shutdown' = @('--force')
        '--update'   = @('--pre-release')
        '--list'     = $listSwitches
        '-l'         = $listSwitches
        '--manage'   = @('--move', '--resize', '--set-default-user', '--set-sparse', '-s')
    }

    $enumValues = @{
        '--set-default-version' = @('1', '2')
        '--shell-type'          = @('standard', 'login', 'none')
        '--set-sparse'          = @('true', 'false')
        '--format'              = @('tar', 'tar.gz', 'tar.xz', 'vhd')
        '--type'                = @('ext4', 'drvfs')
        '--user'                = @('root')
        '-u'                    = @('root')
    }

    $distributionValueSwitches = @('--distribution', '-d', '--export', '--manage', '--set-default', '--set-version', '--terminate', '-t', '--unregister')

    $mode = $null
    foreach ($token in $argumentTokens) {
        if ($modeSwitches.ContainsKey($token)) {
            $mode = $token
            break
        }
    }

    if ($previousToken -eq '-s') {
        if ($mode -eq '--manage') {
            New-WslCompletionResult -Quote $quote -Values @('true', 'false') -WordToComplete $wordToComplete
            return
        }

        if ($argumentTokens.Count -eq 1) {
            New-WslCompletionResult -Quote $quote -Values (Get-WslDistributionNames) -WordToComplete $wordToComplete
            return
        }
    }

    if ($previousToken -eq '--version' -and $mode -in @('--install', '--import')) {
        New-WslCompletionResult -Quote $quote -Values @('1', '2') -WordToComplete $wordToComplete
        return
    }

    if ($enumValues.ContainsKey($previousToken)) {
        New-WslCompletionResult -Quote $quote -Values $enumValues[$previousToken] -WordToComplete $wordToComplete
        return
    }

    if ($argumentTokens.Count -eq 2 -and $argumentTokens[0] -eq '--set-version') {
        New-WslCompletionResult -Quote $quote -Values @('1', '2') -WordToComplete $wordToComplete
        return
    }

    if ($previousToken -eq '--distribution-id') {
        New-WslCompletionResult -Quote $quote -Values (Get-WslDistributionIds) -WordToComplete $wordToComplete
        return
    }

    if ($previousToken -in $distributionValueSwitches) {
        New-WslCompletionResult -Quote $quote -Values (Get-WslDistributionNames) -WordToComplete $wordToComplete
        return
    }

    if ($previousToken -in @('--from-file', '--location', '--move', '--cd', '--name', '--options', '--partition', '--resize', '--set-default-user')) {
        return
    }

    if ($mode) {
        $operandSlot = -not ($wordToComplete -like '-*') -and $argumentTokens.Count -eq 1
        if ($operandSlot -and $mode -in @('--import', '--mount')) {
            return
        }

        if (-not ($wordToComplete -like '-*') -and $mode -eq '--import' -and $argumentTokens.Count -le 3) {
            return
        }

        if (-not ($wordToComplete -like '-*') -and $mode -eq '--export' -and $argumentTokens.Count -eq 2) {
            return
        }

        New-WslCompletionResult -Quote $quote -Values $modeSwitches[$mode] -WordToComplete $wordToComplete -ResultType ParameterName
        return
    }

    New-WslCompletionResult -Quote $quote -Values $topLevelSwitches -WordToComplete $wordToComplete -ResultType ParameterName
}

Register-ArgumentCompleter -Native -CommandName @('wsl', 'wsl.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    Complete-WslNative -wordToComplete $wordToComplete -commandAst $commandAst -cursorPosition $cursorPosition
}
