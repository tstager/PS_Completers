<#
.SYNOPSIS
    Registers a native PowerShell argument completer for code-insiders.

.DESCRIPTION
    Provides a hybrid static-first native argument completer for
    `code-insiders` and `code-insiders.cmd`.

    The completer covers:
    - root `code-insiders` options and subcommands
    - nested `tunnel`, `tunnel user`, and `tunnel service` command routing
    - enum-aware value completion for `--log`, `--sync`, `--locate-shell-integration-path`, and `chat --mode`
    - cached local extension ID completion from `--list-extensions`
    - profile name completion for `--profile`, read from the local storage.json
    - file and directory completion for path-bearing options
    - placeholder-oriented suggestions for free-form values like prompts, JSON, and locales

    The script is safe to dot-source multiple times and keeps its top level
    compatible with `Import-CompleterScript`.
#>

Set-StrictMode -Version Latest

function New-CodeInsidersCompletionResult {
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

function New-CodeInsidersOptionSpec {
    param(
        [string[]]$Tokens,
        [string]$Description,
        [string[]]$ValueKinds,
        [switch]$OptionalValue
    )

    foreach ($token in @($Tokens)) {
        [pscustomobject]@{
            Token         = $token
            Description   = $Description
            ValueKinds    = @($ValueKinds | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            OptionalValue = [bool]$OptionalValue
        }
    }
}

function New-CodeInsidersCommandSpec {
    param(
        [string]$Path,
        [string]$Description,
        [string[]]$Subcommands,
        [object[]]$Options,
        [string[]]$Positionals
    )

    [pscustomobject]@{
        Path        = if ($null -eq $Path) { '' } else { $Path }
        Description = $Description
        Subcommands = @($Subcommands)
        Options     = @($Options)
        Positionals = @($Positionals)
    }
}

function Test-CodeInsidersCacheFresh {
    param(
        [datetime]$LoadedAt,
        [int]$TtlSeconds
    )

    if ($LoadedAt -eq [datetime]::MinValue) {
        return $false
    }

    ((Get-Date) - $LoadedAt).TotalSeconds -lt $TtlSeconds
}

function Get-CodeInsidersUniqueStrings {
    param([string[]]$Items)

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $results = New-Object System.Collections.Generic.List[string]

    foreach ($item in @($Items)) {
        if ([string]::IsNullOrWhiteSpace($item)) {
            continue
        }

        if ($seen.Add($item)) {
            [void]$results.Add($item)
        }
    }

    @($results.ToArray())
}

function Get-CodeInsidersCompletionCache {
    if (-not (Get-Variable -Name CodeInsidersCompletionCache -Scope Script -ErrorAction Ignore)) {
        $rootOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('-d', '--diff') -Description 'Compare two files with each other.' -ValueKinds @('FilePath', 'FilePath')
            New-CodeInsidersOptionSpec -Tokens @('-m', '--merge') -Description 'Perform a three-way merge.' -ValueKinds @('FilePath', 'FilePath', 'FilePath', 'FilePath')
            New-CodeInsidersOptionSpec -Tokens @('-a', '--add') -Description 'Add folder(s) to the last active window.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--remove') -Description 'Remove folder(s) from the last active window.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('-g', '--goto') -Description 'Open a file at path:line[:character].' -ValueKinds @('GotoTarget')
            New-CodeInsidersOptionSpec -Tokens @('-n', '--new-window') -Description 'Force to open a new window.'
            New-CodeInsidersOptionSpec -Tokens @('-r', '--reuse-window') -Description 'Force to open in an already opened window.'
            New-CodeInsidersOptionSpec -Tokens @('--agents') -Description 'Open the agents window.'
            New-CodeInsidersOptionSpec -Tokens @('-w', '--wait') -Description 'Wait for files to be closed before returning.'
            New-CodeInsidersOptionSpec -Tokens @('--locale') -Description 'The locale to use.' -ValueKinds @('Locale')
            New-CodeInsidersOptionSpec -Tokens @('--user-data-dir') -Description 'Specifies the directory that user data is kept in.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--profile') -Description 'Open with the given profile.' -ValueKinds @('Profile')
            New-CodeInsidersOptionSpec -Tokens @('-h', '--help') -Description 'Print usage.'
            New-CodeInsidersOptionSpec -Tokens @('--extensions-dir') -Description 'Set the root path for extensions.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--list-extensions') -Description 'List the installed extensions.'
            New-CodeInsidersOptionSpec -Tokens @('--show-versions') -Description 'Show versions when using --list-extensions.'
            New-CodeInsidersOptionSpec -Tokens @('--category') -Description 'Filter installed extensions by category.' -ValueKinds @('Category')
            New-CodeInsidersOptionSpec -Tokens @('--install-extension') -Description 'Install or update an extension ID or VSIX path.' -ValueKinds @('InstallExtensionTarget')
            New-CodeInsidersOptionSpec -Tokens @('--pre-release') -Description 'Install the pre-release version when using --install-extension.'
            New-CodeInsidersOptionSpec -Tokens @('--force') -Description 'Update an extension to the latest version when using --install-extension.'
            New-CodeInsidersOptionSpec -Tokens @('--uninstall-extension') -Description 'Uninstall an extension.' -ValueKinds @('InstalledExtensionId')
            New-CodeInsidersOptionSpec -Tokens @('--update-extensions') -Description 'Update installed extensions.'
            New-CodeInsidersOptionSpec -Tokens @('--enable-proposed-api') -Description 'Enable proposed API features for an extension.' -ValueKinds @('InstalledExtensionId')
            New-CodeInsidersOptionSpec -Tokens @('--add-mcp') -Description 'Add a Model Context Protocol server definition JSON.' -ValueKinds @('Json')
            New-CodeInsidersOptionSpec -Tokens @('-v', '--version') -Description 'Print version.'
            New-CodeInsidersOptionSpec -Tokens @('--verbose') -Description 'Print verbose output.'
            New-CodeInsidersOptionSpec -Tokens @('--log') -Description 'Log level to use.' -ValueKinds @('LogLevel')
            New-CodeInsidersOptionSpec -Tokens @('-s', '--status') -Description 'Print process usage and diagnostics information.'
            New-CodeInsidersOptionSpec -Tokens @('--prof-startup') -Description 'Run CPU profiler during startup.'
            New-CodeInsidersOptionSpec -Tokens @('--disable-extensions') -Description 'Disable all installed extensions.'
            New-CodeInsidersOptionSpec -Tokens @('--disable-extension') -Description 'Disable the provided extension.' -ValueKinds @('InstalledExtensionId')
            New-CodeInsidersOptionSpec -Tokens @('--sync') -Description 'Turn sync on or off.' -ValueKinds @('Sync')
            New-CodeInsidersOptionSpec -Tokens @('--inspect-extensions') -Description 'Allow debugging and profiling of extensions.' -ValueKinds @('Port')
            New-CodeInsidersOptionSpec -Tokens @('--inspect-brk-extensions') -Description 'Allow debugging with the extension host paused after start.' -ValueKinds @('Port')
            New-CodeInsidersOptionSpec -Tokens @('--disable-lcd-text') -Description 'Disable LCD font rendering.'
            New-CodeInsidersOptionSpec -Tokens @('--disable-gpu') -Description 'Disable GPU hardware acceleration.'
            New-CodeInsidersOptionSpec -Tokens @('--disable-chromium-sandbox') -Description 'Disable the Chromium sandbox.'
            New-CodeInsidersOptionSpec -Tokens @('--locate-shell-integration-path') -Description 'Print the path to a terminal shell integration script.' -ValueKinds @('Shell')
            New-CodeInsidersOptionSpec -Tokens @('--telemetry') -Description 'Show all telemetry events VS Code collects.'
            New-CodeInsidersOptionSpec -Tokens @('--transient') -Description 'Run with temporary data and extension directories.'
        )

        $chatOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('-m', '--mode') -Description 'Mode to use for the chat session.' -ValueKinds @('ChatMode')
            New-CodeInsidersOptionSpec -Tokens @('-a', '--add-file') -Description 'Add a file as chat context.' -ValueKinds @('FilePath')
            New-CodeInsidersOptionSpec -Tokens @('--maximize') -Description 'Maximize the chat session view.'
            New-CodeInsidersOptionSpec -Tokens @('-r', '--reuse-window') -Description 'Reuse the last active window for the chat session.'
            New-CodeInsidersOptionSpec -Tokens @('-n', '--new-window') -Description 'Force a new empty window for the chat session.'
            New-CodeInsidersOptionSpec -Tokens @('--profile') -Description 'Open with the given profile.' -ValueKinds @('Profile')
        )

        $tunnelRootOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('--install-extension') -Description 'Preload and install extensions on connecting servers.' -ValueKinds @('InstallExtensionTarget')
            New-CodeInsidersOptionSpec -Tokens @('--server-data-dir') -Description 'Specifies the directory that server data is kept in.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--extensions-dir') -Description 'Set the root path for extensions.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--reconnection-grace-time') -Description 'Reconnection grace time in seconds.' -ValueKinds @('Number')
            New-CodeInsidersOptionSpec -Tokens @('--random-name') -Description 'Randomly name the machine.'
            New-CodeInsidersOptionSpec -Tokens @('--no-sleep') -Description 'Prevent the machine from going to sleep.'
            New-CodeInsidersOptionSpec -Tokens @('--name') -Description 'Set the machine name for port forwarding service.' -ValueKinds @('Name')
            New-CodeInsidersOptionSpec -Tokens @('--accept-server-license-terms') -Description 'Accept the server license terms.'
            New-CodeInsidersOptionSpec -Tokens @('-h', '--help') -Description 'Print help.'
            New-CodeInsidersOptionSpec -Tokens @('--cli-data-dir') -Description 'Directory where CLI metadata should be stored.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--verbose') -Description 'Print verbose output.'
            New-CodeInsidersOptionSpec -Tokens @('--log') -Description 'Log level to use.' -ValueKinds @('LogLevel')
        )

        $tunnelUserOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('-h', '--help') -Description 'Print help.'
            New-CodeInsidersOptionSpec -Tokens @('--cli-data-dir') -Description 'Directory where CLI metadata should be stored.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--verbose') -Description 'Print verbose output.'
            New-CodeInsidersOptionSpec -Tokens @('--log') -Description 'Log level to use.' -ValueKinds @('LogLevel')
        )

        $tunnelUserLoginOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('--access-token') -Description 'Access token to store for authentication.' -ValueKinds @('Token')
            New-CodeInsidersOptionSpec -Tokens @('--refresh-token') -Description 'Refresh token to store for authentication.' -ValueKinds @('Token')
            New-CodeInsidersOptionSpec -Tokens @('--provider') -Description 'Authentication provider to use.' -ValueKinds @('AuthProvider')
            New-CodeInsidersOptionSpec -Tokens @('-h', '--help') -Description 'Print help.'
            New-CodeInsidersOptionSpec -Tokens @('--cli-data-dir') -Description 'Directory where CLI metadata should be stored.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--verbose') -Description 'Print verbose output.'
            New-CodeInsidersOptionSpec -Tokens @('--log') -Description 'Log level to use.' -ValueKinds @('LogLevel')
        )

        $tunnelServiceInstallOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('--accept-server-license-terms') -Description 'Accept the server license terms.'
            New-CodeInsidersOptionSpec -Tokens @('--name') -Description 'Set the machine name for the tunnel service.' -ValueKinds @('Name')
            New-CodeInsidersOptionSpec -Tokens @('-h', '--help') -Description 'Print help.'
            New-CodeInsidersOptionSpec -Tokens @('--cli-data-dir') -Description 'Directory where CLI metadata should be stored.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--verbose') -Description 'Print verbose output.'
            New-CodeInsidersOptionSpec -Tokens @('--log') -Description 'Log level to use.' -ValueKinds @('LogLevel')
        )

        $serveWebOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('--host') -Description 'Host to listen on.' -ValueKinds @('Host')
            New-CodeInsidersOptionSpec -Tokens @('--socket-path') -Description 'Socket path to listen on.' -ValueKinds @('FilePath')
            New-CodeInsidersOptionSpec -Tokens @('--port') -Description 'Port to listen on.' -ValueKinds @('Port')
            New-CodeInsidersOptionSpec -Tokens @('--connection-token') -Description 'Secret included with all requests.' -ValueKinds @('Token')
            New-CodeInsidersOptionSpec -Tokens @('--connection-token-file') -Description 'File containing a connection token.' -ValueKinds @('FilePath')
            New-CodeInsidersOptionSpec -Tokens @('--without-connection-token') -Description 'Run without a connection token.'
            New-CodeInsidersOptionSpec -Tokens @('--accept-server-license-terms') -Description 'Accept the server license terms.'
            New-CodeInsidersOptionSpec -Tokens @('--server-base-path') -Description 'Path under which the web UI and server are provided.' -ValueKinds @('ServerBasePath')
            New-CodeInsidersOptionSpec -Tokens @('--server-data-dir') -Description 'Specifies the directory that server data is kept in.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--default-folder') -Description 'Workspace folder to open by default.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--default-workspace') -Description 'Workspace file to open by default.' -ValueKinds @('FilePath')
            New-CodeInsidersOptionSpec -Tokens @('--disable-telemetry') -Description 'Disable telemetry.'
            New-CodeInsidersOptionSpec -Tokens @('--commit-id') -Description 'Use a specific commit SHA for the client.' -ValueKinds @('CommitId')
            New-CodeInsidersOptionSpec -Tokens @('-h', '--help') -Description 'Print help.'
            New-CodeInsidersOptionSpec -Tokens @('--cli-data-dir') -Description 'Directory where CLI metadata should be stored.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--verbose') -Description 'Print verbose output.'
            New-CodeInsidersOptionSpec -Tokens @('--log') -Description 'Log level to use.' -ValueKinds @('LogLevel')
        )

        $agentGlobalOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('-h', '--help') -Description 'Print help.'
            New-CodeInsidersOptionSpec -Tokens @('--cli-data-dir') -Description 'Directory where CLI metadata should be stored.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--verbose') -Description 'Print verbose output.'
            New-CodeInsidersOptionSpec -Tokens @('--log') -Description 'Log level to use.' -ValueKinds @('LogLevel')
        )

        $agentOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('--host') -Description 'Host the agent host should bind on (default: localhost).' -ValueKinds @('Host')
            New-CodeInsidersOptionSpec -Tokens @('--port') -Description 'Port the agent host should bind on (0 picks a free port).' -ValueKinds @('Port')
            New-CodeInsidersOptionSpec -Tokens @('--connection-token') -Description 'Secret included with all requests.' -ValueKinds @('Token')
            New-CodeInsidersOptionSpec -Tokens @('--connection-token-file') -Description 'File containing a connection token.' -ValueKinds @('FilePath')
            New-CodeInsidersOptionSpec -Tokens @('--without-connection-token') -Description 'Run without a connection token.'
            New-CodeInsidersOptionSpec -Tokens @('--server-data-dir') -Description 'Specifies the directory that server data is kept in.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--user-data-dir') -Description 'Overrides the user data directory that homes the agent-host endpoint registry.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--replace') -Description 'Stop any agent host already running on this machine and start a fresh one.'
            New-CodeInsidersOptionSpec -Tokens @('--new-instance') -Description 'Always start a brand new standalone supervisor.'
            New-CodeInsidersOptionSpec -Tokens @('--foreground') -Description 'Run a newly started supervisor in the foreground instead of detaching it.'
            New-CodeInsidersOptionSpec -Tokens @('--tunnel') -Description 'Expose the agent host over a dev tunnel.'
            New-CodeInsidersOptionSpec -Tokens @('--name') -Description 'Sets the machine name for the tunnel.' -ValueKinds @('Name')
            New-CodeInsidersOptionSpec -Tokens @('--random-name') -Description 'Randomly name the machine for the tunnel.'
            New-CodeInsidersOptionSpec -Tokens @('--idle-timeout') -Description 'Terminate the supervisor after this many seconds without a connected client.' -ValueKinds @('Number')
        ) + $agentGlobalOptions

        $agentClientOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('--user-data-dir') -Description 'Directory containing the shared agent host registry used for discovery.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--address') -Description 'WebSocket address of a running agent host.' -ValueKinds @('Address')
            New-CodeInsidersOptionSpec -Tokens @('--tunnel') -Description 'Connect via a named dev tunnel instead of the local address.' -ValueKinds @('TunnelName')
        )

        $agentPsOptions = $agentClientOptions + @(
            New-CodeInsidersOptionSpec -Tokens @('--json') -Description 'Output results as JSON instead of a human-readable table.'
            New-CodeInsidersOptionSpec -Tokens @('-a', '--all') -Description 'Show all sessions, including idle and archived ones.'
        ) + $agentGlobalOptions

        $agentSessionOptions = $agentClientOptions + $agentGlobalOptions

        $agentKillOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('--user-data-dir') -Description 'Directory containing the shared agent host registry used for discovery.' -ValueKinds @('DirectoryPath')
            New-CodeInsidersOptionSpec -Tokens @('--instance-id') -Description 'Instance ID of the standalone agent host to kill.' -ValueKinds @('InstanceId')
        ) + $agentGlobalOptions

        $agentEndpointsOptions = @(
            New-CodeInsidersOptionSpec -Tokens @('--user-data-dir') -Description 'Overrides the user data directory used to locate the shared agent host registry.' -ValueKinds @('DirectoryPath')
        ) + $agentGlobalOptions

        $commandSpecs = @(
            New-CodeInsidersCommandSpec -Path '' -Description 'Visual Studio Code - Insiders CLI.' -Subcommands @('chat', 'serve-web', 'agent', 'tunnel') -Options $rootOptions -Positionals @('RootInput')
            New-CodeInsidersCommandSpec -Path 'chat' -Description 'Run a chat session in the current working directory.' -Subcommands @() -Options $chatOptions -Positionals @('Prompt')
            New-CodeInsidersCommandSpec -Path 'serve-web' -Description 'Run a local web version of Visual Studio Code - Insiders.' -Subcommands @() -Options $serveWebOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'agent' -Description 'Start and interact with AI agent hosts.' -Subcommands @('host', 'ps', 'stop', 'kill', 'logs', 'endpoints', 'help') -Options $agentOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'agent host' -Description 'Start a local agent host server.' -Subcommands @() -Options $agentOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'agent ps' -Description 'List active sessions on a running agent host.' -Subcommands @() -Options $agentPsOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'agent stop' -Description 'Cancel the active turn of a session.' -Subcommands @() -Options $agentSessionOptions -Positionals @('AgentSession')
            New-CodeInsidersCommandSpec -Path 'agent kill' -Description 'Forcefully kill the running agent host process tree.' -Subcommands @() -Options $agentKillOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'agent logs' -Description 'Stream live session events.' -Subcommands @() -Options $agentSessionOptions -Positionals @('AgentSession')
            New-CodeInsidersCommandSpec -Path 'agent endpoints' -Description 'Print every live agent host endpoint as a single JSON document.' -Subcommands @() -Options $agentEndpointsOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'agent help' -Description 'Print agent help.' -Subcommands @() -Options @() -Positionals @('AgentSubcommand')
            New-CodeInsidersCommandSpec -Path 'tunnel' -Description 'Create a tunnel that is accessible from vscode.dev.' -Subcommands @('prune', 'kill', 'restart', 'status', 'rename', 'unregister', 'user', 'service', 'help') -Options $tunnelRootOptions -Positionals @()
            # The tunnel leaves accept only -h/--help plus the clap GLOBAL OPTIONS trio (verified
            # against 'tunnel prune --help' and friends); the tunnel-root block does not apply there.
            New-CodeInsidersCommandSpec -Path 'tunnel prune' -Description 'Delete all servers that are not currently running.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel kill' -Description 'Stop any running tunnel on the system.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel restart' -Description 'Restart any running tunnel on the system.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel status' -Description 'Get whether a tunnel is running on the current machine.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel rename' -Description 'Rename this machine for the port forwarding service.' -Subcommands @() -Options $tunnelUserOptions -Positionals @('Name')
            New-CodeInsidersCommandSpec -Path 'tunnel unregister' -Description 'Remove this machine association from the port forwarding service.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel help' -Description 'Print tunnel help.' -Subcommands @() -Options @() -Positionals @('TunnelSubcommand')
            New-CodeInsidersCommandSpec -Path 'tunnel user' -Description 'Manage tunnel user authentication.' -Subcommands @('login', 'logout', 'show', 'help') -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel user login' -Description 'Log in to the port forwarding service.' -Subcommands @() -Options $tunnelUserLoginOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel user logout' -Description 'Log out of the port forwarding service.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel user show' -Description 'Show the logged-in tunnel account.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel user help' -Description 'Print tunnel user help.' -Subcommands @() -Options @() -Positionals @('TunnelUserSubcommand')
            New-CodeInsidersCommandSpec -Path 'tunnel service' -Description 'Manage the tunnel service.' -Subcommands @('install', 'uninstall', 'log', 'help') -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel service install' -Description 'Install or reinstall the tunnel service.' -Subcommands @() -Options $tunnelServiceInstallOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel service uninstall' -Description 'Uninstall and stop the tunnel service.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel service log' -Description 'Show logs for the running tunnel service.' -Subcommands @() -Options $tunnelUserOptions -Positionals @()
            New-CodeInsidersCommandSpec -Path 'tunnel service help' -Description 'Print tunnel service help.' -Subcommands @() -Options @() -Positionals @('TunnelServiceSubcommand')
        )

        $specLookup = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($spec in $commandSpecs) {
            $specLookup[$spec.Path] = $spec
        }

        $script:CodeInsidersCompletionCache = @{
            SpecLookup              = $specLookup
            RuntimeCacheTtlSeconds  = 120
            CommandPath             = $null
            CommandPathProbed       = $false
            ExtensionIds            = @()
            ExtensionIdsLoadedAt    = [datetime]::MinValue
            ProfileNames            = @()
            ProfileNamesStamp       = $null
        }
    }

    $script:CodeInsidersCompletionCache
}

