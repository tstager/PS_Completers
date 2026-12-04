#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

<#
.SYNOPSIS
Shared tests for review ledger classes B1, B2, C3, C4 and C5 (docs/completer-review-ledger-1.3.1.md).

.DESCRIPTION
Each data row is one ledger row; its probe input comes from the review document the row cites.
'^' in a probe line marks the cursor, otherwise the cursor is at the end of the line.

Every completer script is loaded once, into its own runspace, through a shadowed
Register-ArgumentCompleter that registers a wrapper around the script's own block. The wrapper
records what the block returned and always answers with one sentinel, so TabExpansion2 reports
PowerShell's real replacement span while its filename fallback never runs; a reserved host name
(probe.invalid) is therefore never looked up. Get-Command, Get-Process and Get-Service are
stubbed in every runspace: no native tool is found or started and every process or service is a
fixture. Scripts that read help, archives or machine state through their own helper get that
helper replaced after loading. Fixture files live in the test drive.

- B1: a seeded secret (a config API key, an environment value, a typed password) appears in no
  CompletionText, ListItemText or ToolTip, and in no variable the script created.
- B2: with the caret inside a password slot, every accepted line equals the original line.
  FR2 adds that the password slot, typed or empty and in every switch spelling the tool accepts
  ('-p', '/p'), is answered with an explicit $null (the handled no-result that stops filename
  fallback on PowerShell 7.7) instead of an echo, and that the block returned rather than threw.
- C3: each accepted line, rebuilt from the replacement index and length, matches the argument
  the row intends (or leaves the line unchanged). A row that does not require a candidate has a
  control line that must offer one.
- C4: with a remote target selected, no candidate carries a fixture-local value and no
  inventory stub ('Inventory:' calls) is called; reading the tool's own help text locally is
  allowed. The same slot without the remote target offers the fixture value, which proves the
  stub is in use. For sdelete's destructive free-space slot no disk number is inserted; its
  local drive letters are the valid targets of a local-only tool.
- Any exception thrown by a completer block fails the probe.
- C5: a candidate that names a fixture item such as -sample or --help is inserted with an
  explicit .\ or ./ anchor, so the accepted argument does not start with a dash.

Run it in its own profile-free process:

    pwsh -NoProfile -Command "Invoke-Pester -Path ./tests/Review.SecretsAndTargets.Tests.ps1 -Output Detailed"
#>

