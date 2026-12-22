param([switch]$Stop)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$lockId=[BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant()))).Replace('-','')
$mutex=[Threading.Mutex]::new($false,"Local\DateAndTime-$lockId")
$locked=$false
try {
 try {$locked=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException] {$locked=$true}
 if(-not $locked){throw 'Another demo start or stop is in progress.'}
$state=Join-Path $root 'output/defense-local'
$processFile=Join-Path $state 'processes.json'
$secretFile=Join-Path $state 'credentials.json'
$ports = [ordered]@{ mysql=3307; api=5080; frontend=8443; exporter=9104; prometheus=9090; grafana=33000 }
$allPorts = @(3307,5080,8080,8443,8766,9090,9104,33000)
$mysqlHome = Join-Path $state 'packages/mysql-8.4.13.1-winx64'
$mysql = Join-Path $mysqlHome 'bin/mysql.exe'
$mysqladmin = Join-Path $mysqlHome 'bin/mysqladmin.exe'
$mysqld = Join-Path $mysqlHome 'bin/mysqld.exe'

function Save-Json($value, $file) {
    $temporary = "$file.new"
    [IO.File]::WriteAllText($temporary, (ConvertTo-Json -InputObject $value -Depth 5), [Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $temporary -Destination $file -Force
}
function New-Secret { $b=New-Object byte[] 24; $g=[Security.Cryptography.RandomNumberGenerator]::Create(); try{$g.GetBytes($b)}finally{$g.Dispose()}; [BitConverter]::ToString($b).Replace('-','').ToLowerInvariant() }

function Read-Records {
    if (!(Test-Path -LiteralPath $processFile)) { return }
    $saved = Get-Content -Raw -Encoding UTF8 -LiteralPath $processFile | ConvertFrom-Json
    # Older versions sometimes saved an object containing a value array.
    # Check the object itself, as PowerShell also enumerates properties on arrays.
    if ($saved -is [pscustomobject] -and $saved.PSObject.Properties['value']) { $saved = $saved.value }
    foreach ($record in $saved) {
        if (!$record.name -or !$record.pid -or !$record.started) { throw 'Invalid process record. Inspect processes.json.' }
        $record
    }
}
function Get-Listeners {
    foreach ($line in (netstat -ano -p tcp)) {
        if ($line -match '^\s*TCP\s+\S+:(\d+)\s+\S+\s+LISTENING\s+(\d+)\s*$') {
            [pscustomobject]@{ port=[int]$Matches[1]; pid=[int]$Matches[2] }
        }
    }
}
function Get-OwnedProcess($record) {
    $process = Get-Process -Id $record.pid -ErrorAction SilentlyContinue
    if ($process -and $process.StartTime.ToUniversalTime().Ticks.ToString() -eq [string]$record.started) { $process }
}
function Resolve-ListenerRecord($record) {
    $port = $ports[$record.name]
    $listener = Get-Listeners | Where-Object port -eq $port | Select-Object -First 1
    if (!$listener -or $listener.pid -eq $record.pid) { return $record }
    $process = Get-Process -Id $listener.pid -ErrorAction SilentlyContinue
    # MySQL on Windows sometimes creates a child which owns the listener.
    # Only adopt that child if its executable is this project's isolated MySQL
    # and it was launched at or after the recorded parent.
    if ($record.name -eq 'mysql' -and $process -and $process.Path -eq $mysqld -and
        $process.StartTime.ToUniversalTime().Ticks -ge [long]$record.started) {
        $record.pid = $process.Id
        $record.started = $process.StartTime.ToUniversalTime().Ticks.ToString()
    }
    return $record
}
function Wait-PortsReleased([int[]]$portsToCheck) {
    $deadline = (Get-Date).AddSeconds(30)
    do {
        $busy = @(Get-Listeners | Where-Object { $_.port -in $portsToCheck })
        if (!$busy.Count) { return }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    $details = ($busy | ForEach-Object { "port $($_.port) (PID $($_.pid))" }) -join ', '
    throw "Ports still occupied: $details. Process records have been preserved."
}
function Stop-Demo {
    $publicFile = Join-Path $state 'public-process.json'
    if (Test-Path -LiteralPath $publicFile) {
        $public = Get-Content -Raw -Encoding UTF8 -LiteralPath $publicFile | ConvertFrom-Json
        $tunnel = Get-OwnedProcess $public
        if ($tunnel -and $tunnel.ProcessName -eq 'node') {
            Stop-Process -Id $tunnel.Id -ErrorAction Stop
            Wait-Process -Id $tunnel.Id -Timeout 15 -ErrorAction SilentlyContinue
            if (Get-OwnedProcess $public) { throw 'Public tunnel is still running.' }
        }
        Remove-Item -LiteralPath $publicFile
    }
    $saved = @(Read-Records)
    foreach ($record in ($saved | Sort-Object order -Descending)) {
        $record = Resolve-ListenerRecord $record
        $process = Get-OwnedProcess $record
        if (!$process) { continue }
        if ($record.name -eq 'mysql') {
            $listener = Get-Listeners | Where-Object port -eq 3307 | Select-Object -First 1
            if (!$listener -or $listener.pid -ne $process.Id -or $process.Path -ne $mysqld) {
                throw 'Cannot identify the MySQL listener safely. Process records preserved.'
            }
            $env:MYSQL_PWD = (Get-Content -Raw -Encoding UTF8 -LiteralPath $secretFile | ConvertFrom-Json).mysqlRoot
            try {
                & $mysqladmin --no-defaults --host=127.0.0.1 --port=3307 --user=root shutdown
                if ($LASTEXITCODE -ne 0) { throw 'MySQL shutdown failed.' }
            } finally { Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue }
        } else {
            Stop-Process -Id $process.Id -ErrorAction Stop
        }
        try { Wait-Process -Id $process.Id -Timeout 30 -ErrorAction Stop } catch {
            if (Get-OwnedProcess $record) { throw "Process $($record.name) is still running." }
        }
    }
    Wait-PortsReleased $allPorts
    if (Test-Path -LiteralPath $processFile) { Remove-Item -LiteralPath $processFile }
    $urlFile = Join-Path $state 'public-url.txt'
    if (Test-Path -LiteralPath $urlFile) { Remove-Item -LiteralPath $urlFile }
    Write-Host 'Local demo stopped. All service ports are free. Data and credentials are preserved.'
}

if ($Stop) { Stop-Demo; exit 0 }
New-Item -ItemType Directory -Force -Path $state | Out-Null
$saved = @(Read-Records)
$active = @($saved | Where-Object { Get-OwnedProcess $_ })
$listeners = @(Get-Listeners)
$activeIds = @($active | Select-Object -ExpandProperty pid)
$missing = @($allPorts | Where-Object { $_ -notin @($listeners | Where-Object { $_.pid -in $activeIds } | Select-Object -ExpandProperty port) })
if ($active.Count -eq $ports.Count -and $missing.Count -eq 0) {
    Write-Host 'Local demo is already running.'
    Write-Host 'Site: https://localhost:8443/account'
    Write-Host 'Grafana: http://127.0.0.1:33000/d/dateandtime'
    exit 0
}
if ($saved.Count) { Stop-Demo }
$busy = @(Get-Listeners | Where-Object { $_.port -in $allPorts })
if ($busy.Count) {
    $details = ($busy | ForEach-Object { "port $($_.port) (PID $($_.pid))" }) -join ', '
    throw "Cannot start demo: $details already occupied. Check the owning processes."
}
$dotnet=if($env:DATEANDTIME_DOTNET){$env:DATEANDTIME_DOTNET}elseif(Test-Path (Join-Path $state 'dotnet/dotnet.exe')){Join-Path $state 'dotnet/dotnet.exe'}else{(Get-Command dotnet).Source}
$prom=if($env:DATEANDTIME_PROMETHEUS){$env:DATEANDTIME_PROMETHEUS}elseif(Test-Path (Join-Path $state 'packages/prometheus-3.11.3.windows-amd64/prometheus.exe')){Join-Path $state 'packages/prometheus-3.11.3.windows-amd64/prometheus.exe'}else{'D:\Prometheus\prometheus-3.11.3.windows-amd64\prometheus.exe'}
$grafanaHome=if($env:DATEANDTIME_GRAFANA_HOME){$env:DATEANDTIME_GRAFANA_HOME}elseif(Test-Path (Join-Path $state 'packages/grafana/bin/grafana.exe')){Join-Path $state 'packages/grafana'}else{'D:\grafana\grafana'}
$grafana=Join-Path $grafanaHome 'bin/grafana.exe'
$exporter=Join-Path $state 'packages/mysqld_exporter-0.16.0.windows-amd64/mysqld_exporter.exe'
$caddy=Join-Path $state 'packages/caddy/caddy.exe'
foreach($file in $dotnet,$mysql,$prom,$grafana,$exporter,$caddy){if(!(Test-Path -LiteralPath $file)){throw "Missing: $file"}}
if(!(Test-Path -LiteralPath $secretFile)){
 Save-Json ([ordered]@{mysqlRoot=(New-Secret);mysqlApp=(New-Secret);mysqlMetrics=(New-Secret);jwt=(New-Secret)+(New-Secret);grafana=(New-Secret);client=(New-Secret);manager=(New-Secret);admin=(New-Secret)}) $secretFile
}
$secrets=Get-Content -Raw -Encoding UTF8 $secretFile | ConvertFrom-Json
$records=@()
function Start-DemoProcess($name,$file,$arguments,$workingDir){
 $p=Start-Process -FilePath $file -ArgumentList $arguments -WorkingDirectory $workingDir -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $state "$name.stdout.log") -RedirectStandardError (Join-Path $state "$name.stderr.log")
 $script:records+=@{name=$name;pid=$p.Id;started=$p.StartTime.ToUniversalTime().Ticks.ToString();order=$script:records.Count}; Save-Json ([object[]]$script:records) $processFile
}
function Wait-Url($url){for($i=0;$i -lt 100;$i++){try{if((Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 2).StatusCode -eq 200){return}}catch{};Start-Sleep -Milliseconds 600};throw "Not ready: $url"}
$data=Join-Path $state 'mysql-data'
$mysqld=Join-Path $mysqlHome 'bin/mysqld.exe'
if(!(Test-Path (Join-Path $data 'mysql'))){New-Item -ItemType Directory -Force $data|Out-Null; $ip=Start-Process -FilePath $mysqld -ArgumentList @('--no-defaults','--initialize-insecure',"--basedir=`"$mysqlHome`"","--datadir=`"$data`"",'--console') -WindowStyle Hidden -Wait -PassThru -RedirectStandardError (Join-Path $state 'mysql-init.log');if($ip.ExitCode -ne 0){throw 'MySQL init failed'}}
try {
 Start-DemoProcess 'mysql' $mysqld @('--no-defaults',"--basedir=`"$mysqlHome`"","--datadir=`"$data`"",'--port=3307','--bind-address=127.0.0.1','--mysqlx=OFF','--console','--innodb-buffer-pool-size=128M') $state
 $dbReady=$false; for($i=0;$i -lt 60;$i++){try{$t=[Net.Sockets.TcpClient]::new();$t.Connect('127.0.0.1',3307);$t.Dispose();$dbReady=$true;break}catch{Start-Sleep -Milliseconds 500}};if(-not $dbReady){throw 'MySQL failed to start; inspect mysql.stderr.log'}
 $records[0] = Resolve-ListenerRecord $records[0]
 Save-Json ([object[]]$records) $processFile
 $marker=Join-Path $state 'mysql-configured'
 if(!(Test-Path $marker)){
  $sql="CREATE DATABASE IF NOT EXISTS dateandtime CHARACTER SET utf8mb4; CREATE USER 'dateandtime'@'127.0.0.1' IDENTIFIED BY '$($secrets.mysqlApp)'; GRANT ALL PRIVILEGES ON dateandtime.* TO 'dateandtime'@'127.0.0.1'; CREATE USER 'dateandtime_metrics'@'127.0.0.1' IDENTIFIED BY '$($secrets.mysqlMetrics)' WITH MAX_USER_CONNECTIONS 3; ALTER USER 'root'@'localhost' IDENTIFIED BY '$($secrets.mysqlRoot)';"
  $sql | & $mysql --no-defaults --protocol=TCP --host=127.0.0.1 --port=3307 --user=root --batch; if($LASTEXITCODE -ne 0){throw 'DB setup failed'}; Set-Content -LiteralPath $marker -Value 'configured'
 }
 $env:ASPNETCORE_ENVIRONMENT='Production';$env:Logging__LogLevel__Microsoft='Warning';[Environment]::SetEnvironmentVariable('Logging__LogLevel__Microsoft.EntityFrameworkCore.Database.Command','Warning');$env:ASPNETCORE_URLS='http://127.0.0.1:5080';$env:ConnectionStrings__MySql="Server=127.0.0.1;Port=3307;Database=dateandtime;User=dateandtime;Password=$($secrets.mysqlApp)";$env:Database__ServerVersion='8.4.13';$env:Jwt__Key=$secrets.jwt;$env:DemoUsers__Enabled='true';$env:DemoUsers__Client__Email='client@dateandtime.local';$env:DemoUsers__Client__Password=$secrets.client;$env:DemoUsers__Manager__Email='manager@dateandtime.local';$env:DemoUsers__Manager__Password=$secrets.manager;$env:DemoUsers__Admin__Email='demo-admin@dateandtime.local';$env:DemoUsers__Admin__Password=$secrets.admin
 $api=Join-Path $root 'backend/DateAndTime.Api/bin/Release/net8.0/DateAndTime.Api.dll'
 if(!(Test-Path $api)){throw 'Build API in Release first'}
 Start-DemoProcess 'api' $dotnet @("`"$api`"") (Split-Path $api)
 Wait-Url 'http://127.0.0.1:5080/health'
 $env:DATEANDTIME_DIST=(Join-Path $root 'dist').Replace('\','/')
 $env:DATEANDTIME_TLS_STORAGE=(Join-Path $state 'caddy-data').Replace('\','/')
 Start-DemoProcess 'frontend' $caddy @('run','--config',"`"$(Join-Path $root 'deploy/Caddyfile.local')`"",'--adapter','caddyfile') $root
 $ca=Join-Path $state 'caddy-data/pki/authorities/local/root.crt'
 $httpsReady=$false
 for($i=0;$i -lt 100;$i++){
   if(Test-Path $ca){
     $env:NODE_EXTRA_CA_CERTS=$ca
     & node -e "fetch('https://localhost:8443/api/services',{signal:AbortSignal.timeout(3000)}).then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
     if($LASTEXITCODE -eq 0){$httpsReady=$true;break}
   }
   Start-Sleep -Milliseconds 600
 }
 if(-not $httpsReady){throw 'HTTPS frontend failed to start'}
 $cnf=Join-Path $state 'exporter.cnf';@("[client]","user=dateandtime_metrics","password=$($secrets.mysqlMetrics)","host=127.0.0.1","port=3307") | Set-Content -LiteralPath $cnf -Encoding ASCII
 Start-DemoProcess 'exporter' $exporter @("--config.my-cnf=`"$cnf`"",'--web.listen-address=127.0.0.1:9104') $state
 Start-DemoProcess 'prometheus' $prom @("--config.file=`"$(Join-Path $root 'monitoring/prometheus.local-windows.yml')`"","--storage.tsdb.path=`"$(Join-Path $state 'prometheus-data')`"",'--web.listen-address=127.0.0.1:9090','--storage.tsdb.retention.time=15d') $state
 Wait-Url 'http://127.0.0.1:9090/-/ready'
 $provision=Join-Path $state 'grafana-provisioning'; New-Item -ItemType Directory -Force (Join-Path $provision 'datasources'),(Join-Path $provision 'dashboards')|Out-Null
 Copy-Item (Join-Path $root 'monitoring/grafana/local-windows/prometheus.yml') (Join-Path $provision 'datasources/prometheus.yml')
 $dash=(Join-Path $root 'monitoring/grafana/dashboards').Replace('\','/')
 @('apiVersion: 1','providers:','  - name: Date and Time','    options:',"      path: '$dash'") | Set-Content -LiteralPath (Join-Path $provision 'dashboards/default.yml') -Encoding UTF8
 $env:GF_PATHS_DATA=Join-Path $state 'grafana-data';$env:GF_PATHS_LOGS=Join-Path $state 'grafana-logs';$env:GF_PATHS_PLUGINS=Join-Path $state 'grafana-plugins';$env:GF_PATHS_PROVISIONING=$provision;$env:GF_SERVER_HTTP_ADDR='127.0.0.1';$env:GF_SERVER_HTTP_PORT='33000';$env:GF_SECURITY_ADMIN_PASSWORD=$secrets.grafana;$env:GF_USERS_ALLOW_SIGN_UP='false';$env:GF_AUTH_ANONYMOUS_ENABLED='false';$env:GF_ANALYTICS_REPORTING_ENABLED='false';$env:GF_ANALYTICS_CHECK_FOR_UPDATES='false';$env:GF_PLUGINS_PREINSTALL_DISABLED='true'
 New-Item -ItemType Directory -Force $env:GF_PATHS_DATA,$env:GF_PATHS_LOGS,$env:GF_PATHS_PLUGINS | Out-Null
 Start-DemoProcess 'grafana' $grafana @('server',"--homepath=`"$grafanaHome`"") $grafanaHome
 Wait-Url 'http://127.0.0.1:33000/api/health'
 # Record the actual listeners, including child processes, for reliable shutdown.
 $records = @($records | ForEach-Object { Resolve-ListenerRecord $_ })
 Save-Json ([object[]]$records) $processFile
 Write-Host 'Site: https://localhost:8443/account';Write-Host 'Grafana: http://127.0.0.1:33000/d/dateandtime';Write-Host 'Prometheus: http://127.0.0.1:9090';Write-Host "Private credentials: $secretFile"
 } catch {
    $startupError = $_
    Write-Host "Startup failed: $($startupError.Exception.Message)"
    try { Stop-Demo } catch { Write-Warning "Cleanup incomplete: $($_.Exception.Message)" }
    throw $startupError
}







} finally { if($locked){$mutex.ReleaseMutex()};$mutex.Dispose() }