function Resolve-CodeInsidersCommandName {
    $cache = Get-CodeInsidersCompletionCache
    if ($cache.CommandPathProbed) {
        return $cache.CommandPath
    }

    $cache.CommandPathProbed = $true
    $cache.CommandPath = $null

    # Only an application is started: a code-insiders.ps1, function or alias never runs on Tab.
    foreach ($name in @('code-insiders.cmd', 'code-insiders')) {
        $command = Get-Command -Name $name -CommandType Application -ErrorAction Ignore | Select-Object -First 1
        if ($command) {
            $cache.CommandPath = $command.Source
            break
        }
    }

    $cache.CommandPath
}

function Invoke-CodeInsidersCapture {
    param(
        [string[]]$Arguments,
        [int]$TimeoutMs = 5000,
        [int]$MaximumBytes = 1MB
    )

    $commandName = Resolve-CodeInsidersCommandName
    if ([string]::IsNullOrWhiteSpace($commandName)) {
        return @()
    }

    # Stdin is closed so nothing can wait for input. One deadline covers both the end of the
    # output (a descendant holding the pipe open counts) and the exit; output goes into a
    # fixed-size stream, so a write past the cap faults the copy instead of growing memory.
    # On a miss the process tree is killed and the caller caches the empty result briefly.
    $text = $null
    $started = $false
    $errorCountBefore = $Error.Count
    $process = [System.Diagnostics.Process]::new()
    $bytes = [byte[]]::new($MaximumBytes)
    $buffer = [System.IO.MemoryStream]::new($bytes, $true)
    try {
        $process.StartInfo = [System.Diagnostics.ProcessStartInfo]::new($commandName)
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardInput = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        foreach ($argument in @($Arguments)) {
            [void]$process.StartInfo.ArgumentList.Add($argument)
        }

        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        $started = $process.Start()
        $process.StandardInput.Close()
        $copy = $process.StandardOutput.BaseStream.CopyToAsync($buffer)
        [void]$process.StandardError.BaseStream.CopyToAsync([System.IO.Stream]::Null)
        if ($copy.Wait($TimeoutMs) -and
            $process.WaitForExit([int][math]::Max(0, $TimeoutMs - $clock.ElapsedMilliseconds))) {
            $text = [System.Text.Encoding]::UTF8.GetString($bytes, 0, [int]$buffer.Position)
        }
    } catch {
        $text = $null
    } finally {
        if ($started) {
            try {
                if (-not $process.HasExited) {
                    $process.Kill($true)
                }
            } catch {
                $text = $null
            }
        }

        $process.Dispose()
        $buffer.Dispose()
        # A launcher that fails, hangs or floods is a cached miss, not a fault to leave in $Error.
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }
    }

    if ($null -eq $text) {
        return @()
    }

    @(($text -replace '\e\[[0-9;?]*[ -/]*[@-~]', '') -split '\r?\n')
}

