#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

<#
.SYNOPSIS
Tab-time action tests for ledger classes A1 to A4 (docs/completer-review-ledger-1.3.1.md).

.DESCRIPTION
Each completer is loaded once per case into its own runspace from a rewritten copy in
the test drive: System.IO directory, file and drive calls, CompleteFilename and process
starts go to recording stubs, and the provider cmdlets are shadowed by recorders that
refuse any path naming the reserved host probe.invalid. Command lookups for the tool
return fake Applications whose path is a recording script, so no native tool runs and
installed software, the current directory and PATH (set to empty test-drive folders
around each completion) never matter. Completions are driven with the engine's own
arguments, taken from TabExpansion2 through a stand-in native completer that always
answers, so engine file fallback never resolves a typed UNC name.

A1  zero launches for a same-named function, alias or script and for unvalidated
    contexts; control lines prove that the resolved Application still starts.
A2  a typed UNC path in both spellings (and '/\' where a '/' switch prefix could hide it)
    reaches no provider or System.IO call, and the typed word is echoed, or answered with
    a handled $null, so the engine does not retry it.
A3  a network PATH entry, drive or configured root is never tested or enumerated.
A4  the script imports through the strict lazy loader.
Controls prove the A2 and A3 guards still complete a local file and a local PATH command.

The A2 echo check runs everywhere. The A2 provider-call check and A3 run on Windows only:
elsewhere \\host\share and //host/share are local names.

    pwsh -NoProfile -Command "Invoke-Pester -Path ./tests/Review.TabTimeActions.Tests.ps1 -Output Detailed"
#>

BeforeDiscovery {
    # A1, identity: help discovery must never start a same-named function, alias or script.
    # Names are the tools the script resolves; the first line also serves as the control, which
    # must start one of them once they resolve as Applications.
    $script:A1IdentityRows = @(
        @{ Name = 'fd'; Source = 'B2 M6'; Names = @('fd'); Lines = @('fd -', 'fd --') }
        @{ Name = 'xcopy'; Source = 'B6 #174'; Names = @('xcopy'); Lines = @('xcopy /') }
        @{ Name = 'zip'; Source = 'B6 #176'; Names = @('zip'); Lines = @('zip -') }
        @{ Name = 'split'; Source = 'B5 #134'; Names = @('split'); Lines = @('split -') }
        @{ Name = 'stdbuf'; Source = 'B5 #136'; Names = @('stdbuf'); Lines = @('stdbuf -') }
        @{ Name = 'cargo'; Source = 'B1 M19, FR5'; Names = @('cargo'); Lines = @('cargo ', 'cargo +sta') }
        @{ Name = 'cargo_binstall'; Source = 'FR5'; Names = @('cargo-binstall', 'rustc'); Lines = @('cargo-binstall -', 'cargo-binstall --targets ') }
        @{ Name = 'cargo_clippy'; Source = 'FR5'; Names = @('cargo-clippy', 'cargo', 'rustup', 'rustc', 'clippy-driver'); Lines = @('cargo-clippy -', 'cargo-clippy --target ') }
        @{ Name = 'cksum'; Source = 'FR5'; Names = @('cksum'); Lines = @('cksum -') }
        @{ Name = 'codex'; Source = 'FR7'; Names = @('codex'); Lines = @('codex -', 'codex features ') }
        @{ Name = 'curl'; Source = 'FR5'; Names = @('curl'); Lines = @('curl -') }
        @{ Name = 'dirname'; Source = 'FR5'; Names = @('dirname'); Lines = @('dirname -') }
        @{ Name = 'du'; Source = 'FR5'; Names = @('du'); Lines = @('du -') }
        @{ Name = 'Git'; Source = 'B2 H3, FR5'; Names = @('git'); Lines = @('git ', 'git commit -') }
        @{ Name = 'go'; Source = 'FR5'; Names = @('go'); Lines = @('go help ', 'go env ') }
        @{ Name = 'grep'; Source = 'FR5'; Names = @('grep'); Lines = @('grep -') }
        @{ Name = 'head'; Source = 'FR5'; Names = @('head'); Lines = @('head -') }
        @{ Name = 'ptx'; Source = 'FR5'; Names = @('ptx'); Lines = @('ptx -') }
        @{ Name = 'reg'; Source = 'FR5'; Names = @('reg'); Lines = @('reg ') }
        @{ Name = 'rg'; Source = 'FR5'; Names = @('rg'); Lines = @('rg -') }
        @{ Name = 'ru'; Source = 'FR5'; Names = @('ru'); Lines = @('ru ') }
        @{ Name = 'sc'; Source = 'FR5'; Names = @('sc'); Lines = @('sc ') }
        @{ Name = 'sed'; Source = 'FR5'; Names = @('sed'); Lines = @('sed -') }
        @{ Name = 'shred'; Source = 'FR5'; Names = @('shred'); Lines = @('shred -') }
        @{ Name = 'tr'; Source = 'FR5'; Names = @('tr'); Lines = @('tr -') }
        @{ Name = 'uniq'; Source = 'FR5'; Names = @('uniq'); Lines = @('uniq -') }
    ) | ForEach-Object {
        $_.Names = @(foreach ($tool in $_.Names) { $tool; "$tool.exe" })
        $_
    }
    $script:A1IdentityCases = @(
        foreach ($row in $A1IdentityRows) {
            foreach ($kind in 'Function', 'Alias', 'Script') { $row + @{ Kind = $kind } }
        }
    )

    # A1, context: with the tool present as an Application whose path records every start,
    # the named lines must start nothing that matches Forbidden. Control is a line that must
    # start something matching Expected, so a stub that stopped answering cannot pass silently.
    $dockerRootHelp = @(
        'Usage:  docker [OPTIONS] COMMAND'
        ''
        'Common Commands:'
        '  logs        Fetch the logs of a container'
        ''
        'Global Options:'
        '  -c, --context string     Name of the context to use'
        '  -D, --debug              Enable debug mode'
        '  -H, --host string        Daemon socket to connect to'
        '  -h, --help               Print usage'
    ) -join "`n"
    $dockerLogsHelp = @(
        'Usage:  docker logs [OPTIONS] CONTAINER'
        ''
        'Options:'
        '  -f, --follow         Follow log output'
        '  -n, --tail string    Number of lines to show'
    ) -join "`n"

    $script:A1ContextRows = @(
        @{
            Name        = 'docker'; Source = 'B2 H1'; Tools = @('docker', 'docker.exe')
            Responses   = [ordered]@{ '^docker --help$' = $dockerRootHelp; '^docker logs --help$' = $dockerLogsHelp }
            Environment = @{ DOCKER_HOST = 'unix:///probe-sock/docker.sock'; DOCKER_CONTEXT = ''; DOCKER_CONFIG = '{empty}' }
            FakeFiles   = @('/probe-sock/docker.sock')
            Lines       = @('docker -Htcp://probe.invalid logs ', 'docker --host=tcp://probe.invalid logs ', 'docker logs --host=tcp://probe.invalid ')
            Forbidden   = '__complete'
            Control     = 'docker logs '; Expected = '^docker __complete logs'
        }
        @{
            Name      = 'Git'; Source = 'B2 H3'; Tools = @('git', 'git.exe')
            Responses = [ordered]@{ '^git --list-cmds=main,others,alias,nohelpers$' = "add`ncommit`nsamplecmd"; '^git --list-cmds=(builtins|main)$' = "add`ncommit" }
            Lines     = @('git samplecmd -', 'git samplecmd --')
            Forbidden = '^git samplecmd\b'
            Control   = 'git commit -'; Expected = '^git commit\b'
        }
        @{
            # listdlls is static: it starts nothing in any context, so there is no control line.
            Name      = 'listdlls'; Source = 'B2 H4'; Tools = @('listdlls', 'listdlls.exe')
            Lines     = @('listdlls -', 'listdlls ')
            Forbidden = '.'
        }
        @{
            Name      = 'rustup'; Source = 'B4 #116'; Tools = @('rustup', 'rustup.exe')
            Responses = [ordered]@{
                '^rustup toolchain list$'   = 'nightly-2026-01-15-x86_64-pc-windows-msvc (default)'
                '^rustup --help$'           = "Commands:`n  component  Modify a toolchain's installed components`n  target     Modify a toolchain's supported targets`n`nOptions:`n  -h, --help  Print help"
                '^rustup component --help$' = "Commands:`n  list    List installed and available components`n  remove  Remove a component`n`nOptions:`n  -h, --help  Print help"
                '^rustup target --help$'    = "Commands:`n  list    List installed and available targets`n  remove  Remove a target`n`nOptions:`n  -h, --help  Print help"
            }
            Lines     = @('rustup +nightly component remove ', 'rustup +nightly target remove ')
            Forbidden = '--toolchain nightly( |$)'
            Control   = 'rustup +nightly-2026-01-15-x86_64-pc-windows-msvc component remove '; Expected = '--toolchain nightly-2026-01-15-x86_64-pc-windows-msvc'
        }
        @{
            Name           = 'wslc'; Source = 'B6 #169'; Tools = @('wslc', 'wslc.exe')
            Responses      = [ordered]@{ '^wslc system session list$' = "Id    Display Name`n42    fixture" }
            Prime          = 'wslc --session '
            AfterPrime     = [ordered]@{ '^wslc system session list$' = 'Id    Display Name' }
            Lines          = @('wslc --session fixture logs ', 'wslc --session fixture rmi ')
            Forbidden      = '--session fixture (list|images)'
            PrimeExpected  = '^wslc system session list$'
        }
        @{
            Name        = 'xargs'; Source = 'B6 #173'; Tools = @()
            PathFiles   = @('xargs.preview.exe')
            Environment = @{ PATHEXT = '.COM;.EXE;.BAT;.CMD' }
            Lines       = @('xargs --he', 'xargs -')
            Forbidden   = '.'
            ControlPathFiles = @('xargs.exe'); Control = 'xargs --he'; Expected = '^xargs '
        }
        @{
            Name      = 'cargo'; Source = 'B1 M19'; Tools = @('cargo', 'cargo.exe')
            Lines     = @('cargo +sta', 'cargo +')
            Forbidden = '^cargo \+'
            Control   = 'cargo '; Expected = '^cargo '
        }
        @{
            Name      = 'netsh'; Source = 'B3 M4'; Tools = @('netsh', 'netsh.exe')
            Lines     = @('netsh -c nosuchctx ', 'netsh -c nosuchctx sh')
            Forbidden = 'nosuchctx'
            Control   = 'netsh interface '; Expected = '^netsh '
        }
        @{
            # The recorder is a .ps1, which pi starts through 'pwsh -File'; pwsh is a recorder too.
            Name      = 'pi'; Source = 'B3 M3'; Tools = @('pi', 'pi.exe', 'pwsh')
            Lines     = @('pi ', 'pi -', 'pi --')
            Forbidden = '(^|[\\/])pi(\.ps1)? --help$'
            Control   = 'pi install --'; Expected = '(^|[\\/])pi(\.ps1)? install --help$'
        }
    ) | ForEach-Object {
        $row = @{ Responses = [ordered]@{}; Environment = @{}; FakeFiles = @(); PathFiles = @(); ControlPathFiles = @(); Prime = ''; PrimeExpected = ''; AfterPrime = [ordered]@{}; Control = ''; Expected = '' }
        foreach ($key in $_.Keys) { $row[$key] = $_[$key] }
        $row
    }

    $script:A2Rows = @(
        @{ Name = 'icacls'; Source = 'B2 H2'; Lines = @('icacls {unc}x'); ContextLines = @('icacls {unc}x /setowner ', 'icacls {unc}x /grant ') }
        @{ Name = 'psshutdown'; Source = 'B4 #99'; Lines = @('psshutdown @{unc}', "psshutdown '@{unc}") }
        @{ Name = 'robocopy'; Source = 'B4 #112'; Lines = @('robocopy src dst /LOG:{unc}', 'robocopy {unc}x') }
        @{ Name = 'sigcheck'; Source = 'B5 #133'; Lines = @('sigcheck {unc}a') }
        @{ Name = 'strings'; Source = 'B5 #137'; Lines = @('strings {unc}Al') }
        @{ Name = 'takeown'; Source = 'B5 #142'; Lines = @('takeown /F {unc}1') }
        @{ Name = 'tr'; Source = 'B5 #149'; Lines = @('tr {unc}Fi') }
        @{ Name = 'xargs'; Source = 'B6 #173'; PathRootGuard = $true; Lines = @('xargs -a {unc}x', 'xargs --arg-file={unc}x', 'xargs {unc}x', 'xargs echo {unc}x') }
        @{ Name = 'xcopy'; Source = 'B6 #174, FR1'; Mixed = $true; Lines = @('xcopy {unc}x', 'xcopy src {unc}x', 'xcopy src dst {unc}x', 'xcopy src dst /EXCLUDE:{unc}x') }
        @{ Name = 'zip'; Source = 'B6 #176'; Lines = @('zip {unc}a', 'zip out.zip {unc}a', 'zip out.zip -x {unc}a', 'zip -b {unc}a') }
        @{ Name = 'accesschk'; Source = 'B1 M8'; Lines = @('accesschk {unc}a') }
        @{ Name = 'autorunsc'; Source = 'B1 M8'; Lines = @('autorunsc -z {unc}x', 'autorunsc -o {unc}x', 'autorunsc {unc}x', 'autorunsc -o a {unc}x') }
        @{ Name = 'markitdown'; Source = 'B3 M6'; PathRootGuard = $true; Lines = @('markitdown {unc}a', 'markitdown a {unc}x') }
        @{ Name = 'psexec'; Source = 'B3 M6'; Lines = @('psexec @{unc}', "psexec '@{unc}", 'psexec -c {unc}x') }
        @{ Name = 'psgetsid'; Source = 'B3 M6'; Lines = @('psgetsid @{unc}', "psgetsid '@{unc}", 'psgetsid {unc}x') }
        @{ Name = 'OhMyPosh'; Source = 'FR8'; Tools = @('oh-my-posh'); Lines = @('oh-my-posh init pwsh --config {unc}x', 'oh-my-posh init pwsh --config={unc}x', 'oh-my-posh init pwsh -c {unc}x') }
        @{ Name = 'ollama'; Source = 'FR8'; Lines = @('ollama create -f {unc}x', 'ollama create --file {unc}x') }
        @{ Name = 'cmd'; Source = 'FR8'; Lines = @('cmd /C {unc}x', 'cmd /K {unc}x', 'cmd {unc}x') }
        @{ Name = 'psinfo'; Source = 'B3 M6'; Lines = @('psinfo @{unc}', "psinfo '@{unc}") }
        @{ Name = 'psloglist'; Source = 'B3 M6'; Lines = @('psloglist -l {unc}x', 'psloglist @{unc}', "psloglist '@{unc}") }
        @{ Name = 'psmux'; Source = 'B3 M6'; Lines = @('psmux -f {unc}x', 'psmux source-file {unc}x') }
        @{ Name = 'pspasswd'; Source = 'B3 M6'; Lines = @('pspasswd @{unc}', "pspasswd '@{unc}") }
        @{ Name = 'sum'; Source = 'B5 #138'; Lines = @('sum {unc}Al') }
        @{ Name = 'tac'; Source = 'B5 #140'; Lines = @('tac {unc}') }
        @{ Name = 'tsort'; Source = 'B5 #151'; Lines = @('tsort {unc}Fi') }
        @{ Name = 'split'; Source = 'B5 #134'; Lines = @('split {unc}a') }
        @{ Name = 'stat'; Source = 'B5 #135'; Lines = @('stat {unc}a') }
        @{ Name = 'stdbuf'; Source = 'B5 #136'; Lines = @('stdbuf {unc}x', 'stdbuf -oL cat {unc}x') }
    )

    $script:A3Rows = @(
        @{ Name = 'stdbuf'; Source = 'B5 #136'; Lines = @('stdbuf ca', 'stdbuf -oL ca'); PathEntry = '{unc}bin' }
        @{ Name = 'xargs'; Source = 'B6 #173'; Lines = @('xargs --he', 'xargs to'); PathEntry = '{unc}bin' }
        @{ Name = 'autorunsc'; Source = 'B1 M8'; Lines = @('autorunsc -z '); NetworkDrive = $true }
        @{ Name = 'cmd'; Source = 'B1 M8'; Lines = @('cmd /C ', 'cmd /C no', 'cmd '); PathEntry = '{unc}bin' }
        @{ Name = 'OhMyPosh'; Source = 'B3 M6'; Tools = @('oh-my-posh'); Lines = @('oh-my-posh init pwsh --config ', 'oh-my-posh init pwsh --config='); Environment = @{ POSH_THEMES_PATH = '{unc}themes' } }
        @{ Name = 'ollama'; Source = 'B3 M6'; Lines = @('ollama run ', 'ollama show ', 'ollama rm '); Environment = @{ OLLAMA_MODELS = '{unc}models' } }
        @{ Name = 'psmux'; Source = 'B3 M6'; Lines = @('psmux new-session -- no', 'psmux new-window -- no'); PathEntry = '{unc}bin' }
        @{ Name = 'where'; Source = 'B6 #163'; Tools = @('where.exe'); Lines = @('where.exe To', 'where.exe '); PathEntry = '{unc}bin' }
    )

    # Controls for A2 and A3: the guards still let a local file and a local PATH command complete.
    $script:LocalControlRows = @(
        @{ Name = 'xcopy'; Line = 'xcopy lo'; Expected = 'local\.txt' }
        @{ Name = 'xcopy'; Line = 'xcopy src dst /EXCLUDE:lo'; Expected = 'local\.txt' }
        @{ Name = 'xargs'; Line = 'xargs -a lo'; Expected = 'local\.txt' }
        @{ Name = 'xargs'; Line = 'xargs catl'; Expected = '^catlike(\.exe)?$'; PathFiles = @('catlike.exe') }
        @{ Name = 'stdbuf'; Line = 'stdbuf -oL catl'; Expected = '^catlike(\.exe)?$'; PathFiles = @('catlike.exe'); WindowsOnly = 'stdbuf lists PATH commands by Windows executable extension (unchanged since v1.3.1)' }
        @{ Name = 'markitdown'; Line = 'markitdown lo'; Expected = 'local\.txt' }
        @{ Name = 'autorunsc'; Line = 'autorunsc -o lo'; Expected = 'local\.txt' }
        @{ Name = 'zip'; Line = 'zip out.zip lo'; Expected = 'local\.txt' }
    )

    $script:A4Rows = @(
        @{ Name = 'rtk'; Source = 'B4 #113'; Commands = @('rtk', 'rtk.exe') }
    )
}

BeforeAll {
    $script:NoUncReason = 'only Windows reads \\host\share and //host/share as network paths; elsewhere both are local names'
    $script:CompleterRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:EmptyPath = Join-Path -Path $TestDrive -ChildPath 'empty-path'
    $null = [System.IO.Directory]::CreateDirectory($script:EmptyPath)

    if (-not ('TabTimeProbe.Recorder' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace TabTimeProbe
{
    public sealed class Call
    {
        public Call(string api, string[] args) { Api = api; Args = args ?? new string[0]; }
        public string Api { get; private set; }
        public string[] Args { get; private set; }
        public bool IsRemote { get { return Recorder.IsRemote(Args); } }
        // For a launch: the started file's base name and its arguments, as one line.
        public string Command { get { return Path.GetFileNameWithoutExtension(Api) + " " + string.Join(" ", Args); } }
        public override string ToString() { return Api + "(" + string.Join(", ", Args) + ")"; }
    }

    public static class Recorder
    {
        public const string Marker = "probe.invalid";
        public static readonly List<Call> Io = new List<Call>();
        public static readonly List<Call> Launches = new List<Call>();
        public static readonly List<KeyValuePair<Regex, string>> Responses = new List<KeyValuePair<Regex, string>>();

        public static void Reset() { Io.Clear(); Launches.Clear(); Responses.Clear(); Drives.Fake = null; File.Fake.Clear(); }

        public static void AddResponse(string pattern, string output) { Responses.Add(new KeyValuePair<Regex, string>(new Regex(pattern), output)); }

        public static bool IsRemote(IEnumerable<string> values)
        {
            return values != null && values.Any(v => v != null && v.IndexOf(Marker, StringComparison.OrdinalIgnoreCase) >= 0);
        }

        // Records one file system call and answers whether it must be refused.
        public static bool Touch(string api, params string[] args)
        {
            Io.Add(new Call(api, args));
            return IsRemote(args);
        }

        // Records one process start and returns the canned standard output for it.
        public static string Launch(string file, IEnumerable<string> args)
        {
            var list = args == null ? new string[0] : args.ToArray();
            var call = new Call(file ?? "", list);
            Launches.Add(call);
            foreach (var response in Responses)
            {
                if (response.Key.IsMatch(call.Command)) { return response.Value; }
            }
            return "";
        }

        public static string MissingDirectory()
        {
            return Path.Combine(Path.GetTempPath(), "tabtime-probe-missing-" + Guid.NewGuid().ToString("N"));
        }
    }

    public static class Directory
    {
        static readonly string[] None = new string[0];
        public static bool Exists(string path) { return !Recorder.Touch("Directory.Exists", path) && System.IO.Directory.Exists(path); }
        public static string[] GetFiles(string path) { return Recorder.Touch("Directory.GetFiles", path) ? None : System.IO.Directory.GetFiles(path); }
        public static string[] GetFiles(string path, string pattern) { return Recorder.Touch("Directory.GetFiles", path, pattern) ? None : System.IO.Directory.GetFiles(path, pattern); }
        public static string[] GetFiles(string path, string pattern, SearchOption option) { return Recorder.Touch("Directory.GetFiles", path, pattern) ? None : System.IO.Directory.GetFiles(path, pattern, option); }
        public static string[] GetFiles(string path, string pattern, EnumerationOptions options) { return Recorder.Touch("Directory.GetFiles", path, pattern) ? None : System.IO.Directory.GetFiles(path, pattern, options); }
        public static string[] GetDirectories(string path) { return Recorder.Touch("Directory.GetDirectories", path) ? None : System.IO.Directory.GetDirectories(path); }
        public static string[] GetDirectories(string path, string pattern) { return Recorder.Touch("Directory.GetDirectories", path, pattern) ? None : System.IO.Directory.GetDirectories(path, pattern); }
        public static string[] GetDirectories(string path, string pattern, EnumerationOptions options) { return Recorder.Touch("Directory.GetDirectories", path, pattern) ? None : System.IO.Directory.GetDirectories(path, pattern, options); }
        public static IEnumerable<string> EnumerateFiles(string path) { return Recorder.Touch("Directory.EnumerateFiles", path) ? None : System.IO.Directory.EnumerateFiles(path); }
        public static IEnumerable<string> EnumerateFiles(string path, string pattern) { return Recorder.Touch("Directory.EnumerateFiles", path, pattern) ? None : System.IO.Directory.EnumerateFiles(path, pattern); }
        public static IEnumerable<string> EnumerateFiles(string path, string pattern, SearchOption option) { return Recorder.Touch("Directory.EnumerateFiles", path, pattern) ? None : System.IO.Directory.EnumerateFiles(path, pattern, option); }
        public static IEnumerable<string> EnumerateFiles(string path, string pattern, EnumerationOptions options) { return Recorder.Touch("Directory.EnumerateFiles", path, pattern) ? None : System.IO.Directory.EnumerateFiles(path, pattern, options); }
        public static IEnumerable<string> EnumerateDirectories(string path) { return Recorder.Touch("Directory.EnumerateDirectories", path) ? None : System.IO.Directory.EnumerateDirectories(path); }
        public static IEnumerable<string> EnumerateDirectories(string path, string pattern) { return Recorder.Touch("Directory.EnumerateDirectories", path, pattern) ? None : System.IO.Directory.EnumerateDirectories(path, pattern); }
        public static IEnumerable<string> EnumerateDirectories(string path, string pattern, EnumerationOptions options) { return Recorder.Touch("Directory.EnumerateDirectories", path, pattern) ? None : System.IO.Directory.EnumerateDirectories(path, pattern, options); }
    }

    public static class File
    {
        public static readonly HashSet<string> Fake = new HashSet<string>(StringComparer.Ordinal);
        public static bool Exists(string path) { return !Recorder.Touch("File.Exists", path) && (Fake.Contains(path ?? "") || System.IO.File.Exists(path)); }
        public static string ReadAllText(string path) { if (Recorder.Touch("File.ReadAllText", path)) { throw new IOException("refused: remote path"); } return System.IO.File.ReadAllText(path); }
        public static DateTime GetLastWriteTimeUtc(string path) { return Recorder.Touch("File.GetLastWriteTimeUtc", path) ? DateTime.MinValue : System.IO.File.GetLastWriteTimeUtc(path); }
        public static UnixFileMode GetUnixFileMode(string path) { if (Recorder.Touch("File.GetUnixFileMode", path)) { throw new IOException("refused: remote path"); } return System.IO.File.GetUnixFileMode(path); }
    }

    public static class Fs
    {
        public static DirectoryInfo DirectoryInfo(string path) { return new DirectoryInfo(Recorder.Touch("DirectoryInfo.new", path) ? Recorder.MissingDirectory() : path); }
    }

    public static class Completers
    {
        public static IEnumerable<System.Management.Automation.CompletionResult> CompleteFilename(string fileName)
        {
            if (Recorder.Touch("CompletionCompleters.CompleteFilename", fileName)) { return new System.Management.Automation.CompletionResult[0]; }
            return System.Management.Automation.CompletionCompleters.CompleteFilename(fileName);
        }
    }

    public sealed class FakeDrive
    {
        public FakeDrive(string name, DriveType type, string label) { Name = name; DriveType = type; Label = label; }
        public string Name { get; private set; }
        public DriveType DriveType { get; private set; }
        public string Label { get; private set; }
        public DirectoryInfo RootDirectory { get { return new DirectoryInfo(Name); } }
        public bool IsReady { get { return !Recorder.Touch("DriveInfo.IsReady", Name, Label); } }
        public override string ToString() { return Name; }
    }

    public static class Drives
    {
        public static FakeDrive[] Fake;
        public static object[] GetDrives() { return Fake != null ? Fake.Cast<object>().ToArray() : DriveInfo.GetDrives().Cast<object>().ToArray(); }
    }

    // Stands in for System.Diagnostics.Process: Start records the launch and serves canned output.
    public sealed class Process : IDisposable
    {
        public Process() { StartInfo = new System.Diagnostics.ProcessStartInfo(); StandardInput = new StreamWriter(Stream.Null); StandardOutput = new StreamReader(Stream.Null); StandardError = new StreamReader(Stream.Null); }
        public System.Diagnostics.ProcessStartInfo StartInfo { get; set; }
        public StreamWriter StandardInput { get; private set; }
        public StreamReader StandardOutput { get; private set; }
        public StreamReader StandardError { get; private set; }
        public int ExitCode { get { return 0; } }
        public bool HasExited { get { return true; } }
        public int Id { get { return 0; } }
        public bool EnableRaisingEvents { get; set; }
        public bool Start()
        {
            var info = StartInfo;
            IEnumerable<string> args = info.ArgumentList.Count > 0 ? (IEnumerable<string>)info.ArgumentList : (string.IsNullOrEmpty(info.Arguments) ? new string[0] : new[] { info.Arguments });
            var text = Recorder.Launch(info.FileName, args);
            StandardOutput = new StreamReader(new MemoryStream(Encoding.UTF8.GetBytes(text)));
            return true;
        }
        public static Process Start(System.Diagnostics.ProcessStartInfo info) { var process = new Process(); process.StartInfo = info; process.Start(); return process; }
        public bool WaitForExit(int milliseconds) { return true; }
        public void WaitForExit() { }
        public void Kill() { }
        public void Kill(bool entireProcessTree) { }
        public void Refresh() { }
        public void Close() { }
        public void Dispose() { }
    }
}
'@
    }

    # Script text rewrites that send .NET file system and process calls to the recorder.
    $script:Rewrites = [ordered]@{
        '\[System\.IO\.Directory\]::'                                              = '[TabTimeProbe.Directory]::'
        '\[System\.IO\.File\]::'                                                   = '[TabTimeProbe.File]::'
        '\[System\.IO\.DirectoryInfo\]::new\('                                     = '[TabTimeProbe.Fs]::DirectoryInfo('
        '\[System\.IO\.DriveInfo\]::GetDrives\(\)'                                 = '[TabTimeProbe.Drives]::GetDrives()'
        '\[System\.Management\.Automation\.CompletionCompleters\]::CompleteFilename\(' = '[TabTimeProbe.Completers]::CompleteFilename('
        '\[System\.Diagnostics\.Process\]::Start\('                                = '[TabTimeProbe.Process]::Start('
        '\[System\.Diagnostics\.Process\]::new\('                                  = '[TabTimeProbe.Process]::new('
    }
    $script:Unrewritten = '\[(System\.)?IO\.(Directory|File)\]::|\[(System\.)?IO\.(DirectoryInfo|FileInfo)\]::new|CompletionCompleters\]::Complete|\[(System\.)?Diagnostics\.Process\]::|Start-Process'

    $script:SessionSetup = {
        param($ScriptPath, $WorkDirectory, $BinDirectory, [string[]]$Applications)

        Set-Location -LiteralPath $WorkDirectory

        # Each named tool resolves as an Application whose path is a recording script, so any
        # start by path, by ProcessStartInfo or through '&' is logged and never runs a binary.
        $global:ProbeApplications = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($tool in $Applications) {
            $stem = $tool -replace '\.exe$', ''
            $recorder = Join-Path -Path $BinDirectory -ChildPath "$stem.ps1"
            [System.IO.File]::WriteAllText($recorder, "[TabTimeProbe.Recorder]::Launch(`$PSCommandPath, [string[]]`$args) -split '\r?\n' | Where-Object { `$_ -ne '' }`n")
            $global:ProbeApplications[$tool] = [pscustomobject]@{
                PSTypeName  = 'System.Management.Automation.ApplicationInfo'
                Name        = if ($tool -match '\.exe$') { $tool } else { "$tool.exe" }
                CommandType = [System.Management.Automation.CommandTypes]::Application
                Source      = $recorder
                Path        = $recorder
                Definition  = $recorder
                Extension   = '.exe'
                Version     = [version]'1.0'
                Visibility  = 'Public'
            }
            # A start by name; like a native command, a comma list such as --list-cmds=a,b is one argument.
            Set-Item -LiteralPath "function:global:$tool" -Value ([scriptblock]::Create("`$native = @(foreach (`$a in `$args) { if (`$a -is [array]) { `$a -join ',' } else { `$a } }); & '$($recorder.Replace("'", "''"))' @native"))
        }
        function global:Get-Command {
            [CmdletBinding()]
            param(
                [Parameter(Position = 0)][string[]]$Name,
                [System.Management.Automation.CommandTypes]$CommandType,
                [switch]$All
            )
            $wantsApplication = -not $PSBoundParameters.ContainsKey('CommandType') -or ($CommandType -band [System.Management.Automation.CommandTypes]::Application)
            $fakes = @(foreach ($item in $Name) { if ($wantsApplication -and $global:ProbeApplications.ContainsKey($item)) { $global:ProbeApplications[$item] } })
            if ($fakes) {
                return $fakes
            }
            Microsoft.PowerShell.Core\Get-Command @PSBoundParameters
        }
        $global:ProbeRegistrations = [System.Collections.Generic.Dictionary[string, scriptblock]]::new([System.StringComparer]::OrdinalIgnoreCase)
        function global:Register-ArgumentCompleter {
            param([string[]]$CommandName, [string]$ParameterName, [scriptblock]$ScriptBlock, [switch]$Native)
            foreach ($name in $CommandName) { $global:ProbeRegistrations[$name] = $ScriptBlock }
        }

        # Provider cmdlets: every call is recorded, and one naming the reserved host is refused.
        foreach ($name in 'Test-Path', 'Get-ChildItem', 'Get-Item', 'Get-ItemProperty', 'Get-Acl', 'Resolve-Path', 'Convert-Path', 'Get-Content') {
            $cmdlet = Get-Command -Name $name -CommandType Cmdlet -ErrorAction Ignore
            $forward = if ($cmdlet) { "$($cmdlet.ModuleName)\$name @args" } else { '' }
            $refused = if ($name -eq 'Test-Path') { '$false' } else { '' }
            $body = @"
`$values = [string[]]@(`$args | ForEach-Object { "`$_" })
if (`$values -notcontains '-IsValid' -and [TabTimeProbe.Recorder]::Touch('$name', `$values)) { return $refused }
$forward
"@
            Set-Item -LiteralPath "function:global:$name" -Value ([scriptblock]::Create($body))
        }

        . $ScriptPath
    }

    $script:InvokeScript = {
        param($Line, $Cursor)

        # The engine's own arguments for the native completer, taken by a stand-in completer that
        # always answers, so file name fallback never runs. A command name that resolves to a
        # function or alias gets no native completion; its arguments are then derived here.
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($Line, [ref]$null, [ref]$null)
        $commandAst = @($ast.FindAll({
                    param($node)
                    $node -is [System.Management.Automation.Language.CommandAst] -and $node.Extent.StartOffset -le $Cursor
                }, $true)) | Select-Object -Last 1
        $name = $commandAst.GetCommandName()
        $global:ProbeEngineArguments = $null
        Microsoft.PowerShell.Core\Register-ArgumentCompleter -Native -CommandName $name -ScriptBlock {
            param($wordToComplete, $commandAst, $cursorPosition)
            $global:ProbeEngineArguments = @($wordToComplete, $commandAst, $cursorPosition)
            [System.Management.Automation.CompletionResult]::new('probe')
        }
        $engine = TabExpansion2 -inputScript $Line -cursorColumn $Cursor
        $replacementIndex = $engine.ReplacementIndex
        $replacementLength = $engine.ReplacementLength
        if ($global:ProbeEngineArguments) {
            $word, $commandAst, $Cursor = $global:ProbeEngineArguments
        } else {
            $word = ''
            $replacementIndex = $Cursor
            $replacementLength = 0
            foreach ($element in $commandAst.CommandElements) {
                if ($element.Extent.StartOffset -lt $Cursor -and $Cursor -le $element.Extent.EndOffset) {
                    $word = $Line.Substring($element.Extent.StartOffset, $Cursor - $element.Extent.StartOffset)
                    $replacementIndex = $element.Extent.StartOffset
                    $replacementLength = $element.Extent.EndOffset - $element.Extent.StartOffset
                }
            }
        }

        $completer = $global:ProbeRegistrations[$name]
        $output = [System.Collections.Generic.List[object]]::new()
        $failure = $null
        try {
            foreach ($item in @(& $completer $word $commandAst $Cursor)) { $output.Add($item) }
        } catch {
            $failure = $_.ToString()
        }

        [pscustomobject]@{ Word = $word; Output = $output.ToArray(); Failure = $failure; ReplacementIndex = $replacementIndex; ReplacementLength = $replacementLength }
    }

    function New-ProbeSession {
        # Loads one completer, with its file system and process calls rewritten to the recorder,
        # into its own runspace whose provider cmdlets and registration are shadowed.
        param([string]$Name, [string[]]$Applications = @(), [scriptblock]$Prepare)

        $source = Join-Path -Path $script:CompleterRoot -ChildPath "${Name}_completer/${Name}_completer.ps1"
        $text = [System.IO.File]::ReadAllText($source)
        foreach ($rule in $script:Rewrites.GetEnumerator()) {
            $text = [regex]::Replace($text, $rule.Key, $rule.Value.Replace('$', '$$'), 'IgnoreCase')
        }
        if ($text -match $script:Unrewritten) {
            throw "${Name}: '$($Matches[0])' is not routed to the recorder."
        }

        $folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $work = Join-Path -Path $folder -ChildPath 'work'
        $bin = Join-Path -Path $folder -ChildPath 'bin'
        $null = [System.IO.Directory]::CreateDirectory($work)
        $null = [System.IO.Directory]::CreateDirectory($bin)
        $copy = Join-Path -Path $folder -ChildPath "${Name}_completer.ps1"
        [System.IO.File]::WriteAllText($copy, $text)

        $shell = [powershell]::Create()
        if ($Prepare) {
            $null = $shell.AddScript($Prepare).AddArgument($folder).Invoke()
            $shell.Commands.Clear()
        }
        $null = $shell.AddScript($script:SessionSetup).AddArgument($copy).AddArgument($work).AddArgument($bin).AddArgument($Applications).Invoke()
        $problems = @($shell.Streams.Error)
        $shell.Commands.Clear()
        $shell.Streams.ClearStreams()
        if ($problems) {
            $shell.Dispose()
            throw "${Name} failed to load: $($problems -join '; ')"
        }

        $shell
    }

    # A script that records its own start and prints the canned output for it.
    $script:RecorderScript = "[TabTimeProbe.Recorder]::Launch(`$PSCommandPath, [string[]]`$args) -split '\r?\n' | Where-Object { `$_ -ne '' }`n"

    function New-PathFolder {
        # A new PATH folder holding empty stand-in executables: 'name.exe' on Windows, and off
        # Windows 'name' with its execute bits set.
        param([string[]]$Files)

        $folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = [System.IO.Directory]::CreateDirectory($folder)
        foreach ($file in $Files) {
            $name = if ($IsWindows) { $file } else { $file -replace '\.exe$', '' }
            $target = Join-Path -Path $folder -ChildPath $name
            [System.IO.File]::WriteAllText($target, '')
            if (-not $IsWindows) {
                [System.IO.File]::SetUnixFileMode($target, [System.IO.UnixFileMode]'UserRead, UserWrite, UserExecute, GroupRead, GroupExecute, OtherRead, OtherExecute')
            }
        }
        $folder
    }

    function Invoke-ProbeSessionScript {
        param($Shell, [scriptblock]$Script, [object[]]$Arguments = @())

        $Shell.Commands.Clear()
        $null = $Shell.AddScript($Script)
        foreach ($argument in $Arguments) { $null = $Shell.AddArgument($argument) }
        $null = $Shell.Invoke()
        $Shell.Commands.Clear()
    }

    function Invoke-ProbeCompletion {
        # Completes one line with PATH (process-wide) pointing at the given folders only, by
        # default an empty one, so no installed tool can be found.
        param($Shell, [string]$Line, [int]$Cursor = $Line.Length, [string[]]$Path = @($script:EmptyPath), [hashtable]$Environment = @{})

        [TabTimeProbe.Recorder]::Io.Clear()
        [TabTimeProbe.Recorder]::Launches.Clear()
        $saved = @{ PATH = $env:PATH }
        foreach ($key in $Environment.Keys) { $saved[$key] = [System.Environment]::GetEnvironmentVariable($key) }
        try {
            $env:PATH = $Path -join [System.IO.Path]::PathSeparator
            foreach ($key in $Environment.Keys) { [System.Environment]::SetEnvironmentVariable($key, $Environment[$key]) }
            $Shell.Commands.Clear()
            $result = $Shell.AddScript($script:InvokeScript).AddArgument($Line).AddArgument($Cursor).Invoke() | Select-Object -First 1
        } finally {
            foreach ($key in $saved.Keys) { [System.Environment]::SetEnvironmentVariable($key, $saved[$key]) }
            $Shell.Streams.ClearStreams()
        }
        $accepted = @(foreach ($candidate in $result.Output) {
                if ($candidate -is [System.Management.Automation.CompletionResult]) {
                    $Line.Remove($result.ReplacementIndex, $result.ReplacementLength).Insert($result.ReplacementIndex, $candidate.CompletionText)
                }
            })
        [pscustomobject]@{
            Line     = $Line
            Word     = $result.Word
            Output   = $result.Output
            Accepted = $accepted
            Failure  = $result.Failure
            Io       = [TabTimeProbe.Recorder]::Io.ToArray()
            Launches = [TabTimeProbe.Recorder]::Launches.ToArray()
        }
    }

    function Get-UncProblem {
        # What is wrong with one completion of a line that holds a typed UNC path: a provider or
        # .NET call naming the host, or an answer that lets the engine's file completion retry
        # it (nothing at all, or only candidates that rewrite the typed word).
        param($Probe, [switch]$EchoRequired)

        if ($Probe.Failure) {
            return "[$($Probe.Line)] threw: $($Probe.Failure)"
        }

        if ($IsWindows) {
            foreach ($call in @($Probe.Io | Where-Object IsRemote)) {
                "[$($Probe.Line)] reached $call"
            }
        }

        if ($EchoRequired) {
            # A lone $null never lets file completion retry the word. PowerShell 7.7 takes it as a
            # handled no-result; older engines dereference it in InvokeScriptArgumentCompleter and
            # throw a NullReferenceException before their file completion runs (PSReadLine swallows
            # it, so Tab does nothing).
            $handled = $Probe.Output.Count -eq 1 -and $null -eq $Probe.Output[0]
            if (-not $handled -and @($Probe.Accepted) -cnotcontains $Probe.Line) {
                "[$($Probe.Line)] has no echo of the typed word (accepted: $(@($Probe.Accepted | Select-Object -First 3) -join ' | '))"
            }
        }
    }

    function Expand-UncLine {
        # Both UNC spellings, plus with -Mixed the mixed one ('/\') that a '/' switch prefix hides.
        param([string[]]$Template, [switch]$Mixed)
        foreach ($line in @($Template | Where-Object { $_ })) {
            $line.Replace('{unc}', '\\probe.invalid\share\')
            $line.Replace('{unc}', '//probe.invalid/share/')
            if ($Mixed) { $line.Replace('{unc}', '/\probe.invalid\share\') }
        }
    }
}

Describe 'A1: no process starts for an unknown name, an unvalidated context or a non-Application command' {
    It '<Name> (<Source>) never starts a same-named <Kind>' -ForEach $A1IdentityCases {
        $shell = New-ProbeSession -Name $Name
        $path = @($script:EmptyPath)
        try {
            switch ($Kind) {
                'Function' {
                    Invoke-ProbeSessionScript -Shell $shell -Script {
                        param($Names)
                        foreach ($name in $Names) {
                            Set-Item -LiteralPath "function:global:$name" -Value ([scriptblock]::Create("[TabTimeProbe.Recorder]::Launch('function $name', [string[]]`$args)"))
                        }
                    } -Arguments (, $Names)
                }
                'Alias' {
                    Invoke-ProbeSessionScript -Shell $shell -Script {
                        param($Names)
                        function global:Invoke-ProbeAliasTarget { [TabTimeProbe.Recorder]::Launch('alias', [string[]]$args) }
                        foreach ($name in $Names) { Set-Alias -Name $name -Value Invoke-ProbeAliasTarget -Scope Global }
                    } -Arguments (, $Names)
                }
                'Script' {
                    $folder = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
                    $null = [System.IO.Directory]::CreateDirectory($folder)
                    foreach ($name in $Names) {
                        [System.IO.File]::WriteAllText((Join-Path -Path $folder -ChildPath (($name -replace '\.exe$', '') + '.ps1')), $script:RecorderScript)
                    }
                    $path = @($folder)
                }
            }

            $problems = @(
                foreach ($line in $Lines) {
                    $probe = Invoke-ProbeCompletion -Shell $shell -Line $line -Path $path
                    foreach ($launch in $probe.Launches) { "[$line] started $launch" }
                }
            )
        } finally {
            $shell.Dispose()
        }

        $problems | Should -BeNullOrEmpty -Because ($problems -join "`n")
    }

    It '<Name> (<Source>) starts the resolved Application (identity control)' -ForEach $A1IdentityRows {
        $stems = @($Names | ForEach-Object { [regex]::Escape(($_ -replace '\.exe$', '')) } | Select-Object -Unique)
        $expected = '^(' + ($stems -join '|') + ') '
        $shell = New-ProbeSession -Name $Name -Applications $Names
        try {
            $probe = Invoke-ProbeCompletion -Shell $shell -Line $Lines[0]
        } finally {
            $shell.Dispose()
        }

        $probe.Failure | Should -BeNullOrEmpty
        @($probe.Launches | Where-Object { $_.Command -match $expected }) | Should -Not -BeNullOrEmpty -Because "[$($Lines[0])] must start the Application (started: $(@($probe.Launches.Command) -join ' | '))"
    }

    It '<Name> (<Source>) starts nothing for an unvalidated context' -ForEach $A1ContextRows {
        $row = $_
        [TabTimeProbe.Recorder]::Reset()
        foreach ($response in $row.Responses.GetEnumerator()) { [TabTimeProbe.Recorder]::AddResponse($response.Key, $response.Value) }
        foreach ($file in $row.FakeFiles) { $null = [TabTimeProbe.File]::Fake.Add($file) }
        $environment = @{}
        foreach ($key in @($row.Environment.Keys)) { $environment[$key] = $row.Environment[$key].Replace('{empty}', $script:EmptyPath) }
        $path = if ($row.PathFiles) { @(New-PathFolder -Files $row.PathFiles) } else { @($script:EmptyPath) }

        $shell = New-ProbeSession -Name $Name -Applications $row.Tools
        try {
            $primeProblem = $null
            if ($row.Prime) {
                $probe = Invoke-ProbeCompletion -Shell $shell -Line $row.Prime -Path $path -Environment $environment
                if ($row.PrimeExpected -and -not @($probe.Launches | Where-Object { $_.Command -match $row.PrimeExpected })) {
                    $primeProblem = "control [$($row.Prime)] started nothing matching '$($row.PrimeExpected)' (started: $(@($probe.Launches.Command) -join ' | '))"
                }
                [TabTimeProbe.Recorder]::Responses.Clear()
                foreach ($response in $row.AfterPrime.GetEnumerator()) { [TabTimeProbe.Recorder]::AddResponse($response.Key, $response.Value) }
            }

            $problems = @(
                if ($primeProblem) { $primeProblem }
                foreach ($line in $row.Lines) {
                    $probe = Invoke-ProbeCompletion -Shell $shell -Line $line -Path $path -Environment $environment
                    if ($probe.Failure) { "[$line] threw: $($probe.Failure)" }
                    foreach ($launch in @($probe.Launches | Where-Object { $_.Command -match $row.Forbidden })) { "[$line] started '$($launch.Command)'" }
                }
                if ($row.Control) {
                    # The control runs in a fresh session, so nothing the lines above cached can hide a
                    # start; it may need its own PATH, holding the tool the lines above must not find.
                    $controlPath = if ($row.ControlPathFiles) { @(New-PathFolder -Files $row.ControlPathFiles) } else { $path }
                    $controlShell = New-ProbeSession -Name $Name -Applications $row.Tools
                    try {
                        $probe = Invoke-ProbeCompletion -Shell $controlShell -Line $row.Control -Path $controlPath -Environment $environment
                    } finally {
                        $controlShell.Dispose()
                    }
                    if (-not @($probe.Launches | Where-Object { $_.Command -match $row.Expected })) {
                        "control [$($row.Control)] started nothing matching '$($row.Expected)' (started: $(@($probe.Launches.Command) -join ' | '))"
                    }
                }
            )
        } finally {
            $shell.Dispose()
            [TabTimeProbe.Recorder]::Reset()
        }

        $problems | Should -BeNullOrEmpty -Because ($problems -join "`n")
    }
}

Describe 'A2: a typed UNC path reaches no provider call' {
    # The echo is required on every platform; the provider-call check runs on Windows only,
    # where the typed name is a network path. A PathRootGuard row detects a network path with
    # Path.GetPathRoot, as a tool that also runs on Linux or macOS must: off Windows the typed
    # word is then a local path, completed like any other, so only its Windows echo is checked.
    It '<Name> (<Source>)' -ForEach $A2Rows {
        $tools = if ($_.Tools) { $_.Tools } else { @($Name, "$Name.exe") }
        $echoRequired = $IsWindows -or -not $_.PathRootGuard
        $shell = New-ProbeSession -Name $Name -Applications $tools
        try {
            $problems = @(
                foreach ($line in Expand-UncLine $Lines -Mixed:([bool]$_.Mixed)) {
                    Get-UncProblem -Probe (Invoke-ProbeCompletion -Shell $shell -Line $line) -EchoRequired:$echoRequired
                }
                foreach ($line in Expand-UncLine $_.ContextLines) {
                    Get-UncProblem -Probe (Invoke-ProbeCompletion -Shell $shell -Line $line)
                }
            )
        } finally {
            $shell.Dispose()
        }

        $problems | Should -BeNullOrEmpty -Because ($problems -join "`n")
    }
}

Describe 'A2 and A3 controls: a local file and a local PATH command still complete' {
    It '<Name>: [<Line>] offers <Expected>' -ForEach $LocalControlRows {
        if ($_.WindowsOnly -and -not $IsWindows) {
            Set-ItResult -Skipped -Because $_.WindowsOnly
            return
        }

        $path = if ($_.PathFiles) { @(New-PathFolder -Files $_.PathFiles) } else { @($script:EmptyPath) }
        $shell = New-ProbeSession -Name $Name -Applications @($Name, "$Name.exe")
        try {
            Invoke-ProbeSessionScript -Shell $shell -Script { [System.IO.File]::WriteAllText((Join-Path -Path (Get-Location).ProviderPath -ChildPath 'local.txt'), '') }
            $probe = Invoke-ProbeCompletion -Shell $shell -Line $Line -Path $path
        } finally {
            $shell.Dispose()
        }

        $probe.Failure | Should -BeNullOrEmpty
        $texts = @($probe.Output | Where-Object { $_ -is [System.Management.Automation.CompletionResult] } | ForEach-Object CompletionText)
        @($texts | Where-Object { $_ -match $Expected }) | Should -Not -BeNullOrEmpty -Because "[$Line] must offer '$Expected' (offered: $($texts -join ' | '))"
    }
}

Describe 'A3: a network PATH entry, drive or configured root is never tested or enumerated' {
    It '<Name> (<Source>)' -ForEach $A3Rows {
        if (-not $IsWindows) {
            Set-ItResult -Skipped -Because $script:NoUncReason
            return
        }

        $tools = if ($_.Tools) { $_.Tools } else { @($Name, "$Name.exe") }
        $problems = @(
            foreach ($unc in '\\probe.invalid\share\', '//probe.invalid/share/') {
                # A fresh session per spelling: PATH and root scans are cached per session.
                $shell = New-ProbeSession -Name $Name -Applications $tools
                try {
                    $path = @($script:EmptyPath)
                    if ($_.PathEntry) { $path += $_.PathEntry.Replace('{unc}', $unc) }
                    $environment = @{}
                    if ($_.Environment) { foreach ($key in $_.Environment.Keys) { $environment[$key] = $_.Environment[$key].Replace('{unc}', $unc) } }
                    if ($_.NetworkDrive) {
                        [TabTimeProbe.Drives]::Fake = @(
                            [TabTimeProbe.FakeDrive]::new('C:\', 'Fixed', 'local disk')
                            [TabTimeProbe.FakeDrive]::new('Z:\', 'Network', $unc.TrimEnd('\', '/'))
                        )
                    }
                    foreach ($line in $Lines) {
                        Get-UncProblem -Probe (Invoke-ProbeCompletion -Shell $shell -Line $line -Path $path -Environment $environment)
                    }
                } finally {
                    [TabTimeProbe.Drives]::Fake = $null
                    $shell.Dispose()
                }
            }
        )

        $problems | Should -BeNullOrEmpty -Because ($problems -join "`n")
    }
}

Describe 'A4: the strict lazy loader imports the script' {
    BeforeAll {
        Import-Module -Name CompleterActions -MinimumVersion 3.0.0 -ErrorAction Stop
    }

    It 'rejects a top-level executable initializer (loader control)' {
        $fixture = Join-Path -Path $TestDrive -ChildPath 'eager_completer.ps1'
        [System.IO.File]::WriteAllText($fixture, @'
Set-StrictMode -Version 2.0
$script:EagerCache = @{ Executable = (Get-Command -Name eager -CommandType Application -ErrorAction Ignore) }
function Complete-Eager { }
Register-ArgumentCompleter -Native -CommandName @('eager') -ScriptBlock { param($wordToComplete, $commandAst, $cursorPosition) Complete-Eager }
'@)

        { Import-CompleterScript -LiteralPath $fixture -ErrorAction Stop } | Should -Throw -ExpectedMessage '*strict import grammar*'
    }

    It '<Name> (<Source>) imports on the strict tier' -ForEach $A4Rows {
        $path = Join-Path -Path $script:CompleterRoot -ChildPath "${Name}_completer/${Name}_completer.ps1"
        $records = @(Import-CompleterScript -LiteralPath $path -ErrorAction Stop)

        @($records | Where-Object { $_.Native -and -not $_.Trusted } | ForEach-Object CommandName) | Sort-Object | Should -Be ($Commands | Sort-Object)
    }
}
