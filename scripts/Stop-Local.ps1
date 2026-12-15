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
Invoke-LocalCompose -Tools $tools -Settings $settings -CommandArgs @('down')
Write-Host 'Local containers stopped. MySQL and Grafana volumes and private credentials were preserved.'
