[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Local-Common.ps1')
$settings = Get-LocalSettings
if (-not (Test-Path -LiteralPath $settings.EnvFile)) {
    Write-Host 'This local installation has not been initialized. Nothing was stopped.'
    exit 0
}
$tools = Get-LocalTools
if (-not (Test-LocalEngine -Tools $tools)) {
    throw 'Docker engine is not running. Start Docker Desktop before stopping its containers.'
}
$processFile = Join-Path (Split-Path -Parent $settings.EnvFile) 'public-process.json'
if (Test-Path -LiteralPath $processFile) {
    $saved = Get-Content -Raw -Encoding UTF8 -LiteralPath $processFile | ConvertFrom-Json
    $process = Get-Process -Id $saved.pid -ErrorAction SilentlyContinue
    if ($process -and $process.ProcessName -eq 'cloudflared' -and
        $process.StartTime.ToUniversalTime().Ticks.ToString() -eq $saved.started) {
        Stop-Process -Id $process.Id
        Wait-Process -Id $process.Id -Timeout 10 -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $processFile
}
Invoke-LocalCompose -Tools $tools -Settings $settings -CommandArgs @('--profile', 'public', 'down')
Write-Host 'Local containers stopped. MySQL and Grafana volumes and private credentials were preserved.'
