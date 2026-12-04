#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

<#
.SYNOPSIS
Ledger class D1 of the v1.3.1 completer review: a committed -- ends option dispatch.

.DESCRIPTION
docs/completer-review-ledger-1.3.1.md, class D1. Shared test: 'CMD -- --he' and
'CMD -- --opt=v' return operands or nothing, and a dash-leading fixture file completes.
Every ledger row has at least one probe here, using the input its source review used.

Each completer script is loaded once into its own runspace. A Register-ArgumentCompleter
function defined before the script is loaded captures the native completer scriptblock,
which is then called directly with the parsed CommandAst, the word at the cursor and the
cursor offset, as the engine calls it. Calling it directly keeps the probe independent of
the engine version: PowerShell 7.7 does not call a native completer for a single-dash word
longer than '-' after a bare -- ('tr -- -d'), and an engine that does not call the completer
would otherwise pass every probe without testing the script.

A probe fails when, with a -- left of the cursor:
- a candidate is an option or an attached option value (it starts with a dash, is not the
  typed word echoed back, and does not name a fixture file);
- a candidate is one the row's observation names (an option, value or placeholder);
- for a file operand, the typed dash word is neither completed to the dash-leading fixture
  file nor left to PowerShell's file completion. Returning nothing at all leaves the word to
  that completion; an explicit $null suppresses it on PowerShell 7.7.
A control line, the same probe without the --, must still offer what the probe forbids, so
a probe cannot pass because the catalog or a stub is empty.

The 'tr a -d' probe is that row's second observation and has no --: the -d after an operand
is an operand too, because tr takes no option after its first set.

A placeholder may be the menu text (ListItemText) of a candidate that inserts a quoted
literal or only the typed prefix; it fails only when it is inserted as command text.

Hermetic: PATH points at an empty test-drive folder while the file runs, so no native tool
is found and no process starts. Rows whose v1.3.1 defect needs the tool's help (curl, Git,
go, grep, grok, npm, pnpm, rg, tar, wc) or its command tree (comfy_cli) get a stub of the
script's own capture or resolver function, or of git itself, that returns fixed text and
starts nothing.
Each runspace works in a test-drive folder of dash-leading fixture files.

Run it in its own profile-free process:

    pwsh -NoProfile -Command "Invoke-Pester -Path ./tests/Review.EndOfOptions.Tests.ps1 -Output Detailed"
#>

