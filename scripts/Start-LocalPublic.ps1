$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Local-Common.ps1')
$settings = Get-LocalSettings
$state = Split-Path -Parent $settings.EnvFile
$binary = Join-Path $state 'tools/cloudflared.exe'
$tokenFile = Join-Path $state 'cloudflare-token.txt'
$hostnameFile = Join-Path $state 'public-hostname.txt'
$processFile = Join-Path $state 'public-process.json'
$urlFile = Join-Path $state 'public-url.txt'

foreach ($file in @($settings.EnvFile, $binary, $tokenFile, $hostnameFile)) {
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Missing $file. Configure the named Cloudflare tunnel first."
    }
}
$hostname = (Get-Content -LiteralPath $hostnameFile -Raw).Trim()
if ($hostname -notmatch '^[a-zA-Z0-9](?:[a-zA-Z0-9.-]*[a-zA-Z0-9])?\.[a-zA-Z]{2,}$') {
    throw 'Set public-hostname.txt to a valid configured domain name.'
}
$url = "https://$hostname"
$tools = Get-LocalTools
if (!(Test-LocalEngine -Tools $tools)) {
    throw 'Start the local Docker installation first with Start-Local.cmd.'
}
Wait-LocalEndpoint -Uri 'http://localhost:8080/api/services'
Invoke-LocalCompose -Tools $tools -Settings $settings -CommandArgs @('--profile', 'public', 'up', '--detach', '--no-deps', '--build', 'public-gateway')

$process = $null
if (Test-Path -LiteralPath $processFile) {
    $saved = Get-Content -Raw -Encoding UTF8 -LiteralPath $processFile | ConvertFrom-Json
    $candidate = Get-Process -Id $saved.pid -ErrorAction SilentlyContinue
    if ($candidate -and $candidate.ProcessName -eq 'cloudflared' -and
        $candidate.StartTime.ToUniversalTime().Ticks.ToString() -eq $saved.started) {
        $process = $candidate
    }
}
if (!$process) {
    $process = Start-Process -FilePath $binary -ArgumentList @(
        'tunnel', '--no-autoupdate', '--protocol', 'http2', 'run', '--token-file', ('"{0}"' -f $tokenFile)
    ) -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $state 'cloudflared.stdout.log') `
        -RedirectStandardError (Join-Path $state 'cloudflared.stderr.log')
    @{pid = $process.Id; started = $process.StartTime.ToUniversalTime().Ticks.ToString()} |
        ConvertTo-Json | Set-Content -LiteralPath $processFile -Encoding UTF8
}

for ($attempt = 0; $attempt -lt 30; $attempt++) {
    if ($process.HasExited) { throw 'Cloudflare tunnel exited. Check cloudflared.stderr.log.' }
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri "$url/api/services" -TimeoutSec 5
        if ($response.StatusCode -eq 200 -and $response.Headers['Strict-Transport-Security']) {
            Set-Content -LiteralPath $urlFile -Value $url -Encoding ASCII
            Write-Host "Public HTTPS: $url/account"
            exit 0
        }
    } catch { }
    Start-Sleep -Seconds 2
}
throw "Tunnel is running, but $url is not verified yet. Check DNS and the route to http://127.0.0.1:8766."