function Remove-CodeInsidersOuterQuotes {
    param([string]$Value)

    if ($null -eq $Value) {
        return ''
    }

    $Value.Trim([char[]]@([char]34, [char]39))
}

function ConvertFrom-CodeInsidersTypedWord {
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

function ConvertTo-CodeInsidersQuotedValue {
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

        $QuoteChar = "'"
    }

    if ($QuoteChar -match '^[''\u2018-\u201B]$') {
        return $QuoteChar + ($Value -replace '([''\u2018-\u201B])', '$1$1') + $QuoteChar
    }

    $QuoteChar + ($Value -replace '([`"$\u201C-\u201E])', '`$1') + $QuoteChar
}

function Test-CodeInsidersPathLikeInput {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }

    # A provider-qualified FileSystem path ('FileSystem::\\host\share') is classified like its
    # bare form, so it reaches the local-directory guard too.
    $cleanValue = ConvertFrom-CodeInsidersTypedWord -Value $Value
    $cleanValue -match '^(?:(?:Microsoft\.PowerShell\.Core\\)?FileSystem::)?(?:\.{1,2}[\\/]|[\\/]|~[\\/]|[A-Za-z]:)'
}

function Get-CodeInsidersTokenText {
    param([System.Management.Automation.Language.Ast]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Element.Value
    }

    if ($Element -is [System.Management.Automation.Language.CommandParameterAst]) {
        return $Element.Extent.Text
    }

    $Element.Extent.Text
}

