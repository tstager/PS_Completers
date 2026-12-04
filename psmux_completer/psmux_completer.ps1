Set-StrictMode -Version 2.0

if (-not (Get-Variable -Name PsmuxExecutableCache -Scope Script -ErrorAction Ignore)) {
    $script:PsmuxExecutableCache = @{ Key = $null; Entries = @() }
}

function New-PsmuxCompletionResult {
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

function New-PsmuxOptionSpec {
    param(
        [string[]]$Tokens,
        [string]$Description,
        [string]$ValueKind
    )

    [pscustomobject]@{
        Tokens      = @($Tokens)
        Description = $Description
        ValueKind   = $ValueKind
    }
}

function New-PsmuxCommandSpec {
    param(
        [string]$Path,
        [string]$Description,
        [string[]]$Subcommands,
        [object[]]$Options,
        [string[]]$Positionals
    )

    [pscustomobject]@{
        Path        = $Path
        Description = $Description
        Subcommands = @($Subcommands)
        Options     = @($Options)
        Positionals = @($Positionals)
    }
}

function Get-PsmuxAliasMap {
    @{
        'new'            = 'new-session'
        'new-session'    = 'new-session'
        'a'              = 'attach-session'
        'at'             = 'attach-session'
        'attach'         = 'attach-session'
        'attach-session' = 'attach-session'
        'ls'             = 'list-sessions'
        'list-sessions'  = 'list-sessions'
        'has'            = 'has-session'
        'has-session'    = 'has-session'
        'kill-ses'       = 'kill-session'
        'kill-session'   = 'kill-session'
        'kill-server'    = 'kill-server'
        'detach'         = 'detach-client'
        'detach-client'  = 'detach-client'
        'rename'         = 'rename-session'
        'rename-session' = 'rename-session'
        'switchc'        = 'switch-client'
        'switch-client'  = 'switch-client'
        'lsc'            = 'list-clients'
        'list-clients'   = 'list-clients'
        'info'           = 'server-info'
        'server-info'    = 'server-info'
        'neww'           = 'new-window'
        'new-window'     = 'new-window'
        'killw'          = 'kill-window'
        'kill-window'    = 'kill-window'
        'renamew'        = 'rename-window'
        'rename-window'  = 'rename-window'
        'selectw'        = 'select-window'
        'select-window'  = 'select-window'
        'next'           = 'next-window'
        'next-window'    = 'next-window'
        'prev'           = 'previous-window'
        'previous-window'= 'previous-window'
        'last'           = 'last-window'
        'last-window'    = 'last-window'
        'movew'          = 'move-window'
        'move-window'    = 'move-window'
        'swapw'          = 'swap-window'
        'swap-window'    = 'swap-window'
        'findw'          = 'find-window'
        'find-window'    = 'find-window'
        'linkw'          = 'link-window'
        'link-window'    = 'link-window'
        'unlinkw'        = 'unlink-window'
        'unlink-window'  = 'unlink-window'
        'lsw'            = 'list-windows'
        'list-windows'   = 'list-windows'
        'splitw'         = 'split-window'
        'split-window'   = 'split-window'
        'killp'          = 'kill-pane'
        'kill-pane'      = 'kill-pane'
        'selectp'        = 'select-pane'
        'select-pane'    = 'select-pane'
        'resizep'        = 'resize-pane'
        'resize-pane'    = 'resize-pane'
        'swapp'          = 'swap-pane'
        'swap-pane'      = 'swap-pane'
        'joinp'          = 'join-pane'
        'join-pane'      = 'join-pane'
        'breakp'         = 'break-pane'
        'break-pane'     = 'break-pane'
        'rotatew'        = 'rotate-window'
        'rotate-window'  = 'rotate-window'
        'displayp'       = 'display-panes'
        'display-panes'  = 'display-panes'
        'zoom-pane'      = 'zoom-pane'
        'respawnp'       = 'respawn-pane'
        'respawn-pane'   = 'respawn-pane'
        'pipep'          = 'pipe-pane'
        'pipe-pane'      = 'pipe-pane'
        'lsp'            = 'list-panes'
        'list-panes'     = 'list-panes'
        'capturep'       = 'capture-pane'
        'capture-pane'   = 'capture-pane'
        'copy-mode'      = 'copy-mode'
        'setb'           = 'set-buffer'
        'set-buffer'     = 'set-buffer'
        'pasteb'         = 'paste-buffer'
        'paste-buffer'   = 'paste-buffer'
        'lsb'            = 'list-buffers'
        'list-buffers'   = 'list-buffers'
        'showb'          = 'show-buffer'
        'show-buffer'    = 'show-buffer'
        'deleteb'        = 'delete-buffer'
        'delete-buffer'  = 'delete-buffer'
        'chooseb'        = 'choose-buffer'
        'choose-buffer'  = 'choose-buffer'
        'saveb'          = 'save-buffer'
        'save-buffer'    = 'save-buffer'
        'loadb'          = 'load-buffer'
        'load-buffer'    = 'load-buffer'
        'clearhist'      = 'clear-history'
        'clear-history'  = 'clear-history'
        'bind'           = 'bind-key'
        'bind-key'       = 'bind-key'
        'unbind'         = 'unbind-key'
        'unbind-key'     = 'unbind-key'
        'lsk'            = 'list-keys'
        'list-keys'      = 'list-keys'
        'send'           = 'send-keys'
        'send-keys'      = 'send-keys'
        'set'            = 'set-option'
        'set-option'     = 'set-option'
        'show'           = 'show-options'
        'show-options'   = 'show-options'
        'showw'          = 'show-window-options'
        'show-window-options' = 'show-window-options'
        'source'         = 'source-file'
        'source-file'    = 'source-file'
        'setenv'         = 'set-environment'
        'set-environment'= 'set-environment'
        'showenv'        = 'show-environment'
        'show-environment' = 'show-environment'
        'set-hook'       = 'set-hook'
        'show-hooks'     = 'show-hooks'
        'lscm'           = 'list-commands'
        'list-commands'  = 'list-commands'
        'selectl'        = 'select-layout'
        'select-layout'  = 'select-layout'
        'next-layout'    = 'next-layout'
        'previous-layout'= 'previous-layout'
        'display'        = 'display-message'
        'display-message'= 'display-message'
        'menu'           = 'display-menu'
        'display-menu'   = 'display-menu'
        'popup'          = 'display-popup'
        'display-popup'  = 'display-popup'
        'confirm'        = 'confirm-before'
        'confirm-before' = 'confirm-before'
        'clock-mode'     = 'clock-mode'
        'run'            = 'run-shell'
        'run-shell'      = 'run-shell'
        'if'             = 'if-shell'
        'if-shell'       = 'if-shell'
        'wait'           = 'wait-for'
        'wait-for'       = 'wait-for'
        'help'           = 'help'
        'version'        = 'version'
    }
}

function Get-PsmuxRootSubcommands {
    [string[]](Get-PsmuxAliasMap).Keys | Sort-Object -Unique
}

function Get-PsmuxOptionNames {
    @(
        'prefix', 'base-index', 'pane-base-index', 'escape-time', 'repeat-time', 'history-limit',
        'display-time', 'display-panes-time', 'status-interval', 'mouse', 'status', 'status-position',
        'focus-events', 'mode-keys', 'renumber-windows', 'automatic-rename', 'monitor-activity',
        'monitor-silence', 'synchronize-panes', 'remain-on-exit', 'aggressive-resize', 'set-titles',
        'set-titles-string', 'default-shell', 'default-command', 'word-separators',
        'prediction-dimming', 'cursor-style', 'cursor-blink', 'bell-action', 'visual-bell',
        'status-left', 'status-right', 'status-style', 'status-bg', 'status-fg', 'status-left-style',
        'status-right-style', 'status-justify', 'message-style', 'message-command-style',
        'mode-style', 'pane-border-style', 'pane-active-border-style', 'pane-border-hover-style',
        'window-status-format', 'window-status-current-format', 'window-status-separator',
        'window-status-style', 'window-status-current-style', 'window-status-activity-style',
        'window-status-bell-style', 'window-status-last-style'
    )
}

function Get-PsmuxLayoutSuggestions {
    @('even-horizontal', 'even-vertical', 'main-horizontal', 'main-vertical', 'tiled')
}

function Get-PsmuxEnvVarSuggestions {
    @('PSMUX_SESSION_NAME', 'PSMUX_DEFAULT_SESSION', 'PSMUX_CURSOR_STYLE', 'PSMUX_CURSOR_BLINK', 'PSMUX_DIM_PREDICTIONS', 'TMUX', 'TMUX_PANE')
}

function Get-PsmuxKeySuggestions {
    @(
        'Enter', 'Escape', 'Tab', 'Space', 'Up', 'Down', 'Left', 'Right', 'Home', 'End', 'PgUp', 'PgDn', 'BSpace', 'Delete', 'Insert',
        'C-a', 'C-b', 'C-c', 'C-d', 'C-l', 'C-z', 'M-1', 'M-2', 'M-3', 'M-4', 'M-5',
        'F1', 'F2', 'F3', 'F4', 'F5', 'F6', 'F7', 'F8', 'F9', 'F10', 'F11', 'F12'
    )
}

function Get-PsmuxFormatSuggestionList {
    @(
        '#S', '#W', '#I', '#F', '#P', '#T', '#D', '#H', '#h',
        '#{?window_active,yes,no}', '#{==:#I,1}', '#{!=:#W,bash}', '#{s/old/new/:variable}', '#{=20:variable}',
        '#{b:pane_current_path}', '#{d:pane_current_path}', '#{l:text}', '<message>'
    )
}

function Get-PsmuxColourSuggestionList {
    @('default', 'black', 'red', 'green', 'yellow', 'blue', 'magenta', 'cyan', 'white') +
        @(0..255 | ForEach-Object { "colour$_" }) + @('#RRGGBB')
}

function Get-PsmuxStyleCompletion {
    param([string]$CurrentWord)

    # Style grammar from help: "fg=colour,bg=colour,bold,dim,underscore,italics,reverse"; complete the last comma segment.
    $quoted = -not [string]::IsNullOrEmpty($CurrentWord) -and $CurrentWord.StartsWith('"')
    $typed = Remove-PsmuxOuterQuotes -Value $CurrentWord
    $commaIndex = $typed.LastIndexOf(',')
    $prefix = if ($commaIndex -ge 0) { $typed.Substring(0, $commaIndex + 1) } else { '' }
    $segment = if ($commaIndex -ge 0) { $typed.Substring($commaIndex + 1) } else { $typed }

    $candidates = if ($segment -match '^(fg=|bg=)') {
        $colourPrefix = $matches[1]
        @(Get-PsmuxColourSuggestionList | ForEach-Object { $colourPrefix + $_ })
    } else {
        @('fg=', 'bg=', 'bold', 'dim', 'underscore', 'italics', 'reverse') + @(Get-PsmuxColourSuggestionList)
    }

    foreach ($candidate in $candidates) {
        if ($candidate -like ([System.Management.Automation.WildcardPattern]::Escape($segment) + '*')) {
            $text = $prefix + $candidate
            # A '#' that starts the word or follows a comma (#RRGGBB, bold,#RRGGBB) starts a PowerShell
            # comment, so such a value is inserted quoted.
            if ($quoted) { $text = '"' + $text + '"' } elseif ($text -match '(^|,)#') { $text = "'" + $text + "'" }
            New-PsmuxCompletionResult -CompletionText $text -ListItemText $candidate -ToolTip 'Style: fg=colour,bg=colour,bold,dim,underscore,italics,reverse.'
        }
    }
}

function Get-PsmuxHookSuggestions {
    @('session-created', 'session-closed', 'window-linked', 'window-renamed', 'pane-died')
}

function Get-PsmuxTargetSuggestions {
    $suggestions = @(':1', ':2.1', '%1', '%2', '@1', '@2', 'default', 'work')
    $suggestions + (Get-PsmuxSessionSuggestions)
}

function Get-PsmuxSessionSuggestions {
    # Only a native application qualifies: a psmux.ps1, function or alias of that name never runs on Tab.
    $command = Get-Command -Name psmux.exe, psmux -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    if (-not $command) {
        return @()
    }

    try {
        @(
            $null | & $command.Source ls 2>$null | ForEach-Object { $_ -replace '\e\[[0-9;?]*[ -/]*[@-~]', '' } |
                ForEach-Object {
                    if ($_ -match '^\s*([A-Za-z0-9_.-]+)') { $matches[1] }
                } |
                Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                Sort-Object -Unique
        )
    } catch {
        @()
    }
}

function Get-PsmuxCommandSpecs {
    @(
        New-PsmuxCommandSpec -Path '' -Description 'psmux root command.' -Subcommands (Get-PsmuxRootSubcommands) -Options @(
            New-PsmuxOptionSpec -Tokens @('-f') -Description 'Use a configuration file.' -ValueKind 'Path'
            New-PsmuxOptionSpec -Tokens @('-L') -Description 'Server socket name.' -ValueKind 'Name'
            New-PsmuxOptionSpec -Tokens @('-S') -Description 'Server socket path.' -ValueKind 'Path'
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target session, window, or pane.' -ValueKind 'Target'
            New-PsmuxOptionSpec -Tokens @('-h', '--help') -Description 'Show help.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-V', '--version') -Description 'Show version.' -ValueKind $null
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'new-session' -Description 'Create a new session.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-s') -Description 'Session name.' -ValueKind 'SessionName'
            New-PsmuxOptionSpec -Tokens @('-d') -Description 'Start detached.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-n') -Description 'Initial window name.' -ValueKind 'WindowName'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'attach-session' -Description 'Attach to a session.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target session name.' -ValueKind 'SessionTarget'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'has-session' -Description 'Check if a session exists.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target session name.' -ValueKind 'SessionTarget'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'kill-session' -Description 'Kill a session.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target session name.' -ValueKind 'SessionTarget'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'kill-server' -Description 'Kill all sessions and the server.' -Subcommands @() -Options @() -Positionals @()
        New-PsmuxCommandSpec -Path 'detach-client' -Description 'Detach attached client(s); session keeps running.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target a specific client (tty path or %id).' -ValueKind 'ClientTarget'
            New-PsmuxOptionSpec -Tokens @('-s') -Description 'Detach all clients of a specific session.' -ValueKind 'SessionTarget'
            New-PsmuxOptionSpec -Tokens @('-a') -Description 'Detach all other clients (or all from CLI).' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-P') -Description 'Also kill the parent shell on detach.' -ValueKind $null
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'bind-key' -Description 'Bind a key to a command.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-T') -Description 'Key table to bind in.' -ValueKind 'KeyTable'
        ) -Positionals @('Keys', 'CommandTail')
        New-PsmuxCommandSpec -Path 'rename-session' -Description 'Rename the current session.' -Subcommands @() -Options @() -Positionals @('SessionName')
        New-PsmuxCommandSpec -Path 'switch-client' -Description 'Switch to another session.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target session name.' -ValueKind 'SessionTarget'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'new-window' -Description 'Create a new window.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-n') -Description 'Window name.' -ValueKind 'WindowName'
            New-PsmuxOptionSpec -Tokens @('-d') -Description 'Create detached.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-c') -Description 'Start directory.' -ValueKind 'Path'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'rename-window' -Description 'Rename the current window.' -Subcommands @() -Options @() -Positionals @('WindowName')
        New-PsmuxCommandSpec -Path 'select-window' -Description 'Select a window by index.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target window index.' -ValueKind 'Index'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'find-window' -Description 'Find a window by name.' -Subcommands @() -Options @() -Positionals @('Query')
        New-PsmuxCommandSpec -Path 'list-windows' -Description 'List windows in a session.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target session/window.' -ValueKind 'Target'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'split-window' -Description 'Split the current pane.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-h') -Description 'Split horizontally.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-v') -Description 'Split vertically.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-p') -Description 'Pane size percentage.' -ValueKind 'Percent'
            New-PsmuxOptionSpec -Tokens @('-c') -Description 'Start directory.' -ValueKind 'Path'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'select-pane' -Description 'Select a pane.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-U', '-D', '-L', '-R') -Description 'Pane direction.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target pane.' -ValueKind 'PaneTarget'
            New-PsmuxOptionSpec -Tokens @('-m') -Description 'Mark pane.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-M') -Description 'Unmark pane.' -ValueKind $null
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'resize-pane' -Description 'Resize a pane.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-U', '-D', '-L', '-R') -Description 'Resize direction.' -ValueKind 'Count'
            New-PsmuxOptionSpec -Tokens @('-Z') -Description 'Toggle zoom.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-x') -Description 'Absolute column width.' -ValueKind 'Cols'
            New-PsmuxOptionSpec -Tokens @('-y') -Description 'Absolute row height.' -ValueKind 'Rows'
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'swap-pane' -Description 'Swap panes.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-U', '-D') -Description 'Swap direction.' -ValueKind $null
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'pipe-pane' -Description 'Pipe pane output to a command.' -Subcommands @() -Options @() -Positionals @('CommandTail')
        New-PsmuxCommandSpec -Path 'capture-pane' -Description 'Capture pane content.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-p') -Description 'Print to stdout.' -ValueKind $null
        ) -Positionals @()
        New-PsmuxCommandSpec -Path 'send-keys' -Description 'Send keys to a pane.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-l') -Description 'Send literally.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-p') -Description 'Paste text.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-t') -Description 'Target pane.' -ValueKind 'Target'
        ) -Positionals @('Keys')
        New-PsmuxCommandSpec -Path 'set-option' -Description 'Set a session/window option.' -Subcommands @() -Options @(
            New-PsmuxOptionSpec -Tokens @('-g') -Description 'Set globally.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-u') -Description 'Unset/reset to default.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-a') -Description 'Append to current value.' -ValueKind $null
            New-PsmuxOptionSpec -Tokens @('-q') -Description 'Quiet on unknown option.' -ValueKind $null
        ) -Positionals @('OptionName', 'OptionValue')
        New-PsmuxCommandSpec -Path 'source-file' -Description 'Execute commands from a config file.' -Subcommands @() -Options @() -Positionals @('Path')
        New-PsmuxCommandSpec -Path 'set-environment' -Description 'Set an environment variable.' -Subcommands @() -Options @() -Positionals @('EnvName', 'EnvValue')
        New-PsmuxCommandSpec -Path 'set-hook' -Description 'Set a hook command for an event.' -Subcommands @() -Options @() -Positionals @('HookName', 'CommandTail')
        New-PsmuxCommandSpec -Path 'select-layout' -Description 'Apply a layout preset.' -Subcommands @() -Options @() -Positionals @('Layout')
        New-PsmuxCommandSpec -Path 'display-message' -Description 'Display a message or format variable.' -Subcommands @() -Options @() -Positionals @('FormatOrMessage')
        New-PsmuxCommandSpec -Path 'run-shell' -Description 'Run a shell command.' -Subcommands @() -Options @() -Positionals @('CommandTail')
        New-PsmuxCommandSpec -Path 'if-shell' -Description 'Conditional command execution.' -Subcommands @() -Options @() -Positionals @('CommandTail')
        New-PsmuxCommandSpec -Path 'wait-for' -Description 'Wait for or signal a channel.' -Subcommands @() -Options @() -Positionals @('ChannelName')
        New-PsmuxCommandSpec -Path 'help' -Description 'Show help for a command.' -Subcommands @() -Options @() -Positionals @('HelpTopic')
    )
}