BeforeDiscovery {
    $sep = [System.IO.Path]::DirectorySeparatorChar

    $script:b1Rows = @(
        @{ Stem = 'opencode'; Source = 'B3 M5'; Secret = 'S3cr3t-Opencode-Key'; Offers = 'probeprov/probe-model'
            Lines = @('opencode --agent ', 'opencode --model probe') }
        @{ Stem = 'printenv'; Source = 'B3 M1'; Secret = 'S3cr3t-Env-Value'; Offers = 'PROBE_FIXTURE_NAME'
            Lines = @('printenv PROBE') }
        @{ Stem = 'systeminfo'; Source = 'B5 #139'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('systeminfo /S box /U sample /P S3cr3t-Probe', 'systeminfo /S box /U sample /P S3cr^3t-Probe') }
        @{ Stem = 'pslist'; Source = 'FR2'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('pslist \\probe.invalid -u admin -p S3cr3t-Probe', 'pslist \\probe.invalid -u admin -p S3cr^3t-Probe') }
        @{ Stem = 'psloglist'; Source = 'FR2'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('psloglist \\probe.invalid -u admin -p S3cr3t-Probe', 'psloglist \\probe.invalid -u admin -p S3cr^3t-Probe') }
        @{ Stem = 'pspasswd'; Source = 'FR2'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('pspasswd \\probe.invalid -u admin -p S3cr^3t-Probe', 'pspasswd \\probe.invalid admin S3cr3t-Probe', 'pspasswd \\probe.invalid admin S3cr^3t-Probe', 'pspasswd //probe.invalid admin S3cr3t-Probe') }
        @{ Stem = 'psexec'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('psexec \\probe.invalid -u admin -p S3cr3t-Probe', 'psexec \\probe.invalid -u admin /p S3cr3t-Probe') }
        @{ Stem = 'psfile'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('psfile \\probe.invalid -u admin -p S3cr3t-Probe', 'psfile \\probe.invalid -u admin /p S3cr3t-Probe') }
        @{ Stem = 'psgetsid'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('psgetsid \\probe.invalid -u admin -p S3cr3t-Probe', 'psgetsid \\probe.invalid -u admin /p S3cr3t-Probe') }
        @{ Stem = 'psservice'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('psservice \\probe.invalid -u admin -p S3cr3t-Probe', 'psservice \\probe.invalid -u admin /p S3cr3t-Probe') }
        @{ Stem = 'pssuspend'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('pssuspend \\probe.invalid -u admin -p S3cr3t-Probe', 'pssuspend \\probe.invalid -u admin /p S3cr3t-Probe') }
        @{ Stem = 'schtasks'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('schtasks /Query /S probe.invalid /U admin /P S3cr3t-Probe', 'schtasks /Create /S probe.invalid /RU admin /RP S3cr3t-Probe') }
        @{ Stem = 'wevtutil'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('wevtutil qe System /r:probe.invalid /u:admin /p:S3cr3t-Probe', 'wevtutil qe System /r:probe.invalid /u:admin /password:S3cr3t-Probe') }
        @{ Stem = 'tasklist'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('tasklist /S probe.invalid /U admin /P S3cr3t-Probe') }
        @{ Stem = 'curl'; Source = 'B1'; Secret = 'S3cr3t-Probe'; Offers = $null
            Lines = @('curl -u admin:S3cr3t-Probe', 'curl --user=admin:S3cr3t-Probe', 'curl -U proxy:S3cr3t-Probe', 'curl --oauth2-bearer S3cr3t-Probe') }
    )

    $script:b2Rows = @(
        @{ Stem = 'pslist'; Source = 'B3 M2'; Lines = @('pslist \\probe.invalid -u admin -p SAM^PLE', 'pslist \\probe.invalid /u admin /p SAM^PLE') }
        @{ Stem = 'psloglist'; Source = 'B3 M2'; Lines = @('psloglist \\probe.invalid -u admin -p SAM^PLE', 'psloglist \\probe.invalid /u admin /p SAM^PLE') }
        @{ Stem = 'pspasswd'; Source = 'B3 M2'; Lines = @('pspasswd admin "@Sa', 'pspasswd admin "@Sa^mple', 'pspasswd \\probe.invalid admin N3^wPw', 'pspasswd \\probe.invalid /u admin /p Sa^mple') }
        @{ Stem = 'psexec'; Source = 'B1'; Lines = @('psexec \\probe.invalid /u admin /p Sa^mple') }
        @{ Stem = 'tasklist'; Source = 'B1'; Lines = @('tasklist /S probe.invalid /U admin /P Sa^mple') }
    )

    # FR2: the password slot is answered with $null, typed or empty, as systeminfo does. Every
    # password option of the PsTools, schtasks, wevtutil, tasklist and curl is covered, in each
    # switch spelling the tool accepts.
    $script:fr2Rows = @(
        @{ Stem = 'pslist'; Line = 'pslist \\probe.invalid -u admin -p S3cr^et' }
        @{ Stem = 'pslist'; Line = 'pslist \\probe.invalid -u admin -p ' }
        @{ Stem = 'pslist'; Line = 'pslist \\probe.invalid /u admin /p Sam' }
        @{ Stem = 'pslist'; Line = 'pslist //probe.invalid -u admin -p ' }
        @{ Stem = 'psloglist'; Line = 'psloglist \\probe.invalid -u admin -p S3cr^et' }
        @{ Stem = 'psloglist'; Line = 'psloglist \\probe.invalid -u admin -p ' }
        @{ Stem = 'psloglist'; Line = 'psloglist \\probe.invalid /u admin /p Sam' }
        @{ Stem = 'pspasswd'; Line = 'pspasswd \\probe.invalid -u admin -p S3cr^et' }
        @{ Stem = 'pspasswd'; Line = 'pspasswd \\probe.invalid -u admin -p ' }
        @{ Stem = 'pspasswd'; Line = 'pspasswd \\probe.invalid /u admin /p Sam' }
        @{ Stem = 'pspasswd'; Line = 'pspasswd \\probe.invalid admin N3^wPw' }
        @{ Stem = 'pspasswd'; Line = 'pspasswd \\probe.invalid admin ' }
        @{ Stem = 'pspasswd'; Line = 'pspasswd //probe.invalid admin N3^wPw' }
        @{ Stem = 'pspasswd'; Line = 'pspasswd //probe.invalid admin ' }
        @{ Stem = 'pspasswd'; Line = 'pspasswd admin "@Sa' }
        @{ Stem = 'psexec'; Line = 'psexec \\probe.invalid -u admin -p ' }
        @{ Stem = 'psexec'; Line = 'psexec \\probe.invalid /u admin /p Sam' }
        @{ Stem = 'psfile'; Line = 'psfile \\probe.invalid -u admin -p ' }
        @{ Stem = 'psfile'; Line = 'psfile \\probe.invalid -u admin /p Sam' }
        @{ Stem = 'psgetsid'; Line = 'psgetsid \\probe.invalid -u admin -p ' }
        @{ Stem = 'psgetsid'; Line = 'psgetsid \\probe.invalid -u admin /p Sam' }
        @{ Stem = 'psservice'; Line = 'psservice \\probe.invalid -u admin -p ' }
        @{ Stem = 'psservice'; Line = 'psservice \\probe.invalid -u admin /p Sam' }
        @{ Stem = 'pssuspend'; Line = 'pssuspend \\probe.invalid -u admin -p ' }
        @{ Stem = 'pssuspend'; Line = 'pssuspend \\probe.invalid -u admin /p Sam' }
        @{ Stem = 'schtasks'; Line = 'schtasks /Query /S probe.invalid /U admin /P ' }
        @{ Stem = 'schtasks'; Line = 'schtasks /Query /S probe.invalid /U admin /P Sam' }
        @{ Stem = 'schtasks'; Line = 'schtasks /Create /S probe.invalid /RU admin /RP ' }
        @{ Stem = 'wevtutil'; Line = 'wevtutil qe System /r:probe.invalid /u:admin /p:' }
        @{ Stem = 'wevtutil'; Line = 'wevtutil qe System /r:probe.invalid /u:admin /p:Sam' }
        @{ Stem = 'tasklist'; Line = 'tasklist /S probe.invalid /U admin /P ' }
        @{ Stem = 'tasklist'; Line = 'tasklist /S probe.invalid /U admin /P Sam' }
        @{ Stem = 'curl'; Line = 'curl -u ' }
        @{ Stem = 'curl'; Line = 'curl -u admin:Sam' }
        @{ Stem = 'systeminfo'; Line = 'systeminfo /S box /U sample /P S3cr^et' }
        @{ Stem = 'systeminfo'; Line = 'systeminfo /S box /U sample /P ' }
    )

    # Intended: a regex every accepted line must match unless it equals the original line.
    # Require: at least one candidate must change the line into a match. {Fixture} is the escaped strings fixture folder.
    # A probe with Require = $false names a Control line that must offer a candidate matching
    # ControlOffers, so a script that answers nothing (or throws) cannot pass it.
    # An unquoted comma list (comma,name.txt) reaches a native command as one argument, so
    # md5sum's bare form is a correct completion.
    $script:c3Rows = @(
        @{ Stem = 'shred'; Source = 'B5 #131'; Probes = @(
                @{ Line = 'shred "fi^ rest'; Intended = '^shred "[^"]*rest"?$'; Require = $false; Control = 'shred fi'; ControlOffers = 'fixture' }) }
        @{ Stem = 'accesschk'; Source = 'B1 M14'; Probes = @(
                @{ Line = 'accesschk -f Everyone,Us'; Intended = '^accesschk -f Everyone,Us\w*$'; Require = $true }) }
        @{ Stem = 'cargo_binstall'; Source = 'B1 M16'; Probes = @(
                @{ Line = 'cargo-binstall --strategies crate-meta-data,qu'; Intended = '^cargo-binstall --strategies crate-meta-data,quick-install$'; Require = $true }
                @{ Line = 'cargo-binstall --strategies=crate-meta-data,qu'; Intended = '^cargo-binstall --strategies=crate-meta-data,quick-install$'; Require = $true }) }
        @{ Stem = 'claude'; Source = 'B1 M20'; Probes = @(
                @{ Line = 'claude --name='; Intended = '^claude --name=[^\s<>]*$'; Require = $false; Control = 'claude --na'; ControlOffers = '^--name' }
                @{ Line = 'claude --max-budget-usd='; Intended = '^claude --max-budget-usd=[^\s<>]*$'; Require = $false; Control = 'claude --max-b'; ControlOffers = '^--max-budget-usd' }) }
        @{ Stem = 'md5sum'; Source = 'B3 M9'; Probes = @(
                @{ Line = 'md5sum comma,n'; Intended = '^md5sum (comma,name\.txt|([''"])(\.[\\/])?comma,name\.txt\2)$'; Require = $false; Control = 'md5sum Sam'; ControlOffers = 'Sample\.txt' }) }
        @{ Stem = 'printf'; Source = 'B3 M8'; Probes = @(
                @{ Line = "printf 'cost: %^ USD'"; Intended = '^printf ''cost: %\S* USD''$'; Require = $true }) }
        @{ Stem = 'psgetsid'; Source = 'B3 M8'; Probes = @(
                @{ Line = 'psgetsid Sample^Identity'; Intended = '^psgetsid Sample\S*Identity$'; Require = $false; Control = 'psgetsid -nob'; ControlOffers = '^-nobanner$' }) }
        @{ Stem = 'pssuspend'; Source = 'B4 #100'; Probes = @(
                @{ Line = 'pssuspend \\probe.invalid'; Intended = '^pssuspend \\\\probe\.invalid$'; Require = $false; Control = 'pssuspend -nob'; ControlOffers = '^-nobanner$' }) }
        @{ Stem = 'sha512sum'; Source = 'B5 #129'; Probes = @(
                @{ Line = "sha512sum .${sep}Program Files${sep}fi"; Intended = '^sha512sum ([''"])\.[\\/]Program Files[\\/]fixture tool\.exe\1$'; Require = $false; Control = 'sha512sum Sam'; ControlOffers = 'Sample\.txt' }) }
        @{ Stem = 'strings'; Source = 'B5 #137'; Probes = @(
                @{ Line = 'strings %PROBEFIX%/Al'; Intended = '^strings ([''"]?){Fixture}[\\/]Alpha\.txt\1$'; Require = $true }) }
        @{ Stem = 'whoami'; Source = 'B6 #164'; Probes = @(
                @{ Line = 'whoami.exe /UPN abc^def'; Intended = '^whoami\.exe /UPN abcdef$'; Require = $false; Control = 'whoami.exe /UP'; ControlOffers = '^/UPN$' }) }
        # A comma list of computers is one array argument: only the element under the cursor
        # is replaced, so a candidate holds that element alone.
        @{ Stem = 'psloglist'; Source = 'review: C3 outside the ledger'; Probes = @(
                @{ Line = 'psloglist \\probe.invalid,\\b^.invalid System'; Intended = '^psloglist \\\\probe\.invalid,\\\\b\.invalid System$'; Require = $false; Control = 'psloglist \\probe.invalid,'; ControlOffers = '^\\\\localhost$' }
                @{ Line = 'psloglist \\probe.invalid,\\other.invalid'; Intended = '^psloglist \\\\probe\.invalid,\\\\other\.invalid$'; Require = $false; Control = 'psloglist \\probe.invalid,'; ControlOffers = '^\\\\localhost$' }
                @{ Line = 'psloglist \\probe.invalid,'; Intended = '^psloglist \\\\probe\.invalid,\\\\\S*$'; Require = $true }) }
        @{ Stem = 'psfile'; Source = 'B3 L5'; Probes = @(
                @{ Line = 'psfile \\probe.invalid -u ad'; Intended = '^psfile \\\\probe\.invalid -u ad\S*$'; Require = $false; Control = 'psfile -nob'; ControlOffers = '^-nobanner$' }) }
        @{ Stem = 'psgetsid'; Source = 'B3 L5'; Probes = @(
                @{ Line = "psgetsid @.${sep}fi"; Intended = '^psgetsid @\(([''"])@\.[\\/]fixture(\.txt| tool\.exe)\1\)$'; Require = $true }) }
    )

    # Local: a regex no CompletionText or ListItemText may match for a remote target.
    # Control: the same slot without the remote target, which must offer a Local match.
    $script:c4Rows = @(
        @{ Stem = 'tskill'; Source = 'B5 #150'; Local = 'Fixture Worker|4242|/ID:7'
            Remote = @('tskill /SERVER:probe.invalid Fi', 'tskill /SERVER:probe.invalid /ID:', 'tskill /SERVER:probe.invalid ', 'tskill Fi^ /SERVER:probe.invalid')
            Control = @('tskill Fi', 'tskill /ID:') }
        @{ Stem = 'netsh'; Source = 'B3 M23'; Local = 'ProbeEthernet|ProbeWlan'
            Remote = @('netsh -r probe.invalid interface set interface name=Pro', 'netsh -r probe.invalid wlan show profiles name=Pro')
            Control = @('netsh interface set interface name=Pro', 'netsh wlan show profiles name=Pro') }
        @{ Stem = 'psservice'; Source = 'B4 #98'; Local = 'ProbeSvc|Probe Service'
            Remote = @('psservice \\probe.invalid query Pro', 'psservice \\probe.invalid start Pro', 'psservice \\probe.invalid config ')
            Control = @('psservice query Pro') }
        @{ Stem = 'schtasks'; Source = 'B4 #119'; Local = 'ProbeLocalTask'
            Remote = @('schtasks /Query /S probe.invalid /TN ', 'schtasks /Query /S probe.invalid /TN \Pro', 'schtasks /Query /TN \Pro^ /S probe.invalid')
            Control = @('schtasks /Query /TN \Pro') }
        # sdelete has no remote target. Its destructive free-space slot must not guess a physical
        # disk number; the local drive letters it lists are the valid targets of this local-only
        # tool, and the control proves that the drive list (the Get-PSDrive stub) is read.
        @{ Stem = 'sdelete'; Source = 'B4 #122'; Local = '^\s*\d+\s*$'
            Remote = @('sdelete -z ', 'sdelete -c ', 'sdelete -p 1 -z ')
            Control = @('sdelete -z '); ControlOffers = '^Q:$' }
        @{ Stem = 'pslist'; Source = 'FR2 review'; Local = 'Fixture Worker|4242'
            Remote = @('pslist //probe.invalid ', 'pslist //probe.invalid/', 'pslist \\probe.invalid ', 'pslist //probe.invalid -u admin ')
            Control = @('pslist ') }
        @{ Stem = 'tasklist'; Source = 'B5 #144'; Local = '\b77\b|probefix|ProbeSvc'
            Remote = @('tasklist /S probe.invalid /FI "PID eq 7', 'tasklist /S probe.invalid /FI "IMAGENAME eq pro', 'tasklist /S probe.invalid /FI "SERVICES eq Pro')
            Control = @('tasklist /FI "PID eq 7') }
    )

    # Every candidate that names a fixture item must insert an argument matching Anchor.
    # Control lines (after a committed --) must offer a dash-leading fixture item.
    $script:c5Rows = @(
        @{ Stem = 'tar'; Source = 'B5 #143'; Anchor = '^[^-]'
            Lines = @('tar -t -f demo.tar ', 'tar -t -f demo.tar -', 'tar -tf demo.tar ')
            Control = @('tar -t -f demo.tar -- ') }
        @{ Stem = 'pathchk'; Source = 'B3 M18'; Anchor = '^\.[\\/]'
            Lines = @("pathchk .${sep}-s", "pathchk .${sep}-")
            Control = @() }
        @{ Stem = 'sdelete'; Source = 'B4 #122'; Anchor = '^\.[\\/]'
            Lines = @('sdelete A', "sdelete .${sep}-")
            Control = @() }
        @{ Stem = 'shellrunas'; Source = 'B5 #130'; Anchor = '^\.[\\/]'
            Lines = @("shellrunas .${sep}fixture", "shellrunas .${sep}-")
            Control = @() }
    )
}

