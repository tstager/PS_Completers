#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

<#
.SYNOPSIS
Regression tests for ledger classes C1 and C2 of the v1.3.1 completer review.

.DESCRIPTION
docs/completer-review-ledger-1.3.1.md defines two shared tests that this file implements,
with one table entry per ledger row:

- C1 (dynamic value not inserted as one literal argument): discovered names carrying each
  argument-mode metacharacter (whitespace, $, backtick, ;, |, #, parentheses, braces,
  ASCII and typographic quotes, <, >, &, comma, @) are fed to the completer through stubbed
  discovery. Each accepted line must reparse to one command whose new element is a constant
  holding the original value. Rows whose values are built into the script (separators,
  starters, examples) assert the same for those values.
- C2 (placeholder inserted as command text): every candidate offered in the row's slot is
  accepted and reparsed. The line must parse to one command (no pipeline, no statement
  separator, no redirection) and every new element must be a constant: no splatting, no
  variable, no subexpression. The FR4 cases of the final PR review (psshutdown -e, bare
  @file in psinfo, psloglist and pspasswd, psloglist's computer-list example, copilot's
  tool pattern) and the FR2 empty password slots get the same check, as do the placeholder
  sites the final review found outside the ledger (curl, grep, findstr, procdump, psping,
  pi, apm, opencode, cargo-binstall, claude, autorunsc and the PsTools password and target
  slots). A candidate that leaves the line as typed inserts nothing and is not checked.
  FileLines run in the fixture folder and assert that no file name is offered: an unmatched
  netsh remote name, and every FR2 password slot (typed or empty). FixtureLines run the
  '@file' slots in the fixture folder, so the path-based @file candidates built from the
  metacharacter names are offered and reparsed too.

Accepting a candidate means what PSReadLine does: the line up to ReplacementIndex, the
CompletionText, then the text after the replaced span. A candidate that deliberately leaves
its quote open (a progressive filter or identity prefix) is closed with its own quote
character before the reparse, as finishing the word would. A number literal counts as a
constant because a native command receives it as typed.

Each script is dot-sourced once into its own runspace. Before it loads, Get-Command is
shadowed so that no tool resolves unless the row names it, and a named tool resolves to a
path that does not exist; Get-Process, Get-Service, Get-LocalUser, Get-LocalGroup,
Get-WinEvent, Get-NetAdapter and Get-CimInstance are shadowed with fixture data or nothing.
After it loads, the script's own discovery helpers are replaced with fixture stubs. No
native tool starts, nothing touches the network, and the location is a test-drive folder
holding only the fixtures a row needs. The env and printenv rows read variables that
BeforeAll sets in this process and AfterAll removes.

Run it in its own profile-free process:

    pwsh -NoProfile -Command "Invoke-Pester -Path ./tests/Review.LiteralInsertion.Tests.ps1 -Output Detailed"
#>