function Get-PsmuxCommandSpecByPath {
    param([string]$Path)

    foreach ($spec in Get-PsmuxCommandSpecs) {
        if ($spec.Path -eq $Path) {
            return $spec
        }
    }

    $null
}

function Remove-PsmuxOuterQuotes {
    param([string]$Value)

    if ($null -eq $Value) {
        return ''
    }

    $Value.Trim([char[]]@([char]34, [char]39))
}

function ConvertFrom-PsmuxTypedWord {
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

function ConvertTo-PsmuxQuotedValue {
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

function Get-PsmuxLiteralCompletions {
    # Static or discovered values matched by the typed value (an open quote is decoded) and
    # inserted as one literal argument in the typed quote; the menu shows the raw value.
    param(
        [string[]]$Values,
        [string]$CurrentWord,
        [string]$ToolTip
    )

    $quoteChar = if ($CurrentWord -match "^['`"$([char]0x2018)-$([char]0x201E)]") { $CurrentWord.Substring(0, 1) } else { '' }
    $prefix = ConvertFrom-PsmuxTypedWord -Value $CurrentWord
    foreach ($value in $Values) {
        if ($value.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) {
            New-PsmuxCompletionResult -CompletionText (ConvertTo-PsmuxQuotedValue -Value $value -QuoteChar $quoteChar) -ListItemText $value -ToolTip $ToolTip
        }
    }
}

function Test-PsmuxLocalPath {
    # True only when a path resolves, without touching it, to a local FileSystem location:
    # UNC in either spelling, a drive whose root is a share, a network drive letter and
    # non-filesystem providers are all nonlocal.
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        $Path = '.'
    }

    if ($Path -match '^[\\/]{2}') {
        return $false
    }

    try {
        $provider = $null
        $drive = $null
        $resolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$provider, [ref]$drive)
    } catch {
        return $false
    }

    if ($provider.Name -ne 'FileSystem' -or $resolved -notmatch '^[A-Za-z]:') {
        return $false
    }

    [System.IO.DriveInfo]::new($resolved.Substring(0, 1)).DriveType -ne [System.IO.DriveType]::Network
}

