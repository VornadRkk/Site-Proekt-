$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$lockId = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))).Replace('-','')
$mutex = [Threading.Mutex]::new($false,"Local\DateAndTime-$lockId")
$locked = $false
try {
try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
if (!$locked) { throw 'Another demo start or stop is in progress.' }
$state = Join-Path $root 'output/defense-local'
$processFile = Join-Path $state 'public-process.json'
$urlFile = Join-Path $state 'public-url.txt'
$packageDirectory = Join-Path $state 'packages/tunnelmole'
$cli = Join-Path $packageDirectory 'node_modules/tunnelmole/dist/bin/tunnelmole.js'
if (!(Test-Path -LiteralPath $cli)) {
    New-Item -ItemType Directory -Force -Path $packageDirectory | Out-Null
    $manifest = @{dependencies=@{tunnelmole='2.4.4'};overrides=@{toml='5.0.1'}}
    $manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $packageDirectory 'package.json') -Encoding ASCII
    & npm.cmd install --prefix $packageDirectory --ignore-scripts --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) { throw 'Tunnel client installation failed.' }
}
if (Test-Path -LiteralPath $processFile) {
    $previous = Get-Content -Raw -Encoding UTF8 $processFile | ConvertFrom-Json
    $process = Get-Process -Id $previous.pid -ErrorAction SilentlyContinue
    if ($process -and $process.ProcessName -eq 'node' -and $process.StartTime.ToUniversalTime().Ticks.ToString() -eq $previous.started) {
        Write-Host ('Existing tunnel: ' + (Get-Content -Raw -LiteralPath $urlFile).Trim())
        exit 0
    }
}
$env:NODE_EXTRA_CA_CERTS = Join-Path $state 'caddy-data/pki/authorities/local/root.crt'
& node -e "fetch('https://localhost:8443/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
if ($LASTEXITCODE -ne 0) { throw 'Start the HTTPS defense stand first.' }
$env:TUNNELMOLE_TELEMETRY = '0'
# Keep the tunnel client identity inside the ignored local state directory.
$env:USERPROFILE = $state
$process = Start-Process -FilePath (Get-Command node).Source -ArgumentList @("`"$cli`"",'8766') -WorkingDirectory $root -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $state 'public.stdout.log') -RedirectStandardError (Join-Path $state 'public.stderr.log')
@{pid=$process.Id;started=$process.StartTime.ToUniversalTime().Ticks.ToString()} | ConvertTo-Json | Set-Content -LiteralPath $processFile -Encoding UTF8
for ($attempt=0; $attempt -lt 45; $attempt++) {
    Start-Sleep -Seconds 1
    $log = [string](Get-Content -Raw -LiteralPath (Join-Path $state 'public.stdout.log') -ErrorAction SilentlyContinue)
    $match = [regex]::Match($log,'https://[a-z0-9.-]+\.tunnelmole\.(?:net|com)')
    if ($match.Success) {
        $url = $match.Value
        & node -e "fetch(process.argv[1]+'/api/services',{signal:AbortSignal.timeout(8000)}).then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))" $url
        if ($LASTEXITCODE -eq 0) {
            Set-Content -LiteralPath $urlFile -Value $url -Encoding ASCII
            Write-Host "Public HTTPS: $url/account"
            exit 0
        }
    }
    if ($process.HasExited) { break }
}
if (!$process.HasExited) { Stop-Process -Id $process.Id }
Remove-Item -LiteralPath $processFile -ErrorAction SilentlyContinue
throw 'Public tunnel failed. Check output/defense-local/public.stderr.log.'
} finally {
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