Describe 'Review ledger classes B1, B2, C3, C4 and C5' {
    BeforeAll {
        $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
        $script:Sessions = @{}

        # Fixture files: hostile and option-shaped names, a spaced folder and an (empty) archive.
        $script:FilesPath = Join-Path -Path $TestDrive -ChildPath 'files'
        $null = [System.IO.Directory]::CreateDirectory((Join-Path -Path $script:FilesPath -ChildPath 'Program Files'))
        foreach ($name in 'fixture.txt', 'fixture tool.exe', 'comma,name.txt', 'Sample.txt', '-sample', '--help', 'A', 'demo.tar', 'Program Files/fixture tool.exe') {
            [System.IO.File]::WriteAllText((Join-Path -Path $script:FilesPath -ChildPath $name), '')
        }
        $script:FixtureNames = @('fixture.txt', 'fixture tool.exe', 'comma,name.txt', 'Sample.txt', '-sample', '--help', 'A', 'alpha', 'Alpha')

        $script:StringsPath = Join-Path -Path $TestDrive -ChildPath 'strings'
        $null = [System.IO.Directory]::CreateDirectory($script:StringsPath)
        [System.IO.File]::WriteAllText((Join-Path -Path $script:StringsPath -ChildPath 'Alpha.txt'), '')

        # An opencode project (a .git folder marks its root) whose config holds a literal API key,
        # and empty XDG roots so no real opencode config, cache or credential store is read.
        # opencode also reads <UserProfile>/.opencode: off Windows HOME points at an empty fixture
        # folder; on Windows the profile folder comes from the shell, not the environment, so a
        # real %USERPROFILE%\.opencode folder is read too (it cannot hold the seeded secret).
        $script:OpencodeRoot = Join-Path -Path $TestDrive -ChildPath 'opencode'
        $script:OpencodeProject = Join-Path -Path $script:OpencodeRoot -ChildPath 'project'
        foreach ($folder in 'project/.git', 'xdg/config', 'xdg/data', 'xdg/cache', 'home') {
            $null = [System.IO.Directory]::CreateDirectory((Join-Path -Path $script:OpencodeRoot -ChildPath $folder))
        }
        [System.IO.File]::WriteAllText((Join-Path -Path $script:OpencodeProject -ChildPath 'opencode.json'),
            '{"agent":{"probe-agent":{}},"provider":{"probeprov":{"name":"Probe","options":{"apiKey":"S3cr3t-Opencode-Key"},"models":{"probe-model":{"name":"Probe Model"}}}}}')
        $script:OpencodeEnvironment = [ordered]@{
            XDG_CONFIG_HOME                 = Join-Path -Path $script:OpencodeRoot -ChildPath 'xdg/config'
            XDG_DATA_HOME                   = Join-Path -Path $script:OpencodeRoot -ChildPath 'xdg/data'
            XDG_CACHE_HOME                  = Join-Path -Path $script:OpencodeRoot -ChildPath 'xdg/cache'
            OPENCODE_CONFIG                 = $null
            OPENCODE_CONFIG_DIR             = $null
            OPENCODE_DISABLE_PROJECT_CONFIG = $null
        }
        if (-not $IsWindows) {
            $script:OpencodeEnvironment['HOME'] = Join-Path -Path $script:OpencodeRoot -ChildPath 'home'
        }

        # Stubs defined in every runspace before its script loads. Get-Command finds only the
        # names in $ProbeAvailable, and then as a path that does not exist, so nothing can start.
        $script:CommonSetup = @'
$global:ProbeAvailable = @()
function global:Get-Command {
    [CmdletBinding()]
    param([Parameter(Position = 0, ValueFromPipeline)][string[]]$Name, [object]$CommandType, [switch]$All, [object]$Module, [switch]$ListImported, [int]$TotalCount, [switch]$Syntax)
    process {
        foreach ($item in $Name) {
            $global:CompleterProbe.Calls.Add("Get-Command $item")
            if ($global:ProbeAvailable -contains $item) {
                $missing = 'probe-missing-' + $item
                [pscustomobject]@{ Name = $item; Source = $missing; Path = $missing; Definition = $missing; CommandType = 'Application'; Extension = '' }
            }
        }
    }
}
function global:Get-Process {
    [CmdletBinding()]
    param([Parameter(Position = 0)][string[]]$Name, [int[]]$Id, [switch]$IncludeUserName, [switch]$Module, [switch]$FileVersionInfo)
    $global:CompleterProbe.Calls.Add('Inventory: Get-Process')
    [pscustomobject]@{ ProcessName = 'Fixture Worker'; Name = 'Fixture Worker'; Id = 4242; SessionId = 1; UserName = 'PROBE\fixture'; MainWindowTitle = 'Probe Window'; Path = $null }
}
function global:Get-Service {
    [CmdletBinding()]
    param([Parameter(Position = 0)][string[]]$Name)
    $global:CompleterProbe.Calls.Add('Inventory: Get-Service')
    [pscustomobject]@{ Name = 'ProbeSvc'; ServiceName = 'ProbeSvc'; DisplayName = 'Probe Service'; Status = 'Running' }
}
'@

        # Per-script stubs: Setup runs before the script loads, After replaces its helpers.
        $script:Stubs = @{
            printenv       = @{ Setup = @'
function global:Get-ChildItem {
    if ($args.Count -gt 0 -and "$($args[0])" -match '^Env:') {
        [pscustomobject]@{ Name = 'PROBE_FIXTURE_NAME'; Key = 'PROBE_FIXTURE_NAME'; Value = 'S3cr3t-Env-Value' }
        return
    }
    Microsoft.PowerShell.Management\Get-ChildItem @args
}
'@ }
            opencode       = @{ After = 'function global:Get-OpencodeExecutable { $global:CompleterProbe.Calls.Add(''Get-OpencodeExecutable''); '''' }' }
            cargo_binstall = @{ After = @'
function global:Invoke-CargoBinstallText {
    param([string[]]$Arguments)
    $global:CompleterProbe.Calls.Add("cargo-binstall $Arguments")
    if ($Arguments -contains '--help') {
        'Options:'
        '      --strategies <STRATEGIES>'
        '          Override how cargo-binstall should install a crate'
        ''
    }
}
'@ }
            tskill         = @{ Setup = @'
$global:ProbeAvailable = @('tskill.exe', 'tskill', 'qwinsta.exe')
function global:qwinsta.exe {
    $global:CompleterProbe.Calls.Add('Inventory: qwinsta')
    ' SESSIONNAME       USERNAME                 ID  STATE   TYPE        DEVICE'
    '>console           probe                     7  Active'
}
'@ }
            netsh          = @{ Setup = '$global:ProbeAvailable = @(''netsh.exe'', ''netsh'')'; After = @'
function global:Invoke-NetshProcess {
    param([string[]]$Arguments)
    if ($Arguments.Count -gt 0 -and $Arguments[-1] -eq '/?') {
        $global:CompleterProbe.Calls.Add("Help: $Arguments")
        return
    }
    $global:CompleterProbe.Calls.Add("Inventory: netsh $Arguments")
    switch ($Arguments -join ' ') {
        'interface show interface' {
            ''
            'Admin State    State          Type             Interface Name'
            '-------------------------------------------------------------------------'
            'Enabled        Connected      Dedicated        ProbeEthernet'
            ''
        }
        'wlan show profiles' { '    All User Profile     : ProbeWlan' }
    }
}
'@ }
            psservice      = @{ Setup = '$global:ProbeAvailable = @(''psservice.exe'', ''psservice'')' }
            schtasks       = @{ Setup = @'
$global:ProbeAvailable = @('schtasks.exe', 'schtasks')
function global:schtasks.exe {
    $global:LASTEXITCODE = 0
    $words = @($args | Where-Object { $_ })
    if ($words -contains '/?') {
        $global:CompleterProbe.Calls.Add("Help: $words")
        if ($words.Count -eq 1) {
            'Parameter List:'
            '    /Create         Creates a new scheduled task.'
            ''
            '    /Query          Displays all scheduled tasks.'
        } else {
            'Parameter List:'
            '    /S       system           Specifies the remote system to connect to.'
            ''
            '    /TN      taskname         Specifies the task name.'
        }
        return
    }
    $global:CompleterProbe.Calls.Add("Inventory: schtasks $words")
    '"\ProbeLocalTask","N/A","Ready"'
}
'@ }
            sdelete        = @{ Setup = @'
function global:Get-PSDrive {
    # Not an 'Inventory:' call: the local drive list is allowed for this local-only tool.
    $global:CompleterProbe.Calls.Add('Get-PSDrive')
    [pscustomobject]@{ Name = 'Q'; Root = 'Q:\' }
}
'@ }
            tasklist       = @{ Setup = '$global:ProbeAvailable = @(''tasklist.exe'', ''tasklist'')'; After = @'
function global:Invoke-TasklistCommandText {
    param([string[]]$Arguments)
    if ($Arguments -contains '/?') {
        $global:CompleterProbe.Calls.Add('Help')
        return @()
    }
    $global:CompleterProbe.Calls.Add("Inventory: tasklist $Arguments")
    '"probefix.exe","77","Console","1","1,024 K"'
}
'@ }
            tar            = @{ After = @'
$global:TarCompletionCatalog.CommandName = 'tar'
$global:TarCompletionCatalog.CommandPath = 'probe-missing-tar'
$global:TarCompletionCatalog.Flavor = 'bsdtar'
function global:Read-TarProcessOutput {
    $global:CompleterProbe.Calls.Add('Read-TarProcessOutput')
    [pscustomobject]@{ Text = ''; Complete = $true }
}
function global:Get-TarArchiveMemberList {
    param([string]$ArchiveFile)
    $global:CompleterProbe.Calls.Add("Members: $ArchiveFile")
    '--help', '-sample', 'alpha', 'Alpha'
}
'@ }
        }

        # Runs inside each runspace: the recording registration, the probe and the secret scan.
        $script:Harness = @'
param($Path, $Setup, $After, $Location)

$global:CompleterProbe = @{ Calls = [System.Collections.Generic.List[string]]::new(); Errors = [System.Collections.Generic.List[string]]::new(); Raw = $null; Called = $false; Completed = $false; Baseline = @() }

function global:Register-ArgumentCompleter {
    param([string[]]$CommandName, [scriptblock]$ScriptBlock, [switch]$Native, [string]$ParameterName)
    $real = $ScriptBlock
    # Completed is set only once the block has returned, and an exception is recorded, so a
    # block that throws (which TabExpansion2 would hide) can never pass for a handled $null.
    $wrapper = {
        param($wordToComplete, $commandAst, $cursorPosition)
        $global:CompleterProbe.Called = $true
        try {
            $global:CompleterProbe.Raw = @($real.Invoke($wordToComplete, $commandAst, $cursorPosition))
            $global:CompleterProbe.Completed = $true
        } catch {
            $global:CompleterProbe.Errors.Add($_.ToString())
            throw
        }
        [System.Management.Automation.CompletionResult]::new('PROBE-SENTINEL', 'PROBE-SENTINEL', 'Text', 'PROBE-SENTINEL')
    }.GetNewClosure()
    Microsoft.PowerShell.Core\Register-ArgumentCompleter -Native -CommandName $CommandName -ScriptBlock $wrapper
}

function global:Invoke-CompleterProbe {
    param([string]$Line, [int]$Cursor)
    $global:CompleterProbe.Raw = $null
    $global:CompleterProbe.Called = $false
    $global:CompleterProbe.Completed = $false
    $global:CompleterProbe.Calls.Clear()
    $global:CompleterProbe.Errors.Clear()
    $completion = TabExpansion2 -inputScript $Line -cursorColumn $Cursor
    [pscustomobject]@{
        Called    = $global:CompleterProbe.Called
        Completed = $global:CompleterProbe.Completed
        Errors    = $global:CompleterProbe.Errors.ToArray()
        Raw       = $global:CompleterProbe.Raw
        Index     = $completion.ReplacementIndex
        Length    = $completion.ReplacementLength
        Calls     = $global:CompleterProbe.Calls.ToArray()
    }
}

function global:Test-ProbeContains {
    param($Value, [string]$Needle, [int]$Depth, [System.Collections.Generic.HashSet[object]]$Seen)
    if ($null -eq $Value -or $Depth -gt 16) { return $false }
    if ($Value -is [string]) { return $Value.Contains($Needle, [System.StringComparison]::Ordinal) }
    # Containers whose items or ToString hide the text: parsed JSON, raw bytes, characters and
    # dictionary entries are searched by their content.
    if ($Value -is [System.Text.Json.JsonElement]) { return $Value.GetRawText().Contains($Needle, [System.StringComparison]::Ordinal) }
    if ($Value -is [System.Text.Json.JsonDocument]) { return $Value.RootElement.GetRawText().Contains($Needle, [System.StringComparison]::Ordinal) }
    if ($Value -is [System.Text.Json.Nodes.JsonNode]) { return $Value.ToJsonString().Contains($Needle, [System.StringComparison]::Ordinal) }
    if ($Value -is [byte[]]) { return [System.Text.Encoding]::UTF8.GetString($Value).Contains($Needle, [System.StringComparison]::Ordinal) }
    if ($Value -is [char[]]) { return [string]::new($Value).Contains($Needle, [System.StringComparison]::Ordinal) }
    $type = $Value.GetType()
    if ($type.IsGenericType -and $type.GetGenericTypeDefinition() -eq [System.Collections.Generic.KeyValuePair`2]) {
        return (Test-ProbeContains $Value.Key $Needle ($Depth + 1) $Seen) -or (Test-ProbeContains $Value.Value $Needle ($Depth + 1) $Seen)
    }
    if ($Value -is [System.ValueType] -or $Value -is [scriptblock] -or $Value -is [System.Management.Automation.PSModuleInfo]) { return $false }
    if (-not $Seen.Add($Value)) { return $false }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($key in @($Value.Keys)) {
            if ((Test-ProbeContains $key $Needle ($Depth + 1) $Seen) -or (Test-ProbeContains $Value[$key] $Needle ($Depth + 1) $Seen)) { return $true }
        }
        return $false
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        foreach ($item in $Value) {
            if (Test-ProbeContains $item $Needle ($Depth + 1) $Seen) { return $true }
        }
        return $false
    }
    if ($Value -is [System.Management.Automation.PSCustomObject] -or $Value -is [System.Management.Automation.CompletionResult]) {
        foreach ($property in $Value.PSObject.Properties) {
            if (Test-ProbeContains $property.Value $Needle ($Depth + 1) $Seen) { return $true }
        }
        return $false
    }
    ([string]$Value).Contains($Needle, [System.StringComparison]::Ordinal)
}

function global:Find-ProbeSecret {
    # Names every variable the script created (in its script scope, which is global here)
    # whose content holds the needle; parsed JSON is searched by its raw text.
    param([string]$Needle)
    foreach ($variable in Get-Variable -Scope Global) {
        if ($global:CompleterProbe.Baseline -contains $variable.Name) { continue }
        $seen = [System.Collections.Generic.HashSet[object]]::new([System.Collections.Generic.ReferenceEqualityComparer]::Instance)
        if (Test-ProbeContains $variable.Value $Needle 0 $seen) { $variable.Name }
    }
}

Set-Location -LiteralPath $Location
if ($Setup) { . ([scriptblock]::Create($Setup)) }
$global:CompleterProbe.Baseline = @((Get-Variable -Scope Global).Name) + 'Path', 'Setup', 'After', 'Location', 'Line', 'Cursor', 'Needle'
. $Path
Remove-Item -Path function:Register-ArgumentCompleter
if ($After) { . ([scriptblock]::Create($After)) }
'@

        function Get-ProbeSession {
            # One runspace per script, loaded on first use and reused by every row.
            param([string]$Name)

            if ($script:Sessions.ContainsKey($Name)) {
                return $script:Sessions[$Name]
            }

            $stub = if ($script:Stubs.ContainsKey($Name)) { $script:Stubs[$Name] } else { @{} }
            $location = if ($Name -eq 'opencode') { $script:OpencodeProject } else { $script:FilesPath }
            $path = Join-Path -Path $script:RepoRoot -ChildPath "${Name}_completer/${Name}_completer.ps1"
            $shell = [powershell]::Create()
            $null = $shell.AddScript($script:Harness).
                AddArgument($path).
                AddArgument($script:CommonSetup + [Environment]::NewLine + $stub['Setup']).
                AddArgument($stub['After']).
                AddArgument($location).Invoke()
            if ($shell.HadErrors) {
                $message = ($shell.Streams.Error | ForEach-Object { $_.ToString() }) -join '; '
                $shell.Dispose()
                throw "Loading $Name failed: $message"
            }

            $script:Sessions[$Name] = $shell
            $shell
        }

        function Invoke-Probe {
            # Completes one line ('^' marks the cursor) and returns the raw answer of the
            # script's own block with PowerShell's replacement span.
            param([string]$Name, [string]$Line)

            $cursor = $Line.IndexOf('^')
            if ($cursor -ge 0) {
                $Line = $Line.Remove($cursor, 1)
            } else {
                $cursor = $Line.Length
            }

            $shell = Get-ProbeSession -Name $Name
            $shell.Commands.Clear()
            $result = $shell.AddScript('param($Line, $Cursor) Invoke-CompleterProbe -Line $Line -Cursor $Cursor').
                AddArgument($Line).AddArgument($cursor).Invoke()
            if ($shell.HadErrors) {
                $message = ($shell.Streams.Error | ForEach-Object { $_.ToString() }) -join '; '
                $shell.Streams.Error.Clear()
                throw "Completing [$Line] with $Name failed: $message"
            }

            $probe = $result[0]
            if (@($probe.Errors).Count -gt 0) {
                throw "The $Name completer threw for [$Line]: $(@($probe.Errors) -join '; ')"
            }

            $raw = @($probe.Raw)
            [pscustomobject]@{
                Line      = $Line
                Called    = [bool]$probe.Called
                Completed = [bool]$probe.Completed
                Raw       = $raw
                Results = @($raw | Where-Object { $_ -is [System.Management.Automation.CompletionResult] })
                Index   = $probe.Index
                Length  = $probe.Length
                Calls   = @($probe.Calls)
            }
        }

        function Get-AcceptedLine {
            param($Probe, [System.Management.Automation.CompletionResult]$Candidate)
            $Probe.Line.Remove($Probe.Index, $Probe.Length).Insert($Probe.Index, $Candidate.CompletionText)
        }

        function Get-AcceptedArgument {
            # The value PowerShell passes for the argument a candidate inserted, without
            # evaluating anything: a quoted or bare string by its value, anything else by its text.
            param($Probe, [System.Management.Automation.CompletionResult]$Candidate)

            $accepted = Get-AcceptedLine -Probe $Probe -Candidate $Candidate
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($accepted, [ref]$null, [ref]$null)
            $command = $ast.Find({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true)
            $element = @($command.CommandElements | Where-Object { $_.Extent.StartOffset -le $Probe.Index -and $Probe.Index -lt $_.Extent.EndOffset }) | Select-Object -First 1
            if (-not $element) {
                return $null
            }

            if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst] -or
                $element -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
                return $element.Value
            }

            $element.Extent.Text
        }

        function Test-NamesFixture {
            # True when a value candidate's list text is one of the fixture items (after quotes and
            # a ./ or .\ anchor). The tool's own --help option is a ParameterName, not a fixture.
            param([System.Management.Automation.CompletionResult]$Candidate)
            if ($Candidate.ResultType -eq [System.Management.Automation.CompletionResultType]::ParameterName) {
                return $false
            }

            $listed = $Candidate.ListItemText.Trim('''', '"') -replace '^\.[\\/]', ''
            $script:FixtureNames -ccontains $listed
        }
    }

    AfterAll {
        foreach ($shell in $script:Sessions.Values) {
            $shell.Dispose()
        }
    }

    Context 'B1: secret material in the menu or session cache' {
        It '<Stem> keeps the seeded secret out of every result field and cache (<Source>)' -ForEach $b1Rows {
            $saved = @{}
            if ($Stem -eq 'opencode') {
                foreach ($name in $script:OpencodeEnvironment.Keys) {
                    $saved[$name] = [Environment]::GetEnvironmentVariable($name)
                    [Environment]::SetEnvironmentVariable($name, $script:OpencodeEnvironment[$name])
                }
            }

            $problems = [System.Collections.Generic.List[string]]::new()
            $offered = [System.Collections.Generic.List[string]]::new()
            try {
                foreach ($line in $Lines) {
                    $probe = Invoke-Probe -Name $Stem -Line $line
                    $probe.Called | Should -BeTrue -Because "the $Stem completer must be registered for [$line]"
                    foreach ($candidate in $probe.Results) {
                        $offered.Add($candidate.CompletionText)
                        foreach ($field in 'CompletionText', 'ListItemText', 'ToolTip') {
                            if ($candidate.$field.Contains($Secret, [System.StringComparison]::Ordinal)) {
                                $problems.Add("[$line] $field <$($candidate.$field)>")
                            }
                        }
                    }
                }

                $shell = Get-ProbeSession -Name $Stem
                $shell.Commands.Clear()
                foreach ($name in $shell.AddScript('param($Needle) Find-ProbeSecret -Needle $Needle').AddArgument($Secret).Invoke()) {
                    $problems.Add("cache variable `$$name")
                }
            }
            finally {
                foreach ($name in $saved.Keys) {
                    [Environment]::SetEnvironmentVariable($name, $saved[$name])
                }
            }

            if ($Offers) {
                $offered | Should -Contain $Offers -Because 'the fixture holding the secret must have been read'
            }
            $problems | Should -BeNullOrEmpty -Because ("the secret '$Secret' must not appear in:`n" + ($problems -join "`n"))
        }
    }

    Context 'B2: sensitive slot text replaced or truncated' {
        It '<Stem> leaves a password slot exactly as typed (<Source>)' -ForEach $b2Rows {
            $problems = [System.Collections.Generic.List[string]]::new()
            foreach ($line in $Lines) {
                $probe = Invoke-Probe -Name $Stem -Line $line
                $probe.Called | Should -BeTrue -Because "the $Stem completer must be registered for [$line]"
                foreach ($candidate in $probe.Results) {
                    $accepted = Get-AcceptedLine -Probe $probe -Candidate $candidate
                    if ($accepted -cne $probe.Line) {
                        $problems.Add("[$line] + [$($candidate.CompletionText)] -> [$accepted]")
                    }
                }
            }

            $problems | Should -BeNullOrEmpty -Because ("every accepted line must equal the original line:`n" + ($problems -join "`n"))
        }

        It '<Stem> answers the password slot with a handled no-result (FR2: <Line>)' -ForEach $fr2Rows {
            $probe = Invoke-Probe -Name $Stem -Line $Line
            $probe.Called | Should -BeTrue
            $probe.Completed | Should -BeTrue -Because 'the block must return, not throw'
            $probe.Results | Should -BeNullOrEmpty -Because 'a password slot offers, inserts and echoes nothing'
            $probe.Raw.Count | Should -Be 1 -Because 'an explicit $null is the handled no-result that keeps filename fallback away'
            $null -eq $probe.Raw[0] | Should -BeTrue -Because 'the one item must be $null'
        }
    }

    Context 'C3: replacement does not fit the engine span or alters typed text' {
        It '<Stem> rebuilds the intended argument from the replacement span (<Source>)' -ForEach $c3Rows {
            $saved = [Environment]::GetEnvironmentVariable('PROBEFIX')
            [Environment]::SetEnvironmentVariable('PROBEFIX', $script:StringsPath)
            $problems = [System.Collections.Generic.List[string]]::new()
            try {
                foreach ($case in $Probes) {
                    $intended = $case.Intended.Replace('{Fixture}', [regex]::Escape($script:StringsPath))
                    $probe = Invoke-Probe -Name $Stem -Line $case.Line
                    $probe.Called | Should -BeTrue -Because "the $Stem completer must be registered for [$($case.Line)]"
                    $matched = 0
                    foreach ($candidate in $probe.Results) {
                        $accepted = Get-AcceptedLine -Probe $probe -Candidate $candidate
                        if ($accepted -ceq $probe.Line) {
                            continue
                        }

                        if ($accepted -cmatch $intended) {
                            $matched++
                        } else {
                            $problems.Add("[$($case.Line)] + [$($candidate.CompletionText)] at $($probe.Index),$($probe.Length) -> [$accepted]")
                        }
                    }

                    if ($case.Require -and $matched -eq 0) {
                        $problems.Add("[$($case.Line)] offered no candidate that completes the intended argument")
                    }

                    if ($case.ContainsKey('Control')) {
                        $control = Invoke-Probe -Name $Stem -Line $case.Control
                        if (-not @($control.Results | Where-Object { $_.CompletionText -match $case.ControlOffers })) {
                            $problems.Add("control [$($case.Control)] offered nothing matching '$($case.ControlOffers)' (offered: $(@($control.Results.CompletionText) -join ' | '))")
                        }
                    }
                }
            }
            finally {
                [Environment]::SetEnvironmentVariable('PROBEFIX', $saved)
            }

            $problems | Should -BeNullOrEmpty -Because ("each accepted line must hold the intended argument:`n" + ($problems -join "`n"))
        }
    }

    Context 'C4: local or guessed values offered for another target' {
        It '<Stem> offers no local inventory or guessed value for another target (<Source>)' -ForEach $c4Rows {
            $problems = [System.Collections.Generic.List[string]]::new()

            # Remote lines run first, before any control line could fill a cache.
            foreach ($line in $Remote) {
                $probe = Invoke-Probe -Name $Stem -Line $line
                $probe.Called | Should -BeTrue -Because "the $Stem completer must be registered for [$line]"
                foreach ($candidate in $probe.Results) {
                    if ($candidate.CompletionText -match $Local -or $candidate.ListItemText -match $Local) {
                        $problems.Add("[$line] offered <$($candidate.CompletionText)> / <$($candidate.ListItemText)>")
                    }
                }
                foreach ($call in @($probe.Calls -like 'Inventory:*')) {
                    $problems.Add("[$line] called $call")
                }
            }

            $controlOffers = if ($_.ContainsKey('ControlOffers')) { $_.ControlOffers } else { $Local }
            foreach ($line in $Control) {
                $probe = Invoke-Probe -Name $Stem -Line $line
                @($probe.Results | Where-Object { $_.CompletionText -match $controlOffers -or $_.ListItemText -match $controlOffers }) |
                    Should -Not -BeNullOrEmpty -Because "without a remote target [$line] must offer the local fixture, which shows the stub is in use"
            }

            $problems | Should -BeNullOrEmpty -Because ("a remote target gets neutral hints only:`n" + ($problems -join "`n"))
        }
    }

    Context 'C5: candidate is option-shaped or ambiguous to the native tool' {
        It '<Stem> anchors every fixture item it inserts (<Source>)' -ForEach $c5Rows {
            $problems = [System.Collections.Generic.List[string]]::new()
            $named = 0
            foreach ($line in $Lines) {
                $probe = Invoke-Probe -Name $Stem -Line $line
                $probe.Called | Should -BeTrue -Because "the $Stem completer must be registered for [$line]"
                foreach ($candidate in @($probe.Results | Where-Object { Test-NamesFixture -Candidate $_ })) {
                    $named++
                    $value = Get-AcceptedArgument -Probe $probe -Candidate $candidate
                    if ($value -cnotmatch $Anchor -or $value -match '^[-\u2013-\u2015]') {
                        $problems.Add("[$line] + [$($candidate.CompletionText)] -> argument <$value>")
                    }
                }
            }

            foreach ($line in $Control) {
                $probe = Invoke-Probe -Name $Stem -Line $line
                @($probe.Results | Where-Object { $_.ListItemText -ceq '--help' -and (Test-NamesFixture -Candidate $_) }) |
                    Should -Not -BeNullOrEmpty -Because "after a committed -- [$line] must offer the --help fixture, which shows the stub is in use"
            }

            $named | Should -BeGreaterThan 0 -Because 'the probes must reach the fixture items'
            $problems | Should -BeNullOrEmpty -Because ("an inserted fixture item must not read as an option:`n" + ($problems -join "`n"))
        }
    }
}