function Get-CodeInsidersCurrentToken {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The raw typed word, quotes included: $wordToComplete drops or re-closes typed quotes.
    # The parser keeps an unterminated quoted word as one element running to the cursor.
    foreach ($element in ($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            return $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        }
    }

    ''
}

function Get-CodeInsidersArgumentTokens {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $tokens = @()
    foreach ($element in $CommandAst.CommandElements | Select-Object -Skip 1) {
        if ($element.Extent.EndOffset -lt $CursorPosition) {
            $tokens += Get-CodeInsidersTokenText -Element $element
        }
    }

    $tokens
}

function Get-CodeInsidersCommandSpec {
    param([string]$PathKey)

    $cache = Get-CodeInsidersCompletionCache
    if ($cache.SpecLookup.ContainsKey($PathKey)) {
        return $cache.SpecLookup[$PathKey]
    }

    $null
}

function Find-CodeInsidersOptionSpec {
    param(
        [string]$PathKey,
        [string]$Token
    )

    $spec = Get-CodeInsidersCommandSpec -PathKey $PathKey
    foreach ($option in @($spec.Options)) {
        if ($option.Token.Equals($Token, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $option
        }
    }

    $null
}

function Get-CodeInsidersExtensionIds {
    $cache = Get-CodeInsidersCompletionCache
    if (Test-CodeInsidersCacheFresh -LoadedAt $cache.ExtensionIdsLoadedAt -TtlSeconds $cache.RuntimeCacheTtlSeconds) {
        return $cache.ExtensionIds
    }

    $cache.ExtensionIds = Get-CodeInsidersUniqueStrings -Items (
        Invoke-CodeInsidersCapture -Arguments @('--list-extensions') |
            ForEach-Object {
                $trimmed = $_.Trim()
                if ($trimmed -match '^[A-Za-z0-9][A-Za-z0-9._-]*\.[A-Za-z0-9][A-Za-z0-9._-]*$') {
                    $trimmed
                }
            }
    )
    $cache.ExtensionIdsLoadedAt = Get-Date
    $cache.ExtensionIds
}

function Get-CodeInsidersProfileNames {
    # --profile resolves by exact, case-sensitive name against the profiles VS Code keeps in
    # storage.json (userDataProfiles). The built-in profile is always present as 'Default'
    # (its English display name). A passive file read keyed on the file's write time, no process;
    # .NET file APIs keep a cold Tab from paying for the Management module autoload.
    $cache = Get-CodeInsidersCompletionCache
    $storageFile = if ([string]::IsNullOrWhiteSpace($env:APPDATA)) { $null } else { [System.IO.FileInfo]::new([System.IO.Path]::Combine($env:APPDATA, 'Code - Insiders', 'User', 'globalStorage', 'storage.json')) }
    $stamp = if ($storageFile -and $storageFile.Exists) { $storageFile.FullName + '|' + $storageFile.LastWriteTimeUtc.Ticks } else { 'missing' }
    if ($cache.ProfileNamesStamp -eq $stamp) {
        return $cache.ProfileNames
    }

    $names = New-Object System.Collections.Generic.List[string]
    [void]$names.Add('Default')
    if ($stamp -ne 'missing') {
        $errorCountBefore = $Error.Count
        try {
            $storage = [System.IO.File]::ReadAllText($storageFile.FullName) | ConvertFrom-Json -AsHashtable -ErrorAction Stop
            if ($storage -is [System.Collections.IDictionary] -and $storage.ContainsKey('userDataProfiles')) {
                foreach ($userProfile in @($storage['userDataProfiles'])) {
                    if ($userProfile -is [System.Collections.IDictionary] -and $userProfile['name'] -is [string] -and -not [string]::IsNullOrWhiteSpace($userProfile['name']) -and -not $names.Contains($userProfile['name'])) {
                        [void]$names.Add($userProfile['name'])
                    }
                }
            }
        } catch {
            Write-Debug ('code-insiders completer: cannot read profiles from storage.json: ' + $_.Exception.Message)
        } finally {
            # A storage.json mid-write is an expected miss, not a fault to leave in $Error.
            while ($Error.Count -gt $errorCountBefore) {
                $Error.RemoveAt(0)
            }
        }
    }

    $cache.ProfileNames = @($names.ToArray())
    $cache.ProfileNamesStamp = $stamp
    $cache.ProfileNames
}

function Get-CodeInsidersProfileResults {
    param(
        [string]$CurrentValue,
        [string]$Prefix = ''
    )

    $quoteChar = if (-not [string]::IsNullOrEmpty($CurrentValue) -and ($CurrentValue[0] -eq [char]34 -or $CurrentValue[0] -eq [char]39)) { [string]$CurrentValue[0] } else { '' }
    $typedValue = Remove-CodeInsidersOuterQuotes -Value $CurrentValue
    $results = New-Object System.Collections.Generic.List[object]

    # Real profile names lead so a single Tab inserts one; the placeholder stays last for a new name.
    foreach ($name in @(Get-CodeInsidersProfileNames)) {
        if (-not $name.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        $completionText = if ($quoteChar -eq '"') {
            '"' + $name.Replace('`', '``').Replace('"', '`"').Replace('$', '`$') + '"'
        } elseif ($quoteChar -or $name -match '[\s{}();,|&<>''"`$]' -or $name -match '^[@#]') {
            "'" + $name.Replace("'", "''") + "'"
        } else {
            $name
        }

        [void]$results.Add((New-CodeInsidersCompletionResult -CompletionText ($Prefix + $completionText) -ToolTip 'Profile name.' -ListItemText $name))
    }

    if ([string]::IsNullOrWhiteSpace($CurrentValue)) {
        [void]$results.Add((New-CodeInsidersCompletionResult -CompletionText ($Prefix + "'<profile>'") -ToolTip 'Profile name.' -ListItemText '<profile>'))
    }

    # Profile names are case-sensitive in the CLI, so no case-insensitive dedupe here.
    @($results.ToArray())
}

function Get-CodeInsidersCommandState {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $currentToken = Get-CodeInsidersCurrentToken -CommandAst $CommandAst -CursorPosition $CursorPosition
    $tokens = Get-CodeInsidersArgumentTokens -CommandAst $CommandAst -CursorPosition $CursorPosition

    $pathTokens = New-Object System.Collections.Generic.List[string]
    $positionals = New-Object System.Collections.Generic.List[string]
    $pendingValue = $null
    $afterDoubleDash = $false
    $pathKey = ''

    foreach ($token in @($tokens)) {
        if ($afterDoubleDash) {
            [void]$positionals.Add($token)
            continue
        }

        if ($pendingValue) {
            $nextIndex = $pendingValue.ValueIndex + 1
            if ($nextIndex -lt $pendingValue.Option.ValueKinds.Count) {
                $pendingValue = [pscustomobject]@{
                    Option     = $pendingValue.Option
                    ValueIndex = $nextIndex
                }
            } else {
                $pendingValue = $null
            }
            continue
        }

        if ($token -eq '--') {
            $afterDoubleDash = $true
            continue
        }

        if ($token -match '^(?<option>--[A-Za-z0-9-]+)=(?<value>.*)$') {
            $option = Find-CodeInsidersOptionSpec -PathKey $pathKey -Token $matches['option']
            if ($option) {
                continue
            }
        }

        if ($token.StartsWith('-') -and $token -ne '-') {
            $option = Find-CodeInsidersOptionSpec -PathKey $pathKey -Token $token
            if ($option) {
                if ($option.ValueKinds.Count -gt 0 -and -not $option.OptionalValue) {
                    $pendingValue = [pscustomobject]@{
                        Option     = $option
                        ValueIndex = 0
                    }
                }
                continue
            }
        }

        if ($pathTokens.Count -eq 0) {
            $rootSpec = Get-CodeInsidersCommandSpec -PathKey ''
            if ($rootSpec.Subcommands -contains $token) {
                [void]$pathTokens.Add($token)
                $pathKey = $token
                continue
            }
        } else {
            $currentSpec = Get-CodeInsidersCommandSpec -PathKey $pathKey
            if ($currentSpec -and $currentSpec.Subcommands -contains $token) {
                [void]$pathTokens.Add($token)
                $pathKey = [string]::Join(' ', $pathTokens)
                continue
            }
        }

        [void]$positionals.Add($token)
    }

    [pscustomobject]@{
        PathKey       = $pathKey
        CurrentToken  = $currentToken
        Positionals   = @($positionals.ToArray())
        PendingValue  = $pendingValue
        AfterDoubleDash = $afterDoubleDash
    }
}

function Test-CodeInsidersLocalDirectory {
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
        if ($provider.Name -ne 'FileSystem') {
            return $false
        }

        # A drive-less rooted path ('FileSystem::\dir') names the current location's root.
        $fullPath = [System.IO.Path]::GetFullPath($resolved, $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath)
        $root = [System.IO.Path]::GetPathRoot($fullPath)
        if ($fullPath -match '^[\\/]{2}' -or [string]::IsNullOrEmpty($root)) {
            return $false
        }

        [System.IO.DriveInfo]::new($root).DriveType -ne [System.IO.DriveType]::Network
    } catch {
        # An unknown drive, provider or root is an expected miss while completing, not a fault
        # to leave behind in $Error.
        while ($Error.Count -gt $errorCountBefore) {
            $Error.RemoveAt(0)
        }

        $false
    }
}

function Get-CodeInsidersPathCompletions {
    param(
        [string]$InputPath,
        [string]$Prefix = '',
        [switch]$DirectoriesOnly,
        [switch]$FilesOnly
    )

    $cleanInput = ConvertFrom-CodeInsidersTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # The directory part of a relative word is kept exactly as typed (.\, ./, ..\, sub/).
    $typedDir = ''
    if ([string]::IsNullOrWhiteSpace($cleanInput)) {
        $parent = '.'
        $leaf = ''
    } elseif ($cleanInput -match '^(?<dir>.*[\\/])(?<leaf>[^\\/]*)$') {
        $typedDir = $matches['dir']
        $parent = $typedDir
        $leaf = $matches['leaf']
    } else {
        $parent = Split-Path -Path $cleanInput -Parent
        if ([string]::IsNullOrWhiteSpace($parent)) {
            $parent = '.'
        }
        $leaf = Split-Path -Path $cleanInput -Leaf
    }

    # Only a local file system directory is looked up. Anything else echoes the typed word, so
    # PowerShell's own file completion does not retry the same location.
    if (-not (Test-CodeInsidersLocalDirectory -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return @()
        }

        return New-CodeInsidersCompletionResult -CompletionText ($Prefix + $InputPath) -ToolTip $InputPath -ListItemText $InputPath
    }

    $filter = [System.Management.Automation.WildcardPattern]::Escape($leaf) + '*'
    $items = @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore | Where-Object { $_.Name -like $filter })
    if ($DirectoriesOnly) {
        $items = @($items | Where-Object { $_.PSIsContainer })
    } elseif ($FilesOnly) {
        $items = @($items | Where-Object { -not $_.PSIsContainer })
    }

    $separator = if ($typedDir.EndsWith('/') -and -not [System.IO.Path]::IsPathRooted($cleanInput)) { '/' } else { [string][System.IO.Path]::DirectorySeparatorChar }

    foreach ($item in $items) {
        $completionText = if ($cleanInput -and -not [System.IO.Path]::IsPathRooted($cleanInput)) {
            $typedDir + $item.Name
        } else {
            $item.FullName
        }

        # PowerShell parses a bare word starting with a dash as a parameter: lead it with .\ as
        # PowerShell's own file completion does.
        if (-not $Prefix -and $completionText -match '^[-\u2013-\u2015]') {
            $completionText = '.' + $separator + $completionText
        }

        if ($item.PSIsContainer -and -not $completionText.EndsWith($separator)) {
            $completionText += $separator
        }

        # An attached --option= prefix goes inside the quotes so the whole word stays one argument.
        $completionText = ConvertTo-CodeInsidersQuotedValue -Value ($Prefix + $completionText) -QuoteChar $quoteChar

        New-CodeInsidersCompletionResult -CompletionText $completionText -ToolTip $item.FullName -ListItemText $item.Name
    }
}