function Test-PsmuxNonlocalWord {
    # True when a typed word names a path outside the local filesystem: UNC in either spelling,
    # or a folder on a mapped network drive or another provider. Nothing is touched.
    param([string]$Word)

    $value = ConvertFrom-PsmuxTypedWord -Value $Word
    if ($value -match '^[\\/]{2}') {
        return $true
    }

    $separatorIndex = $value.LastIndexOfAny([char[]]@('\', '/'))
    $separatorIndex -ge 0 -and -not (Test-PsmuxLocalPath -Path $value.Substring(0, $separatorIndex + 1))
}

function Get-PsmuxPathCompletions {
    param(
        [string]$InputPath,
        [string]$SpanText
    )

    $typedValue = ConvertFrom-PsmuxTypedWord -Value $InputPath
    $quoteChar = if ($InputPath -match '^[''"\u2018-\u201E]') { $InputPath.Substring(0, 1) } else { '' }

    # The typed directory part (.\, ./, sub/ ...) is kept verbatim so no typed text is lost.
    $separatorIndex = $typedValue.LastIndexOfAny([char[]]@('\', '/'))
    $prefix = $typedValue.Substring(0, $separatorIndex + 1)
    $leaf = $typedValue.Substring($separatorIndex + 1)
    $parent = if ($prefix) { $prefix } else { '.' }

    # Only local directories are enumerated. The UNC test reads the whole element, so a cursor
    # inside '\\host' or before it counts too. PowerShell replaces the whole element, so echoing it
    # changes nothing; with no typed text left of the cursor it inserts instead, so the result is
    # null, which PowerShell reads as "no completions" and does not fall back to listing files.
    if ($typedValue -match '^[\\/]{2}' -or (ConvertFrom-PsmuxTypedWord -Value $SpanText) -match '^[\\/]{2}' -or -not (Test-PsmuxLocalPath -Path $parent)) {
        if ([string]::IsNullOrEmpty($InputPath)) {
            return $null
        }

        return @(New-PsmuxCompletionResult -CompletionText $SpanText -ToolTip 'Only local paths are completed.')
    }

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($item in @(Get-ChildItem -LiteralPath $parent -ErrorAction Ignore | Where-Object { $_.Name -like ([System.Management.Automation.WildcardPattern]::Escape($leaf) + '*') } | Sort-Object -Property Name)) {
        $pathText = $prefix + $item.Name
        # A bare word starting with a dash is parsed as a parameter; anchor it to the current directory.
        if (-not $prefix -and $pathText -match '^[-\u2013-\u2015]') {
            $pathText = '.' + [System.IO.Path]::DirectorySeparatorChar + $pathText
        }
        if ($item.PSIsContainer -and -not $pathText.EndsWith('\')) {
            $pathText += '\'
        }
        [void]$results.Add((New-PsmuxCompletionResult -CompletionText (ConvertTo-PsmuxQuotedValue -Value $pathText -QuoteChar $quoteChar) -ListItemText $pathText -ToolTip $item.FullName))
    }

    if ($results.Count -eq 0) {
        foreach ($item in @(Get-PsmuxLiteralCompletions -Values @('<path>') -CurrentWord $InputPath -ToolTip 'Filesystem path.')) {
            [void]$results.Add($item)
        }
    }

    @($results.ToArray())
}

function Get-PsmuxTokenText {
    param([System.Management.Automation.Language.Ast]$Element)

    if ($Element -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        return $Element.Value
    }

    if ($Element -is [System.Management.Automation.Language.CommandParameterAst]) {
        return $Element.Extent.Text
    }

    $Element.Extent.Text
}

function Get-PsmuxArgumentTokens {
    param(
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    $tokens = @()
    foreach ($element in $CommandAst.CommandElements | Select-Object -Skip 1) {
        if ($element.Extent.EndOffset -lt $CursorPosition) {
            $tokens += Get-PsmuxTokenText -Element $element
        }
    }

    $tokens
}

function Get-PsmuxActiveContext {
    param([string[]]$TokensBeforeCurrent)

    $aliasMap = Get-PsmuxAliasMap
    $rootSpec = Get-PsmuxCommandSpecByPath -Path ''
    $activePath = ''
    $activeSpec = $rootSpec
    $positionals = New-Object System.Collections.Generic.List[string]
    $expectedValue = $null
    $afterDoubleDash = $false

    foreach ($token in @($TokensBeforeCurrent)) {
        if ($null -ne $expectedValue) {
            # The value consumed by an option is not an operand.
            $expectedValue = $null
            continue
        }

        # Ordinal matching keeps case-distinct switches such as -s (session name) and -S (socket path) apart.
        $matchedOption = $null
        foreach ($option in $activeSpec.Options + $rootSpec.Options) {
            foreach ($optionToken in $option.Tokens) {
                if ([string]::Equals($optionToken, $token, [System.StringComparison]::Ordinal)) {
                    $matchedOption = $option
                    break
                }
            }
            if ($matchedOption) { break }
        }

        if ($matchedOption) {
            if ($matchedOption.ValueKind) {
                $expectedValue = $matchedOption
            }
            continue
        }

        if ($token -eq '--') {
            # Documented pass-through: everything after '--' is the command to run.
            $afterDoubleDash = $true
            break
        }

        if ([string]::IsNullOrWhiteSpace($activePath) -and ($activeSpec.Subcommands -contains $token -or $aliasMap.ContainsKey($token))) {
            $canonical = if ($aliasMap.ContainsKey($token)) { $aliasMap[$token] } else { $token }
            $activePath = $canonical
            $activeSpec = Get-PsmuxCommandSpecByPath -Path $canonical
            if (-not $activeSpec) {
                # A documented command without its own spec still consumes the command slot; only root switches remain.
                $activeSpec = New-PsmuxCommandSpec -Path $canonical -Description 'psmux command.' -Subcommands @() -Options @() -Positionals @()
            }
            $positionals.Clear()
            continue
        }

        $positionals.Add($token)
    }

    [pscustomobject]@{
        RootSpec        = $rootSpec
        ActivePath      = $activePath
        ActiveSpec      = $activeSpec
        Positionals     = @($positionals.ToArray())
        Expected        = $expectedValue
        AfterDoubleDash = $afterDoubleDash
    }
}

function Get-PsmuxOptionValueCompletions {
    param(
        [string]$ValueKind,
        [string]$CurrentWord,
        [string]$SpanText,
        [string[]]$Positionals
    )

    switch ($ValueKind) {
        'Path'          { return @(Get-PsmuxPathCompletions -InputPath $CurrentWord -SpanText $SpanText) }
        'SessionName' {
            # <session-name> and the @1 window ids are inserted quoted: a bare '<' is redirection
            # and a bare '@1' splats $1.
            $names = @(Get-PsmuxSessionSuggestions) + @('<session-name>')
            return @(Get-PsmuxLiteralCompletions -Values ($names | Sort-Object -Unique) -CurrentWord $CurrentWord -ToolTip 'Session name.')
        }
        'SessionTarget' {
            $names = @(Get-PsmuxSessionSuggestions) + @('<session-name>')
            return @(Get-PsmuxLiteralCompletions -Values ($names | Sort-Object -Unique) -CurrentWord $CurrentWord -ToolTip 'Target session.')
        }
        'ClientTarget'  { return @(Get-PsmuxLiteralCompletions -Values @('<client>') -CurrentWord $CurrentWord -ToolTip 'Client tty path or %id.') }
        'KeyTable'      { return @('prefix', 'root', 'copy-mode', 'copy-mode-vi') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Key table.' } }
        'WindowName'    { return @(Get-PsmuxLiteralCompletions -Values @('<window-name>') -CurrentWord $CurrentWord -ToolTip 'Window name.') }
        'PaneTarget'    { return @('%1', '%2', ':1.0', ':2.1') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Target pane.' } }
        'Target'        { return @(Get-PsmuxLiteralCompletions -Values (Get-PsmuxTargetSuggestions | Sort-Object -Unique) -CurrentWord $CurrentWord -ToolTip 'Session/window/pane target.') }
        'Index'         { return @('0','1','2','3','4','5','6','7','8','9') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Window index.' } }
        'Percent'       { return @('25','33','50','66','75') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Percentage.' } }
        'Count'         { return @('1','2','5','10') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Resize count.' } }
        'Cols'          { return @('80','100','120') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Column count.' } }
        'Rows'          { return @('24','30','40') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Row count.' } }
        'Name'          { return @('default', 'main', 'dev') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Name value.' } }
    }

    @()
}

function Get-PsmuxPathExecutable {
    # One PATH scan per distinct PATH/PATHEXT, first match per file name wins (the one that would run).
    $key = "$env:PATH|$env:PATHEXT"
    if ($script:PsmuxExecutableCache.Key -ceq $key) {
        return $script:PsmuxExecutableCache.Entries
    }

    $extensions = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($extension in @("$env:PATHEXT" -split ';') + '.ps1') {
        if ($extension) { [void]$extensions.Add($extension) }
    }

    $enumeration = [System.IO.EnumerationOptions]::new()
    $enumeration.IgnoreInaccessible = $true
    $seen = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($directory in @("$env:PATH" -split [System.IO.Path]::PathSeparator)) {
        # Network-backed entries are skipped before any existence check.
        if (-not $directory -or -not [System.IO.Path]::IsPathFullyQualified($directory) -or -not (Test-PsmuxLocalPath -Path $directory) -or -not [System.IO.Directory]::Exists($directory)) {
            continue
        }

        foreach ($file in [System.IO.Directory]::EnumerateFiles($directory, '*', $enumeration)) {
            $fileName = [System.IO.Path]::GetFileName($file)
            if ($extensions.Contains([System.IO.Path]::GetExtension($fileName)) -and -not $seen.ContainsKey($fileName)) {
                $seen[$fileName] = $file
            }
        }
    }

    $names = [string[]]@($seen.Keys)
    [System.Array]::Sort($names, [System.StringComparer]::CurrentCultureIgnoreCase)
    $entries = @(foreach ($name in $names) { [pscustomobject]@{ Name = $name; Source = $seen[$name] } })
    $script:PsmuxExecutableCache = @{ Key = $key; Entries = $entries }
    $entries
}

function Get-PsmuxCommandTailCompletion {
    param([string]$CurrentWord)

    $suggestions = New-Object System.Collections.Generic.List[object]
    foreach ($item in @(Get-PsmuxLiteralCompletions -Values @('pwsh', 'powershell', 'cmd', 'python', 'git') -CurrentWord $CurrentWord -ToolTip 'Executable name.')) {
        [void]$suggestions.Add($item)
    }

    # An empty word offers only the curated shells; scanning PATH for every executable is too slow for Tab.
    if ($CurrentWord) {
        $matched = 0
        foreach ($command in @(Get-PsmuxPathExecutable)) {
            if ($matched -ge 20) { break }
            foreach ($item in @(Get-PsmuxLiteralCompletions -Values @($command.Name) -CurrentWord $CurrentWord -ToolTip $command.Source)) {
                [void]$suggestions.Add($item)
                $matched++
            }
        }
    }

    if ($suggestions.Count -eq 0) {
        foreach ($item in @(Get-PsmuxLiteralCompletions -Values @('<command>') -CurrentWord $CurrentWord -ToolTip 'Shell command or executable.')) {
            [void]$suggestions.Add($item)
        }
    }

    @($suggestions.ToArray())
}

function Get-PsmuxPositionalCompletions {
    param(
        [string]$ActivePath,
        [string[]]$Positionals,
        [string]$CurrentWord,
        [string]$SpanText
    )

    $spec = Get-PsmuxCommandSpecByPath -Path $ActivePath
    if (-not $spec) {
        return @()
    }

    $positionIndex = $Positionals.Count
    if ($positionIndex -ge $spec.Positionals.Count) {
        return @()
    }

    $kind = $spec.Positionals[$positionIndex]
    switch ($kind) {
        'SessionName'   { return Get-PsmuxOptionValueCompletions -ValueKind 'SessionName' -CurrentWord $CurrentWord -Positionals $Positionals }
        'WindowName'    { return @(Get-PsmuxLiteralCompletions -Values @('<window-name>') -CurrentWord $CurrentWord -ToolTip 'Window name.') }
        'Path'          { return @(Get-PsmuxPathCompletions -InputPath $CurrentWord -SpanText $SpanText) }
        'Layout'       { return Get-PsmuxLayoutSuggestions | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Layout preset.' } }
        'EnvName'       { return Get-PsmuxEnvVarSuggestions | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Environment variable.' } }
        'EnvValue'      { return @(Get-PsmuxLiteralCompletions -Values @('<value>') -CurrentWord $CurrentWord -ToolTip 'Environment variable value.') }
        'Keys'          { return Get-PsmuxKeySuggestions | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Key name.' } }
        'HookName'      { return Get-PsmuxHookSuggestions | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Hook event.' } }
        'ChannelName'   { return @('build', 'deploy', 'sync') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Wait/signal channel.' } }
        'Query'         { return @(Get-PsmuxLiteralCompletions -Values @('<query>') -CurrentWord $CurrentWord -ToolTip 'Search string.') }
        'HelpTopic'     { return Get-PsmuxRootSubcommands | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'psmux command topic.' } }
        'FormatOrMessage' { return @(Get-PsmuxLiteralCompletions -Values @(Get-PsmuxFormatSuggestionList) -CurrentWord $CurrentWord -ToolTip 'Message or format expression.') }
        'CommandTail'   { return @(Get-PsmuxCommandTailCompletion -CurrentWord $CurrentWord) }
        'OptionName' {
            return Get-PsmuxOptionNames | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object {
                New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'psmux option name.'
            }
        }
        'OptionValue' {
            $optionName = if ($Positionals.Count -gt 0) { $Positionals[0] } else { '' }
            if ($optionName -like '*-style' -or $optionName -in @('status-bg', 'status-fg')) {
                return @(Get-PsmuxStyleCompletion -CurrentWord $CurrentWord)
            }

            $boolOptions = @('mouse','status','focus-events','renumber-windows','automatic-rename','monitor-activity','synchronize-panes','remain-on-exit','aggressive-resize','set-titles','visual-bell','cursor-blink','prediction-dimming')
            if ($boolOptions -contains $optionName) {
                return @('on','off','true','false') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object {
                    New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Boolean option value.'
                }
            }

            switch ($optionName) {
                'mode-keys'      { return @('vi','emacs') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Key mode.' } }
                'status-position'{ return @('top','bottom') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Status bar position.' } }
                'default-shell'  { return @('pwsh','powershell','cmd','nu','bash') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Default shell.' } }
                'default-command'{ return @(Get-PsmuxLiteralCompletions -Values @('pwsh','cmd /K','python') -CurrentWord $CurrentWord -ToolTip 'Default command.') }
                'cursor-style'   { return @('block','underline','bar') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Cursor style.' } }
                'bell-action'    { return @('any','none','current','other') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Bell handling mode.' } }
                'status-justify' { return @('left','centre','right') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Status alignment.' } }
                'prefix'         { return @('C-b','C-a') | Where-Object { $_ -like ([System.Management.Automation.WildcardPattern]::Escape($CurrentWord) + '*') } | ForEach-Object { New-PsmuxCompletionResult -CompletionText $_ -ToolTip 'Prefix key.' } }
                default {
                    return @(Get-PsmuxLiteralCompletions -Values @('<value>') -CurrentWord $CurrentWord -ToolTip 'Option value.')
                }
            }
        }
    }

    @()
}

function Get-PsmuxOptionCompletions {
    param(
        [object]$Spec,
        [string]$CurrentWord
    )

    # Ordinal prefix and de-duplication keep -s and -S distinct and list a shared switch once.
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($option in $Spec.Options + (Get-PsmuxCommandSpecByPath -Path '').Options) {
        foreach ($token in $option.Tokens) {
            if ($token.StartsWith($CurrentWord, [System.StringComparison]::Ordinal) -and $seen.Add($token)) {
                New-PsmuxCompletionResult -CompletionText $token -ResultType 'ParameterName' -ToolTip $option.Description
            }
        }
    }
}

function Get-PsmuxSlotCompletions {
    param(
        [object]$Context,
        [string]$CurrentWord,
        [string]$SpanText
    )

    # Candidates for the slot the cursor is in.
    if ($context.AfterDoubleDash) {
        return @(Get-PsmuxCommandTailCompletion -CurrentWord $currentWord)
    }

    if ($context.Expected) {
        return @(Get-PsmuxOptionValueCompletions -ValueKind $context.Expected.ValueKind -CurrentWord $currentWord -SpanText $spanText -Positionals $context.Positionals)
    }

    if (-not [string]::IsNullOrEmpty($currentWord) -and $currentWord.StartsWith('-')) {
        return @(Get-PsmuxOptionCompletions -Spec $context.ActiveSpec -CurrentWord $currentWord)
    }

    $results = New-Object System.Collections.Generic.List[object]

    if ([string]::IsNullOrWhiteSpace($context.ActivePath) -and $context.Positionals.Count -eq 0) {
        foreach ($commandName in $context.RootSpec.Subcommands) {
            if ([string]::IsNullOrWhiteSpace($currentWord) -or $commandName -like ([System.Management.Automation.WildcardPattern]::Escape($currentWord) + '*')) {
                [void]$results.Add((New-PsmuxCompletionResult -CompletionText $commandName -ToolTip 'psmux subcommand.'))
            }
        }

        foreach ($item in @(Get-PsmuxOptionCompletions -Spec $context.ActiveSpec -CurrentWord $currentWord)) {
            [void]$results.Add($item)
        }

        return @($results.ToArray())
    }

    if ($context.ActiveSpec.Subcommands.Count -gt 0 -and $context.Positionals.Count -eq 0) {
        foreach ($commandName in $context.ActiveSpec.Subcommands) {
            if ([string]::IsNullOrWhiteSpace($currentWord) -or $commandName -like ([System.Management.Automation.WildcardPattern]::Escape($currentWord) + '*')) {
                [void]$results.Add((New-PsmuxCompletionResult -CompletionText $commandName -ToolTip 'psmux subcommand.'))
            }
        }
    }

    foreach ($item in @(Get-PsmuxPositionalCompletions -ActivePath $context.ActivePath -Positionals $context.Positionals -CurrentWord $currentWord -SpanText $spanText)) {
        [void]$results.Add($item)
    }

    if ([string]::IsNullOrWhiteSpace($currentWord)) {
        foreach ($item in @(Get-PsmuxOptionCompletions -Spec $context.ActiveSpec -CurrentWord $currentWord)) {
            [void]$results.Add($item)
        }
    }

    @($results.ToArray())
}

function Complete-Psmux {
    param(
        [string]$WordToComplete,
        [System.Management.Automation.Language.CommandAst]$CommandAst,
        [int]$CursorPosition
    )

    # The active word is the typed text of the innermost element under the cursor (the span the
    # engine replaces, so 'fg=red,b' is 'b'), cut at the cursor: text right of the caret does not
    # filter, and a quoted word keeps the user's own quote. SpanText is that whole element, or the
    # element that starts at the cursor (where PowerShell inserts instead of replacing).
    $currentWord = ''
    $spanText = ''
    $wordNodes = @($CommandAst.FindAll({
        param($node)
        $node -isnot [System.Management.Automation.Language.CommandAst] -and
            $node -isnot [System.Management.Automation.Language.ArrayLiteralAst] -and
            $node -isnot [System.Management.Automation.Language.ErrorExpressionAst] -and
            $node.Extent.StartOffset -le $CursorPosition -and $CursorPosition -le $node.Extent.EndOffset -and
            $node.Extent.EndOffset -gt $node.Extent.StartOffset
    }, $true))
    $activeNodes = @($wordNodes | Where-Object { $_.Extent.StartOffset -lt $CursorPosition })
    if ($activeNodes.Count -gt 0) {
        $extent = $activeNodes[-1].Extent
        $currentWord = $extent.Text.Substring(0, $CursorPosition - $extent.StartOffset)
        $spanText = $extent.Text
    } elseif ($wordNodes.Count -gt 0) {
        $spanText = $wordNodes[-1].Extent.Text
    }

    $tokensBeforeCurrent = @(Get-PsmuxArgumentTokens -CommandAst $CommandAst -CursorPosition $CursorPosition)
    $context = Get-PsmuxActiveContext -TokensBeforeCurrent $tokensBeforeCurrent

    $results = @(Get-PsmuxSlotCompletions -Context $context -CurrentWord $currentWord -SpanText $spanText)

    # A typed word that names a share, a mapped network drive or another provider matches no
    # candidate in a free-text slot. $null is a handled no-result, so PowerShell's own file
    # completion does not retry the word and enumerate that location.
    if (@($results | Where-Object { $null -ne $_ }).Count -eq 0 -and ((Test-PsmuxNonlocalWord -Word $currentWord) -or (Test-PsmuxNonlocalWord -Word $spanText))) {
        return $null
    }

    $results
}

Register-ArgumentCompleter -Native -CommandName @('psmux', 'psmux.exe') -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Complete-Psmux -WordToComplete $wordToComplete -CommandAst $commandAst -CursorPosition $cursorPosition
}