BeforeDiscovery {
    # One entry per probe. Operand 'File' means the word after -- names a file, so the
    # dash-leading fixture must complete. Control is the same probe without the --.
    $script:d1Probes = @(
        @{ Script = 'apm'; Line = 'apm install -- --ta'; Control = 'apm install --ta'; Forbidden = @('--target'); Operand = 'Value' }
        @{ Script = 'base32'; Line = 'base32 -- -'; Control = 'base32 -'; Forbidden = @('--decode', '--wrap'); Operand = 'File' }
        @{ Script = 'base32'; Line = 'base32 -- --he'; Control = 'base32 --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'base64'; Line = 'base64 -- -'; Control = 'base64 -'; Forbidden = @('--decode', '--wrap'); Operand = 'File' }
        @{ Script = 'basename'; Line = 'basename -- --he'; Control = 'basename --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'bun'; Line = 'bun build -- --target=b'; Control = 'bun build --target=b'; Forbidden = @('--target=browser', '--target=bun'); Operand = 'Value' }
        @{ Script = 'cksum'; Line = 'cksum -- --he'; Control = 'cksum --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'codex'; Line = 'codex -- --sandbox=read'; Control = 'codex --sandbox=read'; Forbidden = @('--sandbox=read-only'); Operand = 'Value' }
        @{ Script = 'code_insiders'; Line = 'code-insiders -- --sync=o'; Control = 'code-insiders --sync=o'; Forbidden = @('--sync=on', '--sync=off'); Operand = 'Value' }
        @{ Script = 'comm'; Line = 'comm -- --h'; Control = 'comm --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'csplit'; Line = 'csplit -- -f '; Control = 'csplit -f '; Forbidden = @('<prefix>'); Operand = 'Value' }
        @{ Script = 'curl'; Line = 'curl -- --p'; Control = 'curl --p'; Forbidden = @('--proxy', '--proto'); Operand = 'Value' }
        @{ Script = 'cut'; Line = 'cut -- -f '; Control = 'cut -f '; Forbidden = @('<list>'); Operand = 'File' }
        @{ Script = 'date'; Line = 'date -- --he'; Control = 'date --he'; Forbidden = @('--help'); Operand = 'Value' }
        @{ Script = 'df'; Line = 'df -- --he'; Control = 'df --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'dircolors'; Line = 'dircolors -- --he'; Control = 'dircolors --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'dirname'; Line = 'dirname -- --he'; Control = 'dirname --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'du'; Line = 'du -- --he'; Control = 'du --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'du'; Line = 'du -- -'; Control = 'du -'; Forbidden = @('--all', '--null'); Operand = 'File' }
        @{ Script = 'factor'; Line = 'factor -- --he'; Control = 'factor --he'; Forbidden = @('--help'); Operand = 'Value' }
        @{ Script = 'fd'; Line = 'fd -- --he'; Control = 'fd --he'; Forbidden = @('--help'); Operand = 'Value' }
        @{ Script = 'fd'; Line = 'fd -- -'; Control = 'fd -'; Forbidden = @('--absolute-path', '--and'); Operand = 'Value' }
        @{ Script = 'fmt'; Line = 'fmt -- --he'; Control = 'fmt --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'fold'; Line = 'fold -- --he'; Control = 'fold --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'Git'; Line = 'git log -- --st'; Control = 'git log --st'; Forbidden = @('--stat'); Operand = 'File' }
        @{ Script = 'go'; Line = 'go build -- -mod=v'; Control = 'go build -mod=v'; Forbidden = @('-mod=vendor'); Operand = 'Value' }
        @{ Script = 'grep'; Line = 'grep -- --co'; Control = 'grep --co'; Forbidden = @('--count', '--color'); Operand = 'Value' }
        @{ Script = 'grok'; Line = 'grok -- --he'; Control = 'grok --he'; Forbidden = @('--help'); Operand = 'Value' }
        @{ Script = 'head'; Line = 'head -- --he'; Control = 'head --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'join'; Line = 'join -- --he'; Control = 'join --he'; Forbidden = @('--header', '--help'); Operand = 'File' }
        @{ Script = 'jq'; Line = 'jq -- --he'; Control = 'jq --he'; Forbidden = @('--help'); Operand = 'Value' }
        @{ Script = 'jq'; Line = 'jq -- -'; Control = 'jq -'; Forbidden = @('--arg', '--compact-output'); Operand = 'Value' }
        @{ Script = 'link'; Line = 'link -- --he'; Control = 'link --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'ln'; Line = 'ln -- --he'; Control = 'ln --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'markitdown'; Line = 'markitdown -- --he'; Control = 'markitdown --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'md5sum'; Line = 'md5sum -- --he'; Control = 'md5sum --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'nl'; Line = 'nl -- --he'; Control = 'nl --he'; Forbidden = @('--header-numbering', '--help'); Operand = 'File' }
        @{ Script = 'nl'; Line = 'nl -- -'; Control = 'nl -'; Forbidden = @('--body-numbering'); Operand = 'File' }
        @{ Script = 'npm'; Line = 'npm run build -- --loglevel=w'; Control = 'npm run build --loglevel=w'; Forbidden = @('--loglevel=warn'); Operand = 'Value' }
        @{ Script = 'npm'; Line = 'npm run build -- --loglevel '; Control = 'npm run build --loglevel '; Forbidden = @('warn'); Operand = 'Value' }
        @{ Script = 'nproc'; Line = 'nproc -- --he'; Control = 'nproc --he'; Forbidden = @('--help'); Operand = 'Value' }
        @{ Script = 'nproc'; Line = 'nproc -- -'; Control = 'nproc -'; Forbidden = @('--all', '--ignore'); Operand = 'Value' }
        @{ Script = 'numfmt'; Line = 'numfmt -- --he'; Control = 'numfmt --he'; Forbidden = @('--header', '--help'); Operand = 'Value' }
        @{ Script = 'opencode'; Line = 'opencode run -- --mo'; Control = 'opencode run --mo'; Forbidden = @('--model'); Operand = 'Value' }
        @{ Script = 'paste'; Line = 'paste -- --he'; Control = 'paste --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'pathchk'; Line = 'pathchk -- --he'; Control = 'pathchk --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'pip'; Line = 'pip install -- --he'; Control = 'pip install --he'; Forbidden = @('--help'); Operand = 'Value' }
        @{ Script = 'pi'; Line = 'pi -- --mode=j'; Control = 'pi --mode=j'; Forbidden = @('--mode=json'); Operand = 'Value' }
        @{ Script = 'pnpm'; Line = 'pnpm run build -- --if'; Control = 'pnpm run build --if'; Forbidden = @('--if-present'); Operand = 'Value' }
        @{ Script = 'pnpm'; Line = 'pnpm run build -- --reporter=s'; Control = 'pnpm run build --reporter=s'; Forbidden = @('--reporter=silent'); Operand = 'Value' }
        @{ Script = 'printf'; Line = 'printf -- --he'; Control = 'printf --he'; Forbidden = @('--help'); Operand = 'Value' }
        @{ Script = 'pr'; Line = 'pr -- --he'; Control = 'pr --he'; Forbidden = @('--header', '--help'); Operand = 'File' }
        @{ Script = 'readlink'; Line = 'readlink -- --q'; Control = 'readlink --q'; Forbidden = @('--quiet'); Operand = 'File' }
        @{ Script = 'rg'; Line = 'rg -- --engine=a'; Control = 'rg --engine=a'; Forbidden = @('--engine=auto'); Operand = 'Value' }
        @{ Script = 'sha1sum'; Line = 'sha1sum -- --ch'; Control = 'sha1sum --ch'; Forbidden = @('--check'); Operand = 'File' }
        @{ Script = 'sha224sum'; Line = 'sha224sum -- --ch'; Control = 'sha224sum --ch'; Forbidden = @('--check'); Operand = 'File' }
        @{ Script = 'sha256sum'; Line = 'sha256sum -- --ch'; Control = 'sha256sum --ch'; Forbidden = @('--check'); Operand = 'File' }
        @{ Script = 'sha384sum'; Line = 'sha384sum -- --ch'; Control = 'sha384sum --ch'; Forbidden = @('--check'); Operand = 'File' }
        @{ Script = 'sha512sum'; Line = 'sha512sum -- -'; Control = 'sha512sum -'; Forbidden = @('--binary', '--check'); Operand = 'File' }
        @{ Script = 'shred'; Line = 'shred -- -'; Control = 'shred -'; Forbidden = @('--force', '--iterations'); Operand = 'File' }
        @{ Script = 'shuf'; Line = 'shuf -- -'; Control = 'shuf -'; Forbidden = @('--echo', '--input-range'); Operand = 'File' }
        # Empty words after --: the completer must answer without an error.
        @{ Script = 'shuf'; Line = 'shuf -- '; Control = 'shuf -'; Forbidden = @('--echo', '--input-range'); Operand = 'File' }
        @{ Script = 'shuf'; Line = "shuf -- '' "; Control = 'shuf -'; Forbidden = @('--echo', '--input-range'); Operand = 'File' }
        @{ Script = 'split'; Line = 'split -- --b'; Control = 'split --b'; Forbidden = @('--bytes'); Operand = 'File' }
        @{ Script = 'split'; Line = 'split -- --bytes '; Control = 'split --bytes '; Forbidden = @('1K', '1M'); Operand = 'Value' }
        @{ Script = 'stat'; Line = 'stat -- --format '; Control = 'stat --format '; Forbidden = @('%n', '%s'); Operand = 'File' }
        @{ Script = 'sum'; Line = 'sum -- --h'; Control = 'sum --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'tac'; Line = 'tac -- --h'; Control = 'tac --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'tail'; Line = 'tail -- --he'; Control = 'tail --he'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'tar'; Line = 'tar -c -- --format=p'; Control = 'tar -c --format=p'; Forbidden = @('--format=pax', '--format=paxr'); Operand = 'File' }
        @{ Script = 'touch'; Line = 'touch -- -'; Control = 'touch -'; Forbidden = @('--date', '--no-create'); Operand = 'File' }
        @{ Script = 'truncate'; Line = 'truncate -- -'; Control = 'truncate -'; Forbidden = @('--no-create', '--size'); Operand = 'File' }
        @{ Script = 'tr'; Line = 'tr -- -d'; Control = 'tr -d'; Forbidden = @('-d'); Operand = 'Value' }
        @{ Script = 'tr'; Line = 'tr a -d'; Control = 'tr -d'; Forbidden = @('-d'); Operand = 'Value' }
        @{ Script = 'tsort'; Line = 'tsort -- --h'; Control = 'tsort --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'tty'; Line = 'tty -- '; Control = 'tty -'; Forbidden = @('--silent', '--help'); Operand = 'Value' }
        @{ Script = 'uname'; Line = 'uname -- --h'; Control = 'uname --h'; Forbidden = @('--hardware-platform', '--help'); Operand = 'Value' }
        @{ Script = 'unexpand'; Line = 'unexpand -- --h'; Control = 'unexpand --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'uniq'; Line = 'uniq -- --h'; Control = 'uniq --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'unlink'; Line = 'unlink -- --h'; Control = 'unlink --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'uptime'; Line = 'uptime -- --h'; Control = 'uptime --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'vdir'; Line = 'vdir -- --h'; Control = 'vdir --h'; Forbidden = @('--human-readable', '--help'); Operand = 'File' }
        @{ Script = 'wc'; Line = 'wc -- --h'; Control = 'wc --h'; Forbidden = @('--help'); Operand = 'File' }
        @{ Script = 'wc'; Line = 'wc -- --total=a'; Control = 'wc --total=a'; Forbidden = @('--total=auto', '--total=always'); Operand = 'File' }
        @{ Script = 'yes'; Line = 'yes -- --he'; Control = 'yes --he'; Forbidden = @('--help'); Operand = 'Value' }
        # Only the first -- is special: a second one is the first operand, so p is the enum operand.
        @{ Script = 'comfy_cli'; Line = 'comfy-cli -- -- p'; Control = 'comfy-cli -- a p'; Forbidden = @(); Require = @('plain'); Operand = 'Value' }
    )
    foreach ($probe in $script:d1Probes) {
        if (-not $probe.ContainsKey('Require')) {
            $probe.Require = @()
        }
    }
}

Describe 'Ledger D1: a committed -- ends option dispatch' {
    BeforeAll {
        $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
        $script:FixturePath = Join-Path -Path $TestDrive -ChildPath 'operands'
        $script:EmptyToolPath = Join-Path -Path $TestDrive -ChildPath 'no-tools'
        $null = [System.IO.Directory]::CreateDirectory($script:FixturePath)
        $null = [System.IO.Directory]::CreateDirectory($script:EmptyToolPath)
        [System.IO.File]::WriteAllText((Join-Path -Path $script:FixturePath -ChildPath 'plain.txt'), '')
        $script:FixtureNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        $null = $script:FixtureNames.Add('plain.txt')

        # No native tool can be found, so no help probe or listing starts a process.
        $script:SavedPath = $env:PATH
        $env:PATH = $script:EmptyToolPath

        # Fixed help text through each script's own capture function (After) or a git
        # function and Get-Command resolver (Before).
        $script:Stubs = @{
            curl      = @{ After = {
                    function Invoke-CurlCapture {
                        param([string[]]$Arguments)
                        if ($Arguments -contains 'all') {
                            ' -x, --proxy <[protocol://]host[:port]>  Use this proxy'
                            '     --proto <protocols>  Enable/disable PROTOCOLS'
                            ' -o, --output <file>  Write to file instead of stdout'
                        }
                    }
                }
            }
            # On each Tab the Git script resolves git as an Application and runs that path: this
            # runspace's Get-Command answers with the bare name, which runs the git function below.
            Git       = @{ Before = {
                    function Get-Command {
                        [CmdletBinding()]
                        param([string[]]$Name, [object]$CommandType)
                        if ($Name -contains 'git') { [pscustomobject]@{ Name = 'git'; Source = 'git' } }
                    }
                    function git {
                        if (@($args | Where-Object { $_ -like '--list-cmds=*' }).Count -gt 0) {
                            'add'; 'diff'; 'log'
                            return
                        }
                        if ($args -contains 'log' -and $args -contains '-h') {
                            'usage: git log [<options>] [<revision-range>] [[--] <path>...]'
                            ''
                            '    -q, --[no-]quiet      suppress diff output'
                            '    --[no-]source         show source'
                            '    --stat[=<width>]      generate diffstat'
                        }
                    }
                }
            }
            # go's only launch is in Get-GoText, which this replaces; the resolver returns a
            # name that is never started.
            go        = @{ After = {
                    function Resolve-GoExecutablePath { 'go-stub' }
                    function Get-GoText {
                        param([string]$CacheKey, [string[]]$Arguments)
                        switch ($CacheKey) {
                            'help:<root>' { "Usage:`n`n`tgo <command> [arguments]`n`nThe commands are:`n`n`tbuild       compile packages and dependencies`n" }
                            'help:build' { "usage: go build [-o output] [build flags] [packages]`n`nBuild compiles the packages named by the import paths.`n`n`t-mod mode`n`t`tmodule download mode to use: readonly, vendor, or mod.`n" }
                            'help:buildmode' { "`t-buildmode=archive`n`t-buildmode=exe`n" }
                            default { '' }
                        }
                    }
                }
            }
            grep      = @{ After = {
                    function Invoke-GrepCapture {
                        param([string[]]$Arguments)
                        if ($Arguments -contains '--version') {
                            'grep (GNU grep) 3.11'
                            return
                        }
                        'Usage: grep [OPTION]... PATTERNS [FILE]...'
                        ''
                        'Pattern selection and interpretation:'
                        '  -E, --extended-regexp     PATTERNS are extended regular expressions'
                        '  -e, --regexp=PATTERNS     use PATTERNS for matching'
                        ''
                        'Output control:'
                        '  -c, --count               print only a count of selected lines per FILE'
                        '      --color[=WHEN]        use markers to highlight the matching strings;'
                        '                            WHEN is ''always'', ''never'', or ''auto'''
                        '      --help                display this help text and exit'
                    }
                }
            }
            grok      = @{ After = {
                    function Get-GrokRootHelpOutput {
                        "Usage: grok [OPTIONS] [PROMPT]`n`nArguments:`n  [PROMPT]  Initial prompt`n`nOptions:`n  -m, --model <MODEL>  Model to use`n  -h, --help           Print help`n"
                    }
                    function Get-GrokSubcommandHelpOutput { '' }
                }
            }
            npm       = @{ After = {
                    function Invoke-NpmCommandCapture {
                        param([string[]]$Arguments)
                        if ($Arguments[-1] -ne '--help') {
                            return
                        }
                        'Run arbitrary package scripts'
                        ''
                        'Usage:'
                        'npm run-script <command> [-- <args>]'
                        ''
                        'Options:'
                        '[-w|--workspace <workspace-name> [-w|--workspace <workspace-name> ...]]'
                        '[--if-present] [--ignore-scripts] [--loglevel <silent|error|warn|notice>]'
                        ''
                        'aliases: run, rum, urn'
                    }
                }
            }
            pnpm      = @{ After = {
                    function Get-PnpmHelpText {
                        param([string[]]$CommandPath)
                        if (@($CommandPath).Count -eq 0) {
                            return "Usage: pnpm [command] [flags]`n`nCommands:`n  run    Runs a defined package script`n"
                        }
                        if ($CommandPath[0] -ne 'run') {
                            return ''
                        }
                        "Usage: pnpm run <command> [<args>...]`n`nOptions:`n      --if-present                  Avoid exiting with a non-zero exit code when the script is undefined`n      --reporter <name>             Output reporter`n          [possible values: append-only, default, ndjson, silent]`n"
                    }
                }
            }
            rg        = @{ After = {
                    function Invoke-RgCapture {
                        param([string[]]$Arguments)
                        if ($Arguments -notcontains '--help') {
                            return
                        }
                        'OPTIONS:'
                        '    -e, --regexp=PATTERN'
                        '        A pattern to search for.'
                        ''
                        '    --engine=ENGINE'
                        '        Specify which regular expression engine to use: default, pcre2 or auto.'
                    }
                }
            }
            # bsdtar flavor without running tar --version.
            tar       = @{ After = {
                    function Resolve-TarCommandName {
                        $script:TarCompletionCatalog.Flavor = 'bsdtar'
                        $script:TarCompletionCatalog.CommandName = 'tar'
                        'tar'
                    }
                }
            }
            wc        = @{ After = {
                    function Invoke-WcCapture {
                        'Usage: wc [OPTION]... [FILE]...'
                        '  -c, --bytes            print the byte counts'
                        '  -l, --lines            print the newline counts'
                        '      --total=WHEN       when to print a line with total counts;'
                        '                           WHEN can be: auto, always, only, never'
                        '      --help        display this help and exit'
                    }
                }
            }
            # Two positionals, free text then an enum, built from in-memory help nodes.
            comfy_cli = @{ After = {
                    $fixtureTree = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
                    Add-ComfyCliNode -Command @{
                        params      = @(
                            @{ name = 'text'; param_kind = 'argument'; type = 'str'; help = 'Free text'; is_flag = $false }
                            @{ name = 'mode'; param_kind = 'argument'; type = 'str'; help = '[plain|fancy] Output mode'; is_flag = $false }
                        )
                        subcommands = @{}
                    } -Path '' -Tree $fixtureTree
                    $script:ComfyCliCompletionCache.Tree = $fixtureTree
                }
            }
        }

        $script:Shells = @{}

        function Get-D1Shell {
            # Loads one completer script, once, into its own runspace and captures its scriptblock.
            param([string]$Script)

            if ($script:Shells.ContainsKey($Script)) {
                return $script:Shells[$Script]
            }

            $stub = $script:Stubs[$Script]
            $before = if ($stub -and $stub.Before) { $stub.Before.ToString() } else { '' }
            $after = if ($stub -and $stub.After) { $stub.After.ToString() } else { '' }
            $shell = [powershell]::Create()
            $script:Shells[$Script] = $shell
            $null = $shell.AddScript({
                    param($Path, $Directory, $Before, $After)
                    $global:D1Completer = $null
                    function Register-ArgumentCompleter {
                        param([switch]$Native, [string[]]$CommandName, [scriptblock]$ScriptBlock)
                        $global:D1Completer = $ScriptBlock
                    }
                    if ($Before) { . ([scriptblock]::Create($Before)) }
                    . $Path
                    if ($After) { . ([scriptblock]::Create($After)) }
                    Set-Location -LiteralPath $Directory
                }).AddArgument((Join-Path -Path $script:RepoRoot -ChildPath "${Script}_completer/${Script}_completer.ps1")).
                AddArgument($script:FixturePath).AddArgument($before).AddArgument($after).Invoke()
            $shell.HadErrors | Should -BeFalse -Because "the $Script completer loads without errors"
            $shell
        }

        function Get-D1Word {
            # The word under a cursor at the end of the line: empty after a trailing space.
            param([string]$Line)

            if ($Line -match '\s$') { '' } else { ($Line -split '\s+')[-1] }
        }

        function Get-D1Completion {
            # Calls the captured completer the way the engine does, for a cursor at the end of the line.
            param([string]$Script, [string]$Line)

            $shell = Get-D1Shell -Script $Script
            $shell.Commands.Clear()
            $shell.Streams.ClearStreams()
            $probe = $shell.AddScript({
                    param($Line)
                    $cursor = $Line.Length
                    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Line, [ref]$null, [ref]$null)
                    $command = $ast.FindAll({
                            $args[0] -is [System.Management.Automation.Language.CommandAst] -and $args[0].Extent.StartOffset -le $cursor
                        }, $true) | Select-Object -Last 1
                    $last = $command.CommandElements[-1]
                    $word = if ($command.CommandElements.Count -gt 1 -and $last.Extent.EndOffset -eq $cursor) { $last.Extent.Text } else { '' }

                    $output = @(& $global:D1Completer $word $command $cursor)
                    $results = foreach ($item in $output) {
                        if ($item -is [System.Management.Automation.CompletionResult]) {
                            [pscustomobject]@{ Text = $item.CompletionText; List = $item.ListItemText }
                        }
                    }
                    [pscustomobject]@{ Count = $output.Count; Results = @($results) }
                }).AddArgument($Line).Invoke() | Select-Object -First 1

            @($shell.Streams.Error) | Should -BeNullOrEmpty -Because "completing [$Line] writes no error"
            $probe
        }

        function ConvertFrom-D1CompletionText {
            # The argument a candidate inserts, without its quotes and without a leading ./ or .\ anchor.
            param([string]$Text)

            $value = $Text
            if ($Text -match ('^[''"' + [char]0x2018 + '-' + [char]0x201E + ']')) {
                $tokens = $null
                $null = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$null)
                if ($tokens[0] -is [System.Management.Automation.Language.StringToken]) {
                    $value = $tokens[0].Value
                }
            }

            $value -replace '^\.[\\/]', ''
        }
    }

    AfterAll {
        foreach ($shell in $script:Shells.Values) {
            $shell.Dispose()
        }
        $env:PATH = $script:SavedPath
    }

    It '<Script>: [<Line>] offers operands or nothing' -ForEach $d1Probes {
        $word = Get-D1Word -Line $Line
        if ($word.StartsWith('-')) {
            $fixtureName = $word + 'fixture.txt'
            if ($script:FixtureNames.Add($fixtureName)) {
                [System.IO.File]::WriteAllText((Join-Path -Path $script:FixturePath -ChildPath $fixtureName), '')
            }
        }

        $probe = Get-D1Completion -Script $Script -Line $Line
        $problems = [System.Collections.Generic.List[string]]::new()
        $completesFixture = $false
        foreach ($result in $probe.Results) {
            $value = ConvertFrom-D1CompletionText -Text $result.Text
            $namesFixture = $script:FixtureNames.Contains($value)
            if ($namesFixture -and $value.StartsWith($word, [System.StringComparison]::Ordinal)) {
                $completesFixture = $true
            }

            # A named placeholder may be the list text of a candidate that inserts a quoted
            # literal or the typed word, but never inserted text itself.
            $insertsLiteral = $result.Text -match ('^[''"' + [char]0x2018 + '-' + [char]0x201E + ']') -or $result.Text -ceq $word
            if ($Forbidden -ccontains $result.Text -or ($Forbidden -ccontains $result.List -and -not $insertsLiteral)) {
                $problems.Add("[$($result.Text)] ($($result.List)) is named by the ledger row")
            } elseif ($value.StartsWith('-') -and $result.Text -cne $word -and -not $namesFixture) {
                $problems.Add("[$($result.Text)] is an option or option value")
            }
        }

        foreach ($required in $Require) {
            if (@($probe.Results.Text) -cnotcontains $required) {
                $problems.Add("[$required] is missing")
            }
        }

        # Nothing at all leaves the word to PowerShell's file completion, which lists the fixture.
        if ($Operand -eq 'File' -and $word.StartsWith('-') -and -not $completesFixture -and $probe.Count -gt 0) {
            $problems.Add("the dash-leading fixture '$($word)fixture.txt' neither completes nor is left to file completion")
        }

        $problems | Should -BeNullOrEmpty -Because ("after a committed -- every word is an operand:`n" + ($problems -join "`n") + "`n")

        # The same probe without the -- still offers what the probe forbids or requires, so it is not vacuous.
        $controlProbe = Get-D1Completion -Script $Script -Line $Control
        $offered = @($controlProbe.Results.Text) + @($controlProbe.Results.List)
        foreach ($expected in @($Forbidden) + @($Require)) {
            $offered | Should -Contain $expected -Because "[$Control] offers it, so the catalog is live"
        }
    }
}