function New-CodeInsidersLiteralValueResults {
    param(
        [string]$CurrentValue,
        [string]$Placeholder,
        [string]$ToolTip,
        [string]$Prefix = ''
    )

    # A placeholder is shown as typed but inserted as one quoted literal, never as syntax.
    if ([string]::IsNullOrWhiteSpace($CurrentValue)) {
        return @(
            New-CodeInsidersCompletionResult -CompletionText ($Prefix + (ConvertTo-CodeInsidersQuotedValue -Value $Placeholder)) -ToolTip $ToolTip -ListItemText $Placeholder
        )
    }

    # Echoing the typed text back is never a useful completion and only keeps the menu from
    # collapsing onto a real match (e.g. 'tun' beside 'tunnel').
    @()
}

function Get-CodeInsidersDistinctResults {
    param([object[]]$Results)

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($result in @($Results)) {
        if ($null -eq $result) {
            continue
        }

        if ($seen.Add($result.CompletionText)) {
            $result
        }
    }
}

function Get-CodeInsidersStringValueResults {
    param(
        [string[]]$Values,
        [string]$CurrentValue,
        [string]$Placeholder,
        [string]$ToolTip,
        [switch]$SuggestWhenEmpty,
        [string]$Prefix = ''
    )

    $typedValue = Remove-CodeInsidersOuterQuotes -Value $CurrentValue
    $results = New-Object System.Collections.Generic.List[object]

    if ([string]::IsNullOrWhiteSpace($typedValue)) {
        # Real values lead so a single Tab inserts one of them; the placeholder comes last.
        if ($SuggestWhenEmpty) {
            foreach ($value in @($Values)) {
                if ([string]::IsNullOrWhiteSpace($value)) {
                    continue
                }
                [void]$results.Add((New-CodeInsidersCompletionResult -CompletionText ($Prefix + $value) -ToolTip $ToolTip -ListItemText $value))
            }
        }

        if ($Placeholder) {
            [void]$results.Add((New-CodeInsidersCompletionResult -CompletionText ($Prefix + (ConvertTo-CodeInsidersQuotedValue -Value $Placeholder)) -ToolTip $ToolTip -ListItemText $Placeholder))
        }

        return @(Get-CodeInsidersDistinctResults -Results @($results.ToArray()))
    }

    foreach ($value in @($Values)) {
        if ($null -eq $value) {
            continue
        }

        if ($value.StartsWith($typedValue, [System.StringComparison]::OrdinalIgnoreCase)) {
            [void]$results.Add((New-CodeInsidersCompletionResult -CompletionText ($Prefix + $value) -ToolTip $ToolTip -ListItemText $value))
        }
    }

    @(Get-CodeInsidersDistinctResults -Results @($results.ToArray()))
}