BeforeDiscovery {
    # One entry per ledger row. Expect holds '{0}' for each fixture name; Values lists the
    # literal values a static row must insert. Fixtures picks the name set: Names for
    # stubbed discovery, Files for names that exist on disk. Path accepts a leading .\ or ./
    # and a trailing separator. WindowsOnly gives the reason a probe is skipped elsewhere.
    $script:c1Rows = @(
        @{ Script = 'RegDelNull'; Source = 'B4 #108'; Observation = 'registry key names'; Probes = @(
                @{ Line = 'RegDelNull HKCU\Fx'; Expect = 'HKCU\{0}\' }) }
        @{ Script = 'rustfmt'; Source = 'B4 #115'; Observation = 'file names'; Fixtures = 'Files'; Probes = @(
                @{ Line = 'rustfmt Fx'; Expect = '{0}.rs'; Path = $true }) }
        @{ Script = 'sc'; Source = 'B4 #121'; Observation = 'service names'; Probes = @(
                @{ Line = 'sc.exe start Fx'; Expect = '{0}' }) }
        @{ Script = 'tasklist'; Source = 'B5 #144'; Observation = 'window titles in a filter expression'; Probes = @(
                @{ Line = 'tasklist /FI "WINDOWTITLE eq Fx'; Expect = 'WINDOWTITLE eq {0}' }) }
        @{ Script = 'tskill'; Source = 'B5 #150'; Observation = 'process names'; Probes = @(
                @{ Line = 'tskill Fx'; Expect = '{0}' }) }
        @{ Script = 'wevtutil'; Source = 'B6 #162'; Observation = 'directory names'; Fixtures = 'Files'; Probes = @(
                @{ Line = 'wevtutil.exe im Fx'; Expect = '{0}'; Path = $true }) }
        @{ Script = 'where'; Source = 'B6 #163'; Observation = 'directory names and PATH executables'; Fixtures = 'Files'; Probes = @(
                @{ Line = 'where.exe /R Fx'; Expect = '{0}'; Path = $true; WindowsOnly = 'where.exe exists only on Windows, and its /R directory completion only accepts drive-letter roots' }
                @{ Line = 'where.exe Fx'; Expect = '{0}.exe' }) }
        @{ Script = 'xargs'; Source = 'B6 #173'; Observation = 'child executable names'; Probes = @(
                @{ Line = 'xargs Fx'; Expect = '{0}' }) }
        @{ Script = 'accesschk'; Source = 'B1 M14'; Observation = 'object root \RPC Control'; Probes = @(
                @{ Line = 'accesschk -o \RPC'; Values = @('\RPC Control') }) }
        @{ Script = 'cmd'; Source = 'B1 M11'; Observation = 'PATH executable names'; Probes = @(
                @{ Line = 'cmd /C Fx'; Expect = '{0}.exe' }) }
        @{ Script = 'dotnet'; Source = 'B2 M1'; Observation = 'live SDK values'; Probes = @(
                @{ Line = 'dotnet build --verbosity Fx'; Expect = '{0}' }) }
        @{ Script = 'env'; Source = 'B2 M1'; Observation = 'variable names after -u'; Probes = @(
                @{ Line = 'env -u Fx'; Expect = '{0}' }) }
        @{ Script = 'fsutil'; Source = 'B2 M1'; Observation = 'repair log names'; Probes = @(
                @{ Line = 'fsutil repair enumerate C: '; Values = @('$corrupt', '$verify') }) }
        @{ Script = 'gawk'; Source = 'B2 M1'; Observation = 'field separators'; Probes = @(
                @{ Line = 'gawk -F '; Values = @(',', ';', '|') }) }
        @{ Script = 'gh_cli'; Source = 'B2 M1'; Observation = 'api endpoint templates'; Probes = @(
                @{ Line = 'gh api re'; Values = @('repos/{owner}/{repo}', 'repos/{owner}/{repo}/issues') }) }
        @{ Script = 'groff'; Source = 'B2 M1'; Observation = 'typed -d value'; Probes = @(
                @{ Line = "groff -d 'hello world'"; Values = @('hello world') }) }
        @{ Script = 'handle'; Source = 'B2 M1'; Observation = 'process names'; Probes = @(
                @{ Line = 'handle -p Fx'; Expect = '{0}' }) }
        @{ Script = 'icacls'; Source = 'B2 M1'; Observation = 'identities'; Probes = @(
                @{ Line = 'icacls x /grant Fx'; Expect = '{0}:' }) }
        @{ Script = 'ipconfig'; Source = 'B2 M1'; Observation = 'adapter names'; Probes = @(
                @{ Line = 'ipconfig /renew Fx'; Expect = '{0}' }) }
        @{ Script = 'jq'; Source = 'B2 M1'; Observation = 'filter starters'; Probes = @(
                @{ Line = 'jq ma'; Values = @('map(') }) }
        @{ Script = 'listdlls'; Source = 'B2 M1'; Observation = 'process names'; Probes = @(
                @{ Line = 'listdlls Fx'; Expect = '{0}' }) }
        @{ Script = 'npm'; Source = 'B3 M10'; Observation = 'script names'; Probes = @(
                @{ Line = 'npm run Fx'; Expect = '{0}' }) }
        @{ Script = 'numfmt'; Source = 'B3 M10'; Observation = 'delimiters'; Probes = @(
                @{ Line = 'numfmt -d '; Values = @(',', ';', '|') }) }
        @{ Script = 'playwright_cli'; Source = 'B3 M10'; Observation = 'JavaScript templates'; Probes = @(
                @{ Line = 'playwright-cli eval '; Values = @('() => { }', '(element) => { }') }) }
        @{ Script = 'printenv'; Source = 'B3 M10'; Observation = 'variable names'; Probes = @(
                @{ Line = 'printenv Fx'; Expect = '{0}' }) }
        @{ Script = 'procdump'; Source = 'B3 M10'; Observation = 'process names and counter examples'; Probes = @(
                @{ Line = 'procdump Fx'; Expect = '{0}' }
                @{ Line = 'procdump -p '; Values = @('\Processor(_Total)\% Processor Time', '\Process(*)\Handle Count') }) }
        @{ Script = 'pskill'; Source = 'B3 M10'; Observation = 'process names'; Probes = @(
                @{ Line = 'pskill Fx'; Expect = '{0}' }) }
        @{ Script = 'psmux'; Source = 'B3 M10'; Observation = 'PATH executables and format variables'; Probes = @(
                @{ Line = 'psmux run-shell Fx'; Expect = '{0}.exe' }
                @{ Line = 'psmux display-message '; Values = @('#S', '#W') }) }
        @{ Script = 'psservice'; Source = 'B4 #98'; Observation = 'service names'; Probes = @(
                @{ Line = 'psservice start Fx'; Expect = '{0}' }) }
        @{ Script = 'reg'; Source = 'B4 #110'; Observation = 'separator hints'; Probes = @(
                @{ Line = 'reg query HKCU /se '; Values = @('#', ';', '|', ',') }) }
        @{ Script = 'scoop'; Source = 'B4 #120'; Observation = 'shim names'; Probes = @(
                @{ Line = 'scoop which Fx'; Expect = '{0}' }) }
        @{ Script = 'seq'; Source = 'B4 #124'; Observation = 'separators'; Probes = @(
                @{ Line = 'seq -s '; Values = @(';', ',') }) }
        @{ Script = 'wc'; Source = 'B5 #160'; Observation = 'quoted --total value on an enum miss'; Probes = @(
                @{ Line = "wc --total 'two words'"; Values = @('two words') }) }
        @{ Script = 'wslconfig'; Source = 'B6 #168'; Observation = 'distribution names'; Probes = @(
                @{ Line = 'wslconfig /s Fx'; Expect = '{0}' }) }
        @{ Script = 'wslc'; Source = 'B6 #169'; Observation = 'session names'; Probes = @(
                @{ Line = 'wslc --session Fx'; Expect = '{0}' }) }
        @{ Script = 'wsl'; Source = 'B6 #170'; Observation = 'distribution names'; Probes = @(
                @{ Line = 'wsl -d Fx'; Expect = '{0}' }) }
        @{ Script = 'wtcli'; Source = 'B6 #171'; Observation = 'profile names, including angle brackets'; Probes = @(
                @{ Line = 'wtcli new-tab -p Fx'; Expect = '{0}' }) }
        @{ Script = 'wt'; Source = 'B6 #172'; Observation = 'profile names'; Probes = @(
                @{ Line = 'wt -p Fx'; Expect = '{0}' }) }
    )

    # One entry per ledger row, then the FR2 and FR4 cases of the final PR review.
    $script:c2Rows = @(
        @{ Script = 'du'; Source = 'B2 M1'; Lines = @('du --exclude ') }
        @{ Script = 'expr'; Source = 'B2 M1'; Lines = @('expr match abc ') }
        @{ Script = 'factor'; Source = 'B2 M1'; Lines = @('factor ') }
        @{ Script = 'groff'; Source = 'B2 M1'; Lines = @('groff -F ') }
        @{ Script = 'grok'; Source = 'B2 M1'; Lines = @('grok --model ', 'grok -m ') }
        @{ Script = 'handle'; Source = 'B2 M1'; Lines = @('handle -p "Demo App" ') }
        @{ Script = 'head'; Source = 'B2 M1'; Lines = @('head -n ') }
        @{ Script = 'psshutdown'; Source = 'B4 #99'; Lines = @('psshutdown '); FixtureLines = @('psshutdown @'); FixtureWindowsOnly = 'psshutdown is a Windows-only tool whose @file listing only accepts drive-letter roots' }
        @{ Script = 'qwen'; Source = 'B4 #105'; Lines = @('qwen --model ') }
        @{ Script = 'shellrunas'; Source = 'B5 #130'; Lines = @('shellrunas tool.exe ') }
        @{ Script = 'shred'; Source = 'B5 #131'; Lines = @('shred -n ', 'shred -s ') }
        @{ Script = 'shuf'; Source = 'B5 #132'; Lines = @('shuf -n ', 'shuf -i ') }
        @{ Script = 'strings'; Source = 'B5 #137'; Lines = @('strings ') }
        @{ Script = 'systeminfo'; Source = 'B5 #139'; Lines = @('systeminfo /p ', 'systeminfo /s ', 'systeminfo /u ') }
        @{ Script = 'unexpand'; Source = 'B5 #154'; Lines = @('unexpand -t ') }
        @{ Script = 'uniq'; Source = 'B5 #155'; Lines = @('uniq --skip-fields ', 'uniq -f ') }
        @{ Script = 'uv'; Source = 'B5 #158'; Lines = @('uv -m ', 'uv --label ') }
        @{ Script = 'vdir'; Source = 'B5 #159'; Lines = @('vdir --width ', 'vdir --hide ') }
        @{ Script = 'xargs'; Source = 'B6 #173'; Lines = @('xargs -n ') }
        @{ Script = 'yes'; Source = 'B6 #175'; Lines = @('yes ') }
        @{ Script = 'zip'; Source = 'B6 #176'; Lines = @('zip -P ') }
        @{ Script = 'markitdown'; Source = 'B3 L1'; Lines = @('markitdown ', 'markitdown --cu-analyzer ', 'markitdown --cu-endpoint ') }
        @{ Script = 'mktemp'; Source = 'B3 L1'; Lines = @('mktemp --suffix ') }
        @{ Script = 'netsh'; Source = 'B3 L1'; Lines = @('netsh -u ', 'netsh -r probe.invalid -u '); FileLines = @('netsh -r Fx') }
        @{ Script = 'psexec'; Source = 'B3 L1'; Lines = @('psexec '); FixtureLines = @('psexec @') }
        @{ Script = 'testlimit'; Source = 'B5 #145'; Lines = @('testlimit -c ', 'testlimit -c x') }
        @{ Script = 'test'; Source = 'B5 #146'; Lines = @('test -n ') }
        @{ Script = 'touch'; Source = 'B5 #147'; Lines = @('touch -t ', 'touch -d ') }
        @{ Script = 'truncate'; Source = 'B5 #148'; Lines = @('truncate -s ') }
        @{ Script = 'psshutdown'; Source = 'FR4'; Lines = @('psshutdown -e ') }
        @{ Script = 'psinfo'; Source = 'FR4'; Lines = @('psinfo '); FixtureLines = @('psinfo @') }
        @{ Script = 'psloglist'; Source = 'FR4'; Lines = @('psloglist ', 'psloglist \\probe.invalid,'); FixtureLines = @('psloglist @') }
        @{ Script = 'pspasswd'; Source = 'FR4'; Lines = @('pspasswd '); FixtureLines = @('pspasswd @'); FixtureWindowsOnly = 'pspasswd is a Windows-only tool whose @file listing only accepts drive-letter roots' }
        @{ Script = 'copilot'; Source = 'FR4'; Lines = @('copilot --allow-tool ', 'copilot --deny-tool ') }
        # FR2: a password slot also offers no file name from a folder full of them.
        @{ Script = 'pslist'; Source = 'FR2'; Lines = @('pslist \\probe.invalid -u admin -p '); FileLines = @('pslist \\probe.invalid -u admin -p ', 'pslist \\probe.invalid -u admin -p Fx') }
        @{ Script = 'psloglist'; Source = 'FR2'; Lines = @('psloglist \\probe.invalid -u admin -p '); FileLines = @('psloglist \\probe.invalid -u admin -p ', 'psloglist \\probe.invalid -u admin -p Fx') }
        @{ Script = 'pspasswd'; Source = 'FR2'; Lines = @('pspasswd \\probe.invalid -u admin -p ', 'pspasswd \\probe.invalid admin '); FileLines = @('pspasswd \\probe.invalid -u admin -p ', 'pspasswd \\probe.invalid admin ', 'pspasswd \\probe.invalid admin Fx') }
        # Placeholders the final review found outside the ledger: each is menu text only.
        @{ Script = 'psfile'; Source = 'review: C2 outside the ledger'; Lines = @('psfile ', 'psfile \\probe.invalid -u admin -p ', 'psfile \\probe.invalid -u '); FileLines = @('psfile \\probe.invalid -u admin -p ') }
        @{ Script = 'psgetsid'; Source = 'review: C2 outside the ledger'; Lines = @('psgetsid ', 'psgetsid \\probe.invalid -u admin -p '); FixtureLines = @('psgetsid @'); FileLines = @('psgetsid \\probe.invalid -u admin -p ') }
        @{ Script = 'pssuspend'; Source = 'review: C2 outside the ledger'; Lines = @('pssuspend ', 'pssuspend \\probe.invalid -u admin -p '); FileLines = @('pssuspend \\probe.invalid -u admin -p ') }
        @{ Script = 'psservice'; Source = 'review: C2 outside the ledger'; Lines = @('psservice \\probe.invalid -u admin -p '); FileLines = @('psservice \\probe.invalid -u admin -p ') }
        @{ Script = 'schtasks'; Source = 'review: C2 outside the ledger'; Lines = @('schtasks /Query /S ', 'schtasks /Query /S probe.invalid /U admin /P '); FileLines = @('schtasks /Query /S probe.invalid /U admin /P ') }
        @{ Script = 'tasklist'; Source = 'review: B2 outside the ledger'; Lines = @('tasklist /S probe.invalid /U admin /P '); FileLines = @('tasklist /S probe.invalid /U admin /P ', 'tasklist /S probe.invalid /U admin /P Fx') }
        @{ Script = 'autorunsc'; Source = 'review: C2 outside the ledger'; Lines = @('autorunsc ') }
        @{ Script = 'curl'; Source = 'review: C2 outside the ledger'; Lines = @('curl ', 'curl -- ', 'curl -H ', 'curl -u ') }
        @{ Script = 'grep'; Source = 'review: C2 outside the ledger'; Lines = @('grep ', 'grep -- ', 'grep -e ') }
        @{ Script = 'findstr'; Source = 'review: C2 outside the ledger'; Lines = @('findstr ', 'findstr /c:') }
        @{ Script = 'procdump'; Source = 'review: C2 outside the ledger'; Lines = @('procdump ', 'procdump Fx ', 'procdump -mc ', 'procdump -u ') }
        @{ Script = 'psping'; Source = 'review: C2 outside the ledger'; Lines = @('psping ', 'psping -t ') }
        @{ Script = 'pi'; Source = 'review: C2 outside the ledger'; Lines = @('pi ', 'pi -- ', 'pi @') }
        @{ Script = 'apm'; Source = 'review: C2 outside the ledger'; Lines = @('apm install ', 'apm install -- ') }
        @{ Script = 'opencode'; Source = 'review: C2 outside the ledger'; Lines = @('opencode run ', 'opencode run -- ') }
        @{ Script = 'cargo_binstall'; Source = 'review: C2 outside the ledger'; Lines = @('cargo-binstall ') }
        @{ Script = 'claude'; Source = 'review: C2 outside the ledger'; Lines = @('claude --name ', 'claude --max-budget-usd ', 'claude --name=') }
    )
}

Describe 'Completers insert literal arguments (ledger C1 and C2)' {
    BeforeAll {
        $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent

        $rsquo = [char]0x2019
        $ldquo = [char]0x201C
        # Names for stubbed discovery, and the subset a file system accepts on every platform.
        $script:FixtureNames = @(
            'Fx sp ace', 'Fx$var', 'Fx`tick', 'Fx;semi', 'Fx|pipe', 'Fx#hash', 'Fx(paren)', 'Fx{brace}',
            "Fx'apos", "Fx${rsquo}typo", "Fx${ldquo}dq", 'Fx"dq', 'Fx <dev>', 'Fx&amp', 'Fx,comma', 'Fx@at'
        )
        $script:FileFixtureNames = @($script:FixtureNames | Where-Object { $_ -notmatch '[|"<>]' })

        $script:EmptyPath = Join-Path -Path $TestDrive -ChildPath 'empty'
        $script:FixturePath = Join-Path -Path $TestDrive -ChildPath 'fixture'
        $null = [System.IO.Directory]::CreateDirectory($script:EmptyPath)
        foreach ($name in $script:FileFixtureNames) {
            $null = [System.IO.Directory]::CreateDirectory((Join-Path -Path $script:FixturePath -ChildPath $name))
            [System.IO.File]::WriteAllText((Join-Path -Path $script:FixturePath -ChildPath "$name.rs"), '')
        }

        # env -u and printenv list the variables of the process they run in.
        foreach ($name in $script:FixtureNames) {
            [System.Environment]::SetEnvironmentVariable($name, 'fixture-value')
        }

        # Runs in each runspace before the script loads. A tool resolves only when the row
        # names it, and then to a path that does not exist, so no process can start.
        $script:SandboxScript = {
            param($Names, $Tools, $AbsentRoot)

            $global:Fx = $Names
            $global:FakeTools = $Tools
            $global:AbsentRoot = $AbsentRoot

            function global:Get-Command {
                param(
                    [string[]]$Name,
                    [Alias('Type')][object[]]$CommandType,
                    [object]$Module,
                    [switch]$All,
                    [int]$TotalCount
                )

                foreach ($commandName in $Name) {
                    if ($global:FakeTools -contains $commandName) {
                        $source = Join-Path -Path $global:AbsentRoot -ChildPath $commandName
                        [pscustomobject]@{
                            Name        = $commandName
                            Source      = $source
                            Path        = $source
                            Definition  = $source
                            CommandType = 'Application'
                            Extension   = [System.IO.Path]::GetExtension($commandName)
                        }
                    }
                }
            }

            function global:Get-Process {
                foreach ($name in $global:Fx) {
                    [pscustomobject]@{ Name = $name; ProcessName = $name; MainWindowTitle = $name; Id = 4242; SessionId = 1; UserName = 'fixture' }
                }
            }

            function global:Get-Service {
                foreach ($name in $global:Fx) {
                    [pscustomobject]@{ Name = $name; ServiceName = $name; DisplayName = $name; Status = 'Running' }
                }
            }

            function global:Get-LocalUser {
                foreach ($name in $global:Fx) {
                    [pscustomobject]@{ Name = $name }
                }
            }

            function global:Get-LocalGroup { }
            function global:Get-WinEvent { }
            function global:Get-NetAdapter { }
            function global:Get-CimInstance { }
        }.ToString()

        # Per script: tools that resolve (to an absent path) and the discovery helpers the
        # script defines that are replaced after it loads.
        $script:Stubs = @{
            RegDelNull = @{ Setup = { function global:Get-RegDelNullChildName { $global:Fx } } }
            rustfmt    = @{ Setup = { function global:Invoke-RustfmtText { } } }
            sc         = @{ Tools = 'sc.exe', 'sc'; Setup = { function global:Invoke-ScHelpText { } } }
            tasklist   = @{ Tools = 'tasklist.exe', 'tasklist'; Setup = { function global:Invoke-TasklistCommandText { } } }
            tskill     = @{ Tools = 'tskill.exe', 'tskill' }
            where      = @{
                Tools = 'where.exe', 'where'
                Setup = {
                    function global:Invoke-WhereHelpText { }
                    function global:Get-WhereExecutableNameList { foreach ($name in $global:Fx) { "$name.exe" } }
                }
            }
            xargs      = @{
                Setup = {
                    function global:Get-XargsHelpText { }
                    function global:Get-XargsCommandNames { $global:Fx }
                }
            }
            cmd        = @{
                Setup = {
                    function global:Get-CmdPathCommandList {
                        foreach ($name in $global:Fx) {
                            [pscustomobject]@{ Name = "$name.exe"; Source = (Join-Path -Path $global:AbsentRoot -ChildPath "$name.exe") }
                        }
                    }
                }
            }
            dotnet     = @{
                Setup = {
                    function global:Get-DotnetLiveCompletion { $global:Fx }
                    function global:Get-DotnetLaunchProfile { }
                }
            }
            fsutil     = @{ Tools = 'fsutil.exe', 'fsutil'; Setup = { function global:Invoke-FsutilHelpText { } } }
            handle     = @{ Tools = 'handle.exe', 'handle'; Setup = { function global:Invoke-HandleHelpText { } } }
            icacls     = @{ Tools = 'icacls.exe', 'icacls'; Setup = { function global:Invoke-IcaclsHelpText { } } }
            ipconfig   = @{
                Tools = 'ipconfig.exe', 'ipconfig'
                Setup = {
                    function global:Invoke-IpconfigHelpText { }
                    function global:Get-IpconfigAdapterNames { $global:Fx }
                }
            }
            listdlls   = @{ Tools = 'listdlls.exe', 'listdlls', 'Listdlls.exe'; Setup = { function global:Update-ListdllsDllCache { } } }
            npm        = @{
                Setup = {
                    function global:Invoke-NpmCommandCapture { }
                    function global:Get-NpmScriptNames { $global:Fx }
                }
            }
            procdump   = @{ Tools = 'procdump.exe', 'procdump' }
            pskill     = @{ Tools = 'pskill.exe', 'pskill' }
            psmux      = @{
                Setup = {
                    function global:Get-PsmuxPathExecutable {
                        foreach ($name in $global:Fx) {
                            [pscustomobject]@{ Name = "$name.exe"; Source = (Join-Path -Path $global:AbsentRoot -ChildPath "$name.exe") }
                        }
                    }
                }
            }
            psservice  = @{ Tools = 'psservice.exe', 'psservice'; Setup = { function global:Get-PsServiceDriverNameList { } } }
            reg        = @{ Tools = 'reg.exe', 'reg'; Setup = { function global:Invoke-RegHelpText { } } }
            scoop      = @{ Setup = { function global:Get-ScoopShimNames { $global:Fx } } }
            wc         = @{
                Tools = 'wc.exe', 'wc'
                Setup = {
                    function global:Invoke-WcCapture {
                        '  -c, --bytes            print the byte counts'
                        '      --files0-from=F    read input from the files specified by'
                        '      --total=WHEN       when to print a line with total counts;'
                        '                           WHEN can be: auto, always, only, never'
                        '  -l, --lines            print the newline counts'
                        '      --help             display this help and exit'
                    }
                }
            }
            wslconfig  = @{
                Setup = {
                    function global:Invoke-WslConfigList { }
                    function global:Get-WslConfigDistributionNames { $global:Fx }
                }
            }
            wslc       = @{
                Setup = {
                    function global:Invoke-WslcCapture { }
                    function global:Get-WslcSessionNames { $global:Fx }
                }
            }
            wsl        = @{
                Tools = 'wsl.exe', 'wsl'
                Setup = {
                    function global:Invoke-WslListQuiet { }
                    function global:Get-WslDistributionNames { $global:Fx }
                }
            }
            wtcli      = @{
                Setup = {
                    function global:Invoke-WtcliCapture {
                        param([string[]]$Arguments, [int]$TimeoutMs)
                        if ($Arguments[0] -eq 'new-tab') {
                            [pscustomobject]@{ Output = "OPTIONS:`n  -h,     --help              Print this help message and exit`n  -p,     --profile TEXT      Profile name or GUID`n"; ExitCode = 0 }
                        }
                    }
                    function global:Get-WtcliProfiles { foreach ($name in $global:Fx) { @{ name = $name; id = '{00000000-0000-0000-0000-000000000000}' } } }
                }
            }
            wt         = @{ Tools = 'wt.exe', 'wt'; Setup = { function global:Get-WtSettingsNames { param([string]$Kind) $global:Fx } } }
            grok       = @{
                Tools = 'grok', 'grok.exe'
                Setup = {
                    function global:Invoke-GrokHelpCapture {
                        param([string]$CommandPath, [string[]]$Arguments)
                        "Usage: grok [OPTIONS]`n`nOptions:`n  -m, --model <MODEL>  Model to use`n  -h, --help           Print help`n"
                    }
                }
            }
            uv         = @{
                Tools = 'uv', 'uv.exe'
                Setup = {
                    function global:Invoke-UvCommand {
                        param([string]$CommandName, [string[]]$Arguments)
                        'Usage: uv [OPTIONS] <COMMAND>'
                        ''
                        'Options:'
                        '  -m, --mode <MODE>    Mode to use [possible values: one, two]'
                        '      --label <LABEL>  A label'
                        '  -h, --help           Print help'
                    }
                }
            }
            zip        = @{
                Tools = 'zip', 'zip.exe'
                Setup = {
                    function global:Invoke-ZipHelpText { }
                    function global:Invoke-ZipProcessText { }
                }
            }
            psloglist  = @{
                Setup = {
                    function global:Invoke-PsLogListCapture { }
                    function global:Get-PsLogListLogNameList { }
                    function global:Get-PsLogListSourceNameList { }
                }
            }
        }

        $script:Shells = @{}

        function Get-CompleterShell {
            # Loads a completer once into its own sandboxed runspace and returns that runspace.
            param([string]$Name)

            if ($script:Shells.ContainsKey($Name)) {
                return $script:Shells[$Name]
            }

            $stub = if ($script:Stubs.ContainsKey($Name)) { $script:Stubs[$Name] } else { @{} }
            $path = Join-Path -Path $script:RepoRoot -ChildPath "${Name}_completer/${Name}_completer.ps1"
            $absentRoot = Join-Path -Path $TestDrive -ChildPath 'absent-tools'

            $shell = [powershell]::Create()
            $script:Shells[$Name] = $shell
            $null = $shell.AddScript($script:SandboxScript).AddArgument([string[]]$script:FixtureNames).AddArgument([string[]]@($stub.Tools)).AddArgument($absentRoot).Invoke()
            $shell.Commands.Clear()
            $null = $shell.AddScript('param($Path) . $Path').AddArgument($path).Invoke()
            if ($stub.Setup) {
                $shell.Commands.Clear()
                $null = $shell.AddScript($stub.Setup.ToString()).Invoke()
            }

            $shell.Streams.Error | Should -BeNullOrEmpty -Because "$Name must load without errors"
            $shell
        }

        function Test-NullAnswerFault {
            # True when an error is the NullReferenceException an engine before 7.7 throws while
            # reading a lone $null answer from a native completer (in
            # CompletionCompleters.InvokeScriptArgumentCompleter; the frame may be inlined).
            param([System.Management.Automation.ErrorRecord]$ErrorRecord)

            for ($exception = $ErrorRecord.Exception; $exception; $exception = $exception.InnerException) {
                if ($exception -is [System.NullReferenceException] -and "$($exception.StackTrace)" -match 'System\.Management\.Automation\.CompletionCompleters\.') {
                    return $true
                }
            }

            $false
        }

        function Invoke-Completion {
            param(
                [string]$Name,
                [string]$Line,
                [string]$Location
            )

            $shell = Get-CompleterShell -Name $Name
            $shell.Commands.Clear()
            # The runspace is shared by every line of a script, so an earlier line's error must not
            # be read as this line's.
            $shell.Streams.ClearStreams()
            $result = $shell.AddScript(
                'param($Line, $Location) Set-Location -LiteralPath $Location; TabExpansion2 -inputScript $Line -cursorColumn $Line.Length'
            ).AddArgument($Line).AddArgument($Location).Invoke()

            # PowerShell 7.7 takes a lone $null from a native completer as a handled no-result.
            # Older engines dereference it in InvokeScriptArgumentCompleter, so CompleteInput throws
            # a NullReferenceException before its file completion runs (PSReadLine swallows it and
            # Tab does nothing). There, that error alone is the engine's answer to the explicit $null
            # and stands for an empty completion; any other error still fails.
            $errors = @($shell.Streams.Error)
            if ($errors.Count -gt 0 -and $PSVersionTable.PSVersion -lt [version]'7.7' -and
                @($errors | Where-Object { -not (Test-NullAnswerFault -ErrorRecord $_) }).Count -eq 0) {
                return [pscustomobject]@{ CompletionMatches = @(); ReplacementIndex = $Line.Length; ReplacementLength = 0 }
            }

            $errors | Should -BeNullOrEmpty -Because "completing [$Line] must not write errors"
            $result | Should -HaveCount 1
            $result[0]
        }

        function Get-ArgumentValue {
            # The value a native command receives for one command element, or $null when the
            # element is not a constant (a variable, splat, subexpression, array or expandable string).
            param([System.Management.Automation.Language.Ast]$Element)

            if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                return $Element.Value
            }

            # A native command receives a number literal as typed: 1KB stays 1KB, not 1024.
            if ($Element -is [System.Management.Automation.Language.ConstantExpressionAst]) {
                return $Element.Extent.Text
            }

            if ($Element -is [System.Management.Automation.Language.CommandParameterAst]) {
                if ($null -eq $Element.Argument) {
                    return $Element.Extent.Text
                }

                $argumentValue = Get-ArgumentValue -Element $Element.Argument
                if ($null -ne $argumentValue) {
                    return '-' + $Element.ParameterName + ':' + $argumentValue
                }
            }

            $null
        }

        function Get-AcceptedLine {
            # Accepts one candidate and reports the new argument values or what is wrong with the line.
            param(
                [string]$Line,
                [System.Management.Automation.CommandCompletion]$Completion,
                [System.Management.Automation.CompletionResult]$Candidate
            )

            $head = $Line.Substring(0, $Completion.ReplacementIndex)
            $tail = $Line.Substring($Completion.ReplacementIndex + $Completion.ReplacementLength)
            $text = $Candidate.CompletionText
            $accepted = $head + $text + $tail

            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($accepted, [ref]$null, [ref]$errors)

            # A candidate may leave its quote open so the user can keep typing; finishing the
            # word closes it with the same kind of quote.
            if ($errors.Count -gt 0 -and -not @($errors | Where-Object { -not $_.IncompleteInput })) {
                $close = if ($text -match ('^[''' + [char]0x2018 + '-' + [char]0x201B + ']')) {
                    "'"
                } elseif ($text -match ('^["' + [char]0x201C + '-' + [char]0x201E + ']')) {
                    '"'
                }

                if ($close) {
                    $accepted = $head + $text + $close + $tail
                    $ast = [System.Management.Automation.Language.Parser]::ParseInput($accepted, [ref]$null, [ref]$errors)
                }
            }

            $report = [pscustomobject]@{ Accepted = $accepted; Problem = $null; Values = @() }
            if ($errors.Count -gt 0) {
                $report.Problem = 'parse error: ' + (@($errors | ForEach-Object { $_.ErrorId }) -join ', ')
                return $report
            }

            $statements = @($ast.EndBlock.Statements)
            $pipeline = $statements | Select-Object -First 1
            if ($statements.Count -ne 1 -or $pipeline -isnot [System.Management.Automation.Language.PipelineAst] -or
                $pipeline.Background -or $pipeline.PipelineElements.Count -ne 1 -or
                $pipeline.PipelineElements[0] -isnot [System.Management.Automation.Language.CommandAst]) {
                $report.Problem = "not one command: $($statements.Count) statement(s), $(@($pipeline.PipelineElements).Count) pipeline element(s)"
                return $report
            }

            $command = $pipeline.PipelineElements[0]
            if ($command.Redirections.Count -gt 0) {
                $report.Problem = 'parses with a redirection'
                return $report
            }

            $values = [System.Collections.Generic.List[string]]::new()
            foreach ($element in @($command.CommandElements | Where-Object { $_.Extent.StartOffset -ge $head.Length })) {
                $value = Get-ArgumentValue -Element $element
                if ($null -eq $value) {
                    $report.Problem = "element [$($element.Extent.Text)] is a $($element.GetType().Name), not a constant"
                    return $report
                }

                $values.Add($value)
            }

            $report.Values = $values.ToArray()
            $report
        }

        function Format-Candidates {
            param([string]$Line, [System.Management.Automation.CommandCompletion]$Completion)

            @(
                foreach ($candidate in $Completion.CompletionMatches) {
                    $report = Get-AcceptedLine -Line $Line -Completion $Completion -Candidate $candidate
                    $outcome = if ($report.Problem) { $report.Problem } else { 'values <' + ($report.Values -join '> <') + '>' }
                    "  [$($candidate.CompletionText)] -> $outcome"
                }
            ) -join "`n"
        }
    }

    AfterAll {
        foreach ($shell in $script:Shells.Values) {
            $shell.Dispose()
        }

        foreach ($name in $script:FixtureNames) {
            [System.Environment]::SetEnvironmentVariable($name, $null)
        }
    }

    Context 'C1: <Script> (<Source>) inserts each <Observation> as one literal argument' -ForEach $c1Rows {
        It 'inserts every expected value at [<Line>]' -ForEach $Probes {
            if ($WindowsOnly -and -not $IsWindows) {
                Set-ItResult -Skipped -Because $WindowsOnly
                return
            }

            $location = if ($Fixtures -eq 'Files') { $script:FixturePath } else { $script:EmptyPath }
            $completion = Invoke-Completion -Name $Script -Line $Line -Location $location

            $produced = [System.Collections.Generic.List[string]]::new()
            foreach ($candidate in $completion.CompletionMatches) {
                $report = Get-AcceptedLine -Line $Line -Completion $completion -Candidate $candidate
                if (-not $report.Problem -and $report.Values.Count -eq 1) {
                    $value = $report.Values[0]
                    if ($Path) {
                        $value = ($value -replace '^\.[\\/]', '').TrimEnd('\', '/')
                    }

                    $produced.Add($value)
                }
            }

            $expected = if ($Values) {
                $Values
            } else {
                $names = if ($Fixtures -eq 'Files') { $script:FileFixtureNames } else { $script:FixtureNames }
                foreach ($name in $names) {
                    $value = $Expect.Replace('{0}', $name)
                    if ($Path) { $value.TrimEnd('\', '/') } else { $value }
                }
            }

            $missing = @($expected | Where-Object { -not $produced.Contains($_) })
            $missing | Should -BeNullOrEmpty -Because (
                "each value must be inserted as one constant argument; missing <$($missing -join '> <')>; candidates:`n" + (Format-Candidates -Line $Line -Completion $completion)
            )
        }
    }

    Context 'C2: <Script> (<Source>) inserts no placeholder as command text' -ForEach $c2Rows {
        It 'every candidate at [<_>] reparses to constant arguments of one command' -ForEach $Lines {
            $line = $_
            $completion = Invoke-Completion -Name $Script -Line $line -Location $script:EmptyPath

            # A candidate that leaves the line as typed (psexec @ offering @) inserts nothing.
            $problems = @(
                foreach ($candidate in $completion.CompletionMatches) {
                    $report = Get-AcceptedLine -Line $line -Completion $completion -Candidate $candidate
                    if ($report.Problem -and $report.Accepted -cne $line) {
                        "[$($candidate.CompletionText)] -> $($report.Problem)"
                    }
                }
            )

            $problems | Should -BeNullOrEmpty -Because ("accepted candidates must not parse as syntax:`n" + ($problems -join "`n"))
        }

        It 'every @file candidate at [<_>] in the fixture folder reparses to constant arguments' -ForEach @($FixtureLines | Where-Object { $_ }) -AllowNullOrEmptyForEach {
            # The fixture folder holds names with every metacharacter, so the path-based @file
            # candidates are reparsed too; at least one of them must be offered, except off Windows
            # for a row whose FixtureWindowsOnly gives the reason. The reparse check runs everywhere.
            $line = $_
            $completion = Invoke-Completion -Name $Script -Line $line -Location $script:FixturePath
            $problems = @(
                foreach ($candidate in $completion.CompletionMatches) {
                    $report = Get-AcceptedLine -Line $line -Completion $completion -Candidate $candidate
                    if ($report.Problem -and $report.Accepted -cne $line) {
                        "[$($candidate.CompletionText)] -> $($report.Problem)"
                    }
                }
            )

            if ($IsWindows -or -not $FixtureWindowsOnly) {
                @($completion.CompletionMatches | Where-Object { $_.ListItemText -like '@Fx*' }) | Should -Not -BeNullOrEmpty -Because "[$line] must offer the fixture files as @file candidates"
            }
            $problems | Should -BeNullOrEmpty -Because ("accepted candidates must not parse as syntax:`n" + ($problems -join "`n"))
        }

        It 'an unmatched value at [<_>] does not fall through to file names' -ForEach @($FileLines | Where-Object { $_ }) -AllowNullOrEmptyForEach {
            $line = $_
            $completion = Invoke-Completion -Name $Script -Line $line -Location $script:FixturePath
            $entries = @([System.IO.Directory]::EnumerateFileSystemEntries($script:FixturePath) | ForEach-Object { [System.IO.Path]::GetFileName($_) })

            $offered = @($completion.CompletionMatches | Where-Object { $entries -ccontains $_.ListItemText } | ForEach-Object CompletionText)
            $offered | Should -BeNullOrEmpty -Because 'a remote name or password slot offers no local file names'
        }
    }
}
