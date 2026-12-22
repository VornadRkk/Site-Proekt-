Set-StrictMode -Version Latest

function Get-LocalSettings {
    $workspacePath = Split-Path -Parent $PSScriptRoot
    $envFile = Join-Path $workspacePath 'output/local/.env'
    $project = 'dateandtime-local'
    if (Test-Path -LiteralPath $envFile) {
        $projectLine = Get-Content -LiteralPath $envFile -Encoding UTF8 | Where-Object { $_ -match '^COMPOSE_PROJECT_NAME=' } | Select-Object -First 1
        if ($projectLine) {
            $project = ($projectLine -split '=', 2)[1]
            if ($project -notmatch '^[a-z0-9][a-z0-9_-]*$') {
                throw 'Invalid COMPOSE_PROJECT_NAME in the private local .env file.'
            }
        }
    }
    return @{
        Root = $workspacePath
        EnvFile = $envFile
        Project = $project
    }
}

function Get-LocalTools {
    $dockerCommand = Get-Command docker -ErrorAction SilentlyContinue
    if (-not $dockerCommand) {
        $dockerPath = Join-Path $env:ProgramFiles 'Docker/Docker/resources/bin/docker.exe'
        if (-not (Test-Path -LiteralPath $dockerPath)) {
            throw 'Docker Desktop was not found. Install Docker Desktop with Linux containers, then run Start-Local.cmd again.'
        }
    } else {
        $dockerPath = $dockerCommand.Source
    }

    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $composeVersion = & $dockerPath compose version 2>&1
        $composeExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previousPreference }
    if ($composeExit -eq 0) {
        return @{ Docker = $dockerPath; Compose = $dockerPath; Prefix = @('compose') }
    }

    # Docker Desktop also ships a standalone plugin. This works when PATH or
    # plugin discovery has not yet been refreshed after Desktop installation.
    $composePaths = @(
        (Join-Path $env:ProgramFiles 'Docker/Docker/resources/cli-plugins/docker-compose.exe'),
        (Join-Path $env:ProgramFiles 'Docker/cli-plugins/docker-compose.exe')
    )
    foreach ($composePath in $composePaths) {
        if (Test-Path -LiteralPath $composePath) {
            try {
                $ErrorActionPreference = 'Continue'
                $composeVersion = & $composePath version 2>&1
                $composeExit = $LASTEXITCODE
            } finally { $ErrorActionPreference = $previousPreference }
            if ($composeExit -eq 0) {
                return @{ Docker = $dockerPath; Compose = $composePath; Prefix = @() }
            }
        }
    }
    throw 'Docker Compose v2 was not found. Update or repair Docker Desktop, then retry.'
}

function Get-LocalComposeArgs {
    param([hashtable]$Settings)
    return @(
        '--project-name', $Settings.Project,
        '--project-directory', $Settings.Root,
        '--env-file', $Settings.EnvFile,
        '-f', (Join-Path $Settings.Root 'compose.yaml'),
        '-f', (Join-Path $Settings.Root 'compose.local.yaml')
    )
}

function Invoke-LocalCompose {
    param([hashtable]$Tools, [hashtable]$Settings, [string[]]$CommandArgs)
    $arguments = @($Tools.Prefix) + @(Get-LocalComposeArgs -Settings $Settings) + $CommandArgs
    # Explicit local settings take precedence over unrelated variables inherited
    # from a development terminal. Restore the caller's environment afterwards.
    $managedKeys = @('JWT_KEY', 'ADMIN_EMAIL', 'ADMIN_PASSWORD', 'GRAFANA_PASSWORD', 'MYSQL_LOCAL_PASSWORD', 'MYSQL_LOCAL_ROOT_PASSWORD')
    $savedEnvironment = @{}
    foreach ($key in $managedKeys) {
        $savedEnvironment[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
        [Environment]::SetEnvironmentVariable($key, $null, 'Process')
    }
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $Tools.Compose @arguments
        $composeExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
        foreach ($key in $managedKeys) {
            [Environment]::SetEnvironmentVariable($key, $savedEnvironment[$key], 'Process')
        }
    }
    if ($composeExit -ne 0) {
        throw "Docker Compose failed (exit $composeExit). See the messages above."
    }
}

function Test-LocalEngine {
    param([hashtable]$Tools)
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $engineInfo = & $Tools.Docker info --format '{{.OSType}}' 2>&1
        $engineExit = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previousPreference }
    if ($engineExit -ne 0) { return $false }
    if (($engineInfo | Select-Object -Last 1) -ne 'linux') {
        throw 'Docker is using Windows containers. Switch Docker Desktop to Linux containers, then retry.'
    }
    return $true
}

function Wait-LocalEndpoint {
    param([string]$Uri, [int]$TimeoutSeconds = 120)
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    do {
        try {
            $response = Invoke-WebRequest -Uri $Uri -UseBasicParsing -TimeoutSec 5
            if ($response.StatusCode -eq 200) { return }
        } catch { }
        Start-Sleep -Seconds 2
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Local health check failed: $Uri. Run Start-Local.cmd again or inspect Docker Desktop container logs."
}