function Get-CodeInsidersLogLevelResults {
    param(
        [string]$CurrentValue,
        [string]$Prefix = ''
    )

    $levels = @('critical', 'error', 'warn', 'info', 'debug', 'trace', 'off')
    $value = Remove-CodeInsidersOuterQuotes -Value $CurrentValue
    if ($value -match '^(?<extension>[^:]+):(?<level>.*)$') {
        $extensionPrefix = $matches['extension']
        $levelPrefix = $matches['level']
        $results = foreach ($extensionId in @(Get-CodeInsidersExtensionIds)) {
            if ($extensionId.StartsWith($extensionPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                foreach ($level in @($levels)) {
                    if ($level.StartsWith($levelPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                        New-CodeInsidersCompletionResult -CompletionText ($Prefix + $extensionId + ':' + $level) -ToolTip 'Extension-specific log level.' -ListItemText ($extensionId + ':' + $level)
                    }
                }
            }
        }
        return @(Get-CodeInsidersDistinctResults -Results $results)
    }

    @(Get-CodeInsidersStringValueResults -Values $levels -CurrentValue $CurrentValue -Placeholder '<publisher.name:level>' -ToolTip 'Log level.' -SuggestWhenEmpty -Prefix $Prefix)
}

function Get-CodeInsidersInstallExtensionResults {
    param(
        [string]$CurrentValue,
        [string]$Prefix = ''
    )

    $value = Remove-CodeInsidersOuterQuotes -Value $CurrentValue
    if ([string]::IsNullOrWhiteSpace($value)) {
        return New-CodeInsidersLiteralValueResults -CurrentValue '' -Placeholder '<ext-id-or-path>' -ToolTip 'Extension ID or path to a VSIX.' -Prefix $Prefix
    }

    if ((Test-CodeInsidersPathLikeInput -Value $value) -or ($value -like '*.vsix*')) {
        return Get-CodeInsidersPathCompletions -InputPath $CurrentValue -FilesOnly -Prefix $Prefix
    }

    if ($value -match '^(?<extension>[^@]+)@(?<version>.*)$') {
        $extensionPrefix = $matches['extension']
        $version = $matches['version']
        $results = foreach ($extensionId in @(Get-CodeInsidersExtensionIds)) {
            if ($extensionId.StartsWith($extensionPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                New-CodeInsidersCompletionResult -CompletionText ($Prefix + $extensionId + '@' + $version) -ToolTip 'Extension ID with version suffix.' -ListItemText ($extensionId + '@' + $version)
            }
        }
        return @(Get-CodeInsidersDistinctResults -Results $results)
    }

    Get-CodeInsidersStringValueResults -Values (Get-CodeInsidersExtensionIds) -CurrentValue $CurrentValue -Placeholder '<ext-id-or-path>' -ToolTip 'Installed extension ID or VSIX path.' -Prefix $Prefix
}

function Get-CodeInsidersGotoResults {
    param(
        [string]$CurrentValue,
        [string]$Prefix = ''
    )

    $value = Remove-CodeInsidersOuterQuotes -Value $CurrentValue
    if ([string]::IsNullOrWhiteSpace($value)) {
        return Get-CodeInsidersPathCompletions -InputPath '' -FilesOnly -Prefix $Prefix
    }

    if ((Test-CodeInsidersPathLikeInput -Value $value) -and ($value -notmatch ':\d')) {
        return Get-CodeInsidersPathCompletions -InputPath $CurrentValue -FilesOnly -Prefix $Prefix
    }

    New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<file:line[:character]>' -ToolTip 'File path with optional line and character.' -Prefix $Prefix
}

function Get-CodeInsidersRootInputResults {
    param(
        [string]$CurrentValue,
        [string]$Prefix = ''
    )

    if ($CurrentValue -eq '-') {
        return @(
            New-CodeInsidersCompletionResult -CompletionText ($Prefix + '-') -ToolTip 'Read input from stdin.' -ListItemText '-'
        )
    }

    if (Test-CodeInsidersPathLikeInput -Value $CurrentValue) {
        return Get-CodeInsidersPathCompletions -InputPath $CurrentValue -Prefix $Prefix
    }

    $results = @()
    if ([string]::IsNullOrWhiteSpace($CurrentValue)) {
        $results += New-CodeInsidersCompletionResult -CompletionText ($Prefix + '-') -ToolTip 'Read input from stdin.' -ListItemText '-'
        $results += New-CodeInsidersCompletionResult -CompletionText ($Prefix + "'<path>'") -ToolTip 'Open a file or folder path.' -ListItemText '<path>'
        return $results
    }

    New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<path>' -ToolTip 'Open a file or folder path.' -Prefix $Prefix
}

function Get-CodeInsidersValueResults {
    param(
        [string]$ValueKind,
        [string]$CurrentValue,
        [pscustomobject]$State,
        [string]$Prefix = ''
    )

    switch ($ValueKind) {
        'RootInput' { return Get-CodeInsidersRootInputResults -CurrentValue $CurrentValue -Prefix $Prefix }
        'FilePath' {
            if ([string]::IsNullOrWhiteSpace($CurrentValue) -or (Test-CodeInsidersPathLikeInput -Value $CurrentValue)) {
                return Get-CodeInsidersPathCompletions -InputPath $CurrentValue -FilesOnly -Prefix $Prefix
            }
            return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<file>' -ToolTip 'File path.' -Prefix $Prefix
        }
        'DirectoryPath' {
            if ([string]::IsNullOrWhiteSpace($CurrentValue) -or (Test-CodeInsidersPathLikeInput -Value $CurrentValue)) {
                return Get-CodeInsidersPathCompletions -InputPath $CurrentValue -DirectoriesOnly -Prefix $Prefix
            }
            return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<dir>' -ToolTip 'Directory path.' -Prefix $Prefix
        }
        'GotoTarget' { return Get-CodeInsidersGotoResults -CurrentValue $CurrentValue -Prefix $Prefix }
        'Profile' { return Get-CodeInsidersProfileResults -CurrentValue $CurrentValue -Prefix $Prefix }
        'Locale' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<locale>' -ToolTip 'Locale such as en-US or zh-TW.' -Prefix $Prefix }
        'Category' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<category>' -ToolTip 'Extension category filter.' -Prefix $Prefix }
        'Json' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '{"name":"server-name","command":...}' -ToolTip 'MCP server definition JSON.' -Prefix $Prefix }
        'InstalledExtensionId' { return Get-CodeInsidersStringValueResults -Values (Get-CodeInsidersExtensionIds) -CurrentValue $CurrentValue -Placeholder '<ext-id>' -ToolTip 'Installed extension ID.' -SuggestWhenEmpty -Prefix $Prefix }
        'InstallExtensionTarget' { return Get-CodeInsidersInstallExtensionResults -CurrentValue $CurrentValue -Prefix $Prefix }
        'LogLevel' { return Get-CodeInsidersLogLevelResults -CurrentValue $CurrentValue -Prefix $Prefix }
        'AuthProvider' { return Get-CodeInsidersStringValueResults -Values @('microsoft', 'github') -CurrentValue $CurrentValue -Placeholder $null -ToolTip 'Authentication provider.' -SuggestWhenEmpty -Prefix $Prefix }
        'Sync' { return Get-CodeInsidersStringValueResults -Values @('on', 'off') -CurrentValue $CurrentValue -Placeholder $null -ToolTip 'Sync state.' -SuggestWhenEmpty -Prefix $Prefix }
        'Shell' { return Get-CodeInsidersStringValueResults -Values @('bash', 'pwsh', 'zsh', 'fish') -CurrentValue $CurrentValue -Placeholder $null -ToolTip 'Shell integration script target.' -SuggestWhenEmpty -Prefix $Prefix }
        'ChatMode' {
            $results = New-Object System.Collections.Generic.List[object]
            foreach ($result in @(Get-CodeInsidersStringValueResults -Values @('ask', 'edit', 'agent') -CurrentValue $CurrentValue -Placeholder '<custom-mode>' -ToolTip 'Chat mode identifier.' -SuggestWhenEmpty -Prefix $Prefix)) {
                [void]$results.Add($result)
            }
            return @(Get-CodeInsidersDistinctResults -Results @($results.ToArray()))
        }
        'Prompt' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<prompt>' -ToolTip 'Chat prompt text.' -Prefix $Prefix }
        'Host' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<host>' -ToolTip 'Hostname or IP address.' -Prefix $Prefix }
        'Port' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<port>' -ToolTip 'Port number.' -Prefix $Prefix }
        'Token' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<token>' -ToolTip 'Secret token value.' -Prefix $Prefix }
        'ServerBasePath' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<base-path>' -ToolTip 'Server base path.' -Prefix $Prefix }
        'CommitId' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<commit-id>' -ToolTip 'Commit SHA.' -Prefix $Prefix }
        'Number' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<number>' -ToolTip 'Numeric value.' -Prefix $Prefix }
        'Name' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<name>' -ToolTip 'Name value.' -Prefix $Prefix }
        'Address' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder 'ws://127.0.0.1:<port>?tkn=<secret>' -ToolTip 'WebSocket address of a running agent host.' -Prefix $Prefix }
        'TunnelName' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<tunnel-name>' -ToolTip 'Named dev tunnel.' -Prefix $Prefix }
        'InstanceId' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder '<instance-id>' -ToolTip 'Standalone agent host instance ID.' -Prefix $Prefix }
        'AgentSession' { return New-CodeInsidersLiteralValueResults -CurrentValue $CurrentValue -Placeholder 'copilot:/<uuid>' -ToolTip 'Session URI (e.g. copilot:/<uuid>).' -Prefix $Prefix }
        'AgentSubcommand' { return Get-CodeInsidersStringValueResults -Values @('host', 'ps', 'stop', 'kill', 'logs', 'endpoints', 'help') -CurrentValue $CurrentValue -Placeholder '<subcommand>' -ToolTip 'Agent subcommand.' -SuggestWhenEmpty -Prefix $Prefix }
        'TunnelSubcommand' { return Get-CodeInsidersStringValueResults -Values @('prune', 'kill', 'restart', 'status', 'rename', 'unregister', 'user', 'service', 'help') -CurrentValue $CurrentValue -Placeholder '<subcommand>' -ToolTip 'Tunnel subcommand.' -SuggestWhenEmpty -Prefix $Prefix }
        'TunnelUserSubcommand' { return Get-CodeInsidersStringValueResults -Values @('login', 'logout', 'show', 'help') -CurrentValue $CurrentValue -Placeholder '<subcommand>' -ToolTip 'Tunnel user subcommand.' -SuggestWhenEmpty -Prefix $Prefix }
        'TunnelServiceSubcommand' { return Get-CodeInsidersStringValueResults -Values @('install', 'uninstall', 'log', 'help') -CurrentValue $CurrentValue -Placeholder '<subcommand>' -ToolTip 'Tunnel service subcommand.' -SuggestWhenEmpty -Prefix $Prefix }
        default { return @() }
    }
}

