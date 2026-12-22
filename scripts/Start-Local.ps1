[CmdletBinding()]
param(
    [switch]$NoBrowser,
    [switch]$PrepareOnly,
    [switch]$Offline
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Local-Common.ps1')

function New-LocalSecret {
    param([int]$Bytes = 24)
    $buffer = New-Object byte[] $Bytes
    $generator = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $generator.GetBytes($buffer) } finally { $generator.Dispose() }
    return [BitConverter]::ToString($buffer).Replace('-', '').ToLowerInvariant()
}

function Initialize-LocalEnvironment {
    param([hashtable]$Settings)
    $parentDirectory = Split-Path -Parent $Settings.EnvFile
    if (-not (Test-Path -LiteralPath $parentDirectory)) {
        New-Item -ItemType Directory -Path $parentDirectory -Force | Out-Null
    }

    $lines = @()
    if (Test-Path -LiteralPath $Settings.EnvFile) {
        $lines = @(Get-Content -LiteralPath $Settings.EnvFile -Encoding UTF8)
    }
    # Values already used by an existing database or administrator must remain
    # stable across restarts. Only missing or blank fields are generated.
    $defaults = [ordered]@{
        JWT_KEY = (New-LocalSecret -Bytes 32)
        ADMIN_EMAIL = 'admin@dateandtime.local'
        ADMIN_PASSWORD = ('Aa1!' + (New-LocalSecret -Bytes 16))
        DEMO_USERS_ENABLED = 'true'
        DEMO_CLIENT_EMAIL = 'client@dateandtime.local'
        DEMO_CLIENT_PASSWORD = ('Aa1!' + (New-LocalSecret -Bytes 16))
        DEMO_MANAGER_EMAIL = 'manager@dateandtime.local'
        DEMO_MANAGER_PASSWORD = ('Aa1!' + (New-LocalSecret -Bytes 16))
        DEMO_ADMIN_EMAIL = 'demo-admin@dateandtime.local'
        DEMO_ADMIN_PASSWORD = ('Aa1!' + (New-LocalSecret -Bytes 16))
        GRAFANA_PASSWORD = ('Aa1!' + (New-LocalSecret -Bytes 16))
        MYSQL_LOCAL_PASSWORD = (New-LocalSecret)
        MYSQL_LOCAL_ROOT_PASSWORD = (New-LocalSecret)
    }
    $changed = $false
    foreach ($key in $defaults.Keys) {
        $pattern = '^\s*' + [regex]::Escape($key) + '\s*='
        $matches = @($lines | Where-Object { $_ -match $pattern })
        if ($matches.Count -gt 1) { throw "Duplicate $key in $($Settings.EnvFile). Keep exactly one value." }
        if ($matches.Count -eq 0) {
            $lines += "$key=$($defaults[$key])"
            $changed = $true
        } else {
            $value = ($matches[0] -split '=', 2)[1].Trim()
            if ($value -eq '' -or $value -eq '""' -or $value -eq "''") {
                $lines = @($lines | ForEach-Object {
                    if ($_ -match $pattern) { "$key=$($defaults[$key])" } else { $_ }
                })
                $changed = $true
            }
        }
    }
    if ($changed) {
        [IO.File]::WriteAllLines($Settings.EnvFile, $lines, [Text.UTF8Encoding]::new($false))
    }
}

$settings = Get-LocalSettings
$tools = Get-LocalTools
Initialize-LocalEnvironment -Settings $settings

# Never print `compose config` without --quiet: its expanded output has secrets.
Invoke-LocalCompose -Tools $tools -Settings $settings -CommandArgs @('config', '--quiet')
if ($PrepareOnly) {
    Write-Host 'Local configuration is valid. Containers were not started.'
    Write-Host "Private credentials: $($settings.EnvFile)"
    exit 0
}

if (-not (Test-LocalEngine -Tools $tools)) {
    $desktopPath = Join-Path $env:ProgramFiles 'Docker/Docker/Docker Desktop.exe'
    if (-not (Test-Path -LiteralPath $desktopPath)) {
        throw 'Docker engine is not running. Start Docker Desktop with Linux containers and retry.'
    }
    Write-Host 'Starting Docker Desktop. Waiting for the Linux engine (up to 3 minutes)...'
    Start-Process -FilePath $desktopPath -WindowStyle Hidden | Out-Null
    $deadline = [DateTime]::UtcNow.AddMinutes(3)
    $ready = $false
    do {
        Start-Sleep -Seconds 3
        $ready = Test-LocalEngine -Tools $tools
    } while (-not $ready -and [DateTime]::UtcNow -lt $deadline)
    if (-not $ready) {
        throw 'Docker Desktop did not become ready. Open it, complete any first-run setup, enable Linux containers/WSL 2, then retry.'
    }
}

if ($Offline) {
    Write-Host 'Starting the previously built local images without downloads or rebuilding...'
    Invoke-LocalCompose -Tools $tools -Settings $settings -CommandArgs @('up', '--no-build', '--pull', 'never', '--detach', '--wait', '--wait-timeout', '180')
} else {
    Write-Host 'Building and starting the local site, database and monitoring...'
    Write-Host 'The first run downloads images and dependencies. Keep this window open.'
    Invoke-LocalCompose -Tools $tools -Settings $settings -CommandArgs @('up', '--build', '--detach', '--wait', '--wait-timeout', '180')
}

Write-Host 'Checking the API, website and monitoring...'
Wait-LocalEndpoint -Uri 'http://127.0.0.1:5080/health'
Wait-LocalEndpoint -Uri 'http://localhost:8080/api/services'
Wait-LocalEndpoint -Uri 'http://localhost:8080/'
Wait-LocalEndpoint -Uri 'http://localhost:9090/-/ready'
Wait-LocalEndpoint -Uri 'http://localhost:33000/api/health'

Write-Host ''
Write-Host 'Ready: http://localhost:8080'
Write-Host 'Account (client, manager, administrator): http://localhost:8080/account'
Write-Host 'Grafana: http://localhost:33000 (user: admin)'
Write-Host 'Prometheus: http://localhost:9090'
Write-Host "Private passwords: $($settings.EnvFile)"
Write-Host 'Stop the local containers with Stop-Local.cmd. Your data will be preserved.'
if (-not $NoBrowser) { Start-Process 'http://localhost:8080' }