function Write-CodeInsidersSubcommandResults {
    param(
        [string]$PathKey,
        [string]$CurrentToken
    )

    $spec = Get-CodeInsidersCommandSpec -PathKey $PathKey
    foreach ($subcommand in @($spec.Subcommands)) {
        if ([string]::IsNullOrWhiteSpace($CurrentToken) -or $subcommand.StartsWith($CurrentToken, [System.StringComparison]::OrdinalIgnoreCase)) {
            $childPath = if ([string]::IsNullOrWhiteSpace($PathKey)) { $subcommand } else { $PathKey + ' ' + $subcommand }
            $childSpec = Get-CodeInsidersCommandSpec -PathKey $childPath
            $toolTip = if ($childSpec) { $childSpec.Description } else { $subcommand }
            New-CodeInsidersCompletionResult -CompletionText $subcommand -ToolTip $toolTip -ListItemText $subcommand
        }
    }
}

function Write-CodeInsidersOptionResults {
    param(
        [string]$PathKey,
        [string]$CurrentToken
    )

    $spec = Get-CodeInsidersCommandSpec -PathKey $PathKey
    foreach ($option in @($spec.Options)) {
        if ([string]::IsNullOrWhiteSpace($CurrentToken) -or $option.Token.StartsWith($CurrentToken, [System.StringComparison]::OrdinalIgnoreCase)) {
            New-CodeInsidersCompletionResult -CompletionText $option.Token -ResultType 'ParameterName' -ToolTip $option.Description -ListItemText $option.Token
        }
    }
}

function Write-CodeInsidersOperandResults {
    param([pscustomobject]$State)

    $spec = Get-CodeInsidersCommandSpec -PathKey $State.PathKey
    if (-not $spec) {
        return @()
    }

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($subcommandResult in @(Write-CodeInsidersSubcommandResults -PathKey $State.PathKey -CurrentToken $State.CurrentToken)) {
        [void]$results.Add($subcommandResult)
    }

    if ($spec.Positionals.Count -eq 0) {
        return @(Get-CodeInsidersDistinctResults -Results @($results.ToArray()))
    }

    $positionIndex = $State.Positionals.Count
    if ($positionIndex -ge $spec.Positionals.Count) {
        $positionIndex = $spec.Positionals.Count - 1
    }

    if ($positionIndex -ge 0) {
        foreach ($valueResult in @(Get-CodeInsidersValueResults -ValueKind $spec.Positionals[$positionIndex] -CurrentValue $State.CurrentToken -State $State)) {
            [void]$results.Add($valueResult)
        }
    }

    @(Get-CodeInsidersDistinctResults -Results @($results.ToArray()))
}

function Complete-CodeInsidersNative {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $state = Get-CodeInsidersCommandState -CommandAst $CommandAst -CursorPosition $CursorPosition

    # After the end-of-options marker every remaining argument is a path: no subcommands, no
    # options and no attached option values ('-- --sync=o' is a path, not --sync's value).
    if ($state.AfterDoubleDash) {
        return @(Get-CodeInsidersPathCompletions -InputPath $state.CurrentToken)
    }

    # A quote may open only the value (--file='a b) or the whole word ('--file=a b).
    if ((ConvertFrom-CodeInsidersTypedWord -Value $state.CurrentToken) -match '^(?<option>--[A-Za-z0-9-]+)=(?<value>.*)$') {
        $inlineOptionToken = $matches['option']
        $inlineValue = $matches['value']
        $inlineOption = Find-CodeInsidersOptionSpec -PathKey $state.PathKey -Token $inlineOptionToken
        if ($inlineOption -and $inlineOption.ValueKinds.Count -eq 1) {
            if ($state.CurrentToken -match '^[''"\u2018-\u201E]') {
                $inlineValue = ConvertTo-CodeInsidersQuotedValue -Value $inlineValue -QuoteChar $state.CurrentToken.Substring(0, 1)
            }
            return Get-CodeInsidersValueResults -ValueKind $inlineOption.ValueKinds[0] -CurrentValue $inlineValue -State $state -Prefix ($inlineOptionToken + '=')
        }
    }

    if ($state.PendingValue) {
        return Get-CodeInsidersValueResults -ValueKind $state.PendingValue.Option.ValueKinds[$state.PendingValue.ValueIndex] -CurrentValue $state.CurrentToken -State $state
    }

    if ($state.CurrentToken.StartsWith('-')) {
        return @(Get-CodeInsidersDistinctResults -Results @(Write-CodeInsidersOptionResults -PathKey $state.PathKey -CurrentToken $state.CurrentToken))
    }

    $results = New-Object System.Collections.Generic.List[object]

    foreach ($operandResult in @(Write-CodeInsidersOperandResults -State $state)) {
        [void]$results.Add($operandResult)
    }

    if ([string]::IsNullOrWhiteSpace($state.CurrentToken)) {
        foreach ($optionResult in @(Write-CodeInsidersOptionResults -PathKey $state.PathKey -CurrentToken '')) {
            [void]$results.Add($optionResult)
        }
    }

    @(Get-CodeInsidersDistinctResults -Results @($results.ToArray()))
}

function Get-CodeInsidersUncEchoResult {
    # PowerShell's own file completion runs on any word no slot answers, and on a UNC word it
    # would contact the host. Such a word (bare, quoted, provider-qualified or after '--opt=') is
    # echoed exactly as typed instead.
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    foreach ($element in @($CommandAst.CommandElements | Select-Object -Skip 1)) {
        $extent = $element.Extent
        if ($extent.StartOffset -lt $CursorPosition -and $CursorPosition -le $extent.EndOffset) {
            if ($extent.Text -match '^(?:--?[^=]+=)?[''"\u2018-\u201E]?(?:(?:Microsoft\.PowerShell\.Core\\)?FileSystem::)?[\\/]{2}') {
                New-CodeInsidersCompletionResult -CompletionText $extent.Text -ToolTip $extent.Text -ListItemText $extent.Text
            }

            return
        }
    }
}

Register-ArgumentCompleter -Native -CommandName @('code-insiders', 'code-insiders.cmd') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $results = @(Complete-CodeInsidersNative -CommandAst $commandAst -CursorPosition $cursorPosition)
    if ($results.Count -gt 0) {
        return $results
    }

    Get-CodeInsidersUncEchoResult -CommandAst $commandAst -CursorPosition $cursorPosition
}
