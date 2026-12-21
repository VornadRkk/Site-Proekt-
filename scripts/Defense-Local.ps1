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
function Save-Json($value,$file){[IO.File]::WriteAllText($file,(ConvertTo-Json -InputObject $value -Depth 5),[Text.UTF8Encoding]::new($false))}
function New-Secret { $b=New-Object byte[] 24; $g=[Security.Cryptography.RandomNumberGenerator]::Create(); try{$g.GetBytes($b)}finally{$g.Dispose()}; [BitConverter]::ToString($b).Replace('-','').ToLowerInvariant() }
$mysqlHome=Join-Path $state 'packages/mysql-8.4.13.1-winx64'
$mysql=Join-Path $mysqlHome 'bin/mysql.exe'
$mysqladmin=Join-Path $mysqlHome 'bin/mysqladmin.exe'
if($Stop){
 if(Test-Path $processFile){
  $records=@(Get-Content -Raw -Encoding UTF8 $processFile | ConvertFrom-Json)
  foreach($record in ($records | Sort-Object -Property order -Descending)){
   $p=Get-Process -Id $record.pid -ErrorAction SilentlyContinue
   if($p -and $p.StartTime.ToUniversalTime().Ticks.ToString() -eq $record.started){
    if($record.name -eq 'mysql'){
     $env:MYSQL_PWD=(Get-Content -Raw -Encoding UTF8 $secretFile | ConvertFrom-Json).mysqlRoot
     try {& $mysqladmin --no-defaults --host=127.0.0.1 --port=3307 --user=root shutdown; if($LASTEXITCODE -ne 0){throw 'MySQL shutdown failed'}; try {Wait-Process -Id $p.Id -Timeout 30 -ErrorAction Stop}catch{if(Get-Process -Id $p.Id -ErrorAction SilentlyContinue){throw 'MySQL is still shutting down'}}} finally {Remove-Item Env:MYSQL_PWD -ErrorAction SilentlyContinue}
    }else{Stop-Process -Id $p.Id -ErrorAction Stop}
   }
  }
  Remove-Item -LiteralPath $processFile
 }
 Write-Host 'Local demo stopped. Data and credentials are preserved.';exit 0
}
if(Test-Path $processFile){throw 'A demo process file already exists. Run Stop-Defense-Local.cmd first.'}
New-Item -ItemType Directory -Force $state | Out-Null
foreach($port in 3307,5080,8080,9090,9104,33000){$t=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$port);try{$t.Start()}catch{throw "Port $port already occupied"}finally{$t.Stop()}}
$dotnet=if($env:DATEANDTIME_DOTNET){$env:DATEANDTIME_DOTNET}elseif(Test-Path (Join-Path $state 'dotnet/dotnet.exe')){Join-Path $state 'dotnet/dotnet.exe'}else{(Get-Command dotnet).Source}
$prom=if($env:DATEANDTIME_PROMETHEUS){$env:DATEANDTIME_PROMETHEUS}elseif(Test-Path (Join-Path $state 'packages/prometheus-3.11.3.windows-amd64/prometheus.exe')){Join-Path $state 'packages/prometheus-3.11.3.windows-amd64/prometheus.exe'}else{'D:\Prometheus\prometheus-3.11.3.windows-amd64\prometheus.exe'}
$grafanaHome=if($env:DATEANDTIME_GRAFANA_HOME){$env:DATEANDTIME_GRAFANA_HOME}elseif(Test-Path (Join-Path $state 'packages/grafana/bin/grafana.exe')){Join-Path $state 'packages/grafana'}else{'D:\grafana\grafana'}
$grafana=Join-Path $grafanaHome 'bin/grafana.exe'
$exporter=Join-Path $state 'packages/mysqld_exporter-0.16.0.windows-amd64/mysqld_exporter.exe'
foreach($file in $dotnet,$mysql,$prom,$grafana,$exporter){if(!(Test-Path -LiteralPath $file)){throw "Missing: $file"}}
if(!(Test-Path -LiteralPath $secretFile)){
 Save-Json ([ordered]@{mysqlRoot=(New-Secret);mysqlApp=(New-Secret);mysqlMetrics=(New-Secret);jwt=(New-Secret)+(New-Secret);grafana=(New-Secret);client=(New-Secret);manager=(New-Secret);admin=(New-Secret)}) $secretFile
}
$secrets=Get-Content -Raw -Encoding UTF8 $secretFile | ConvertFrom-Json
$records=@()
function Start-DemoProcess($name,$file,$arguments,$workingDir){
 $p=Start-Process -FilePath $file -ArgumentList $arguments -WorkingDirectory $workingDir -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $state "$name.stdout.log") -RedirectStandardError (Join-Path $state "$name.stderr.log")
 $script:records+=@{name=$name;pid=$p.Id;started=$p.StartTime.ToUniversalTime().Ticks.ToString();order=$script:records.Count}; Save-Json $script:records $processFile
}
function Wait-Url($url){for($i=0;$i -lt 100;$i++){try{if((Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 2).StatusCode -eq 200){return}}catch{};Start-Sleep -Milliseconds 600};throw "Not ready: $url"}
$data=Join-Path $state 'mysql-data'
$mysqld=Join-Path $mysqlHome 'bin/mysqld.exe'
if(!(Test-Path (Join-Path $data 'mysql'))){New-Item -ItemType Directory -Force $data|Out-Null; $ip=Start-Process -FilePath $mysqld -ArgumentList @('--no-defaults','--initialize-insecure',"--basedir=`"$mysqlHome`"","--datadir=`"$data`"",'--console') -WindowStyle Hidden -Wait -PassThru -RedirectStandardError (Join-Path $state 'mysql-init.log');if($ip.ExitCode -ne 0){throw 'MySQL init failed'}}
try {
 Start-DemoProcess 'mysql' $mysqld @('--no-defaults',"--basedir=`"$mysqlHome`"","--datadir=`"$data`"",'--port=3307','--bind-address=127.0.0.1','--mysqlx=OFF','--console','--innodb-buffer-pool-size=128M') $state
 $dbReady=$false; for($i=0;$i -lt 60;$i++){try{$t=[Net.Sockets.TcpClient]::new();$t.Connect('127.0.0.1',3307);$t.Dispose();$dbReady=$true;break}catch{Start-Sleep -Milliseconds 500}};if(-not $dbReady){throw 'MySQL failed to start; inspect mysql.stderr.log'}
 $marker=Join-Path $state 'mysql-configured'
 if(!(Test-Path $marker)){
  $sql="CREATE DATABASE IF NOT EXISTS dateandtime CHARACTER SET utf8mb4; CREATE USER 'dateandtime'@'127.0.0.1' IDENTIFIED BY '$($secrets.mysqlApp)'; GRANT ALL PRIVILEGES ON dateandtime.* TO 'dateandtime'@'127.0.0.1'; CREATE USER 'dateandtime_metrics'@'127.0.0.1' IDENTIFIED BY '$($secrets.mysqlMetrics)' WITH MAX_USER_CONNECTIONS 3; ALTER USER 'root'@'localhost' IDENTIFIED BY '$($secrets.mysqlRoot)';"
  $sql | & $mysql --no-defaults --protocol=TCP --host=127.0.0.1 --port=3307 --user=root --batch; if($LASTEXITCODE -ne 0){throw 'DB setup failed'}; Set-Content -LiteralPath $marker -Value 'configured'
 }
 $env:ASPNETCORE_ENVIRONMENT='Development';$env:Logging__LogLevel__Microsoft='Warning';[Environment]::SetEnvironmentVariable('Logging__LogLevel__Microsoft.EntityFrameworkCore.Database.Command','Warning');$env:ASPNETCORE_URLS='http://127.0.0.1:5080';$env:ConnectionStrings__MySql="Server=127.0.0.1;Port=3307;Database=dateandtime;User=dateandtime;Password=$($secrets.mysqlApp)";$env:Database__ServerVersion='8.4.13';$env:Jwt__Key=$secrets.jwt;$env:DemoUsers__Enabled='true';$env:DemoUsers__Client__Email='client@dateandtime.local';$env:DemoUsers__Client__Password=$secrets.client;$env:DemoUsers__Manager__Email='manager@dateandtime.local';$env:DemoUsers__Manager__Password=$secrets.manager;$env:DemoUsers__Admin__Email='demo-admin@dateandtime.local';$env:DemoUsers__Admin__Password=$secrets.admin
 $api=Join-Path $root 'backend/DateAndTime.Api/bin/Release/net8.0/DateAndTime.Api.dll'
 if(!(Test-Path $api)){throw 'Build API in Release first'}
 Start-DemoProcess 'api' $dotnet @("`"$api`"") (Split-Path $api)
 Wait-Url 'http://127.0.0.1:5080/health'
 Start-DemoProcess 'frontend' (Get-Command node).Source @('node_modules/vite/bin/vite.js','preview','--host','127.0.0.1','--port','8080','--strictPort') $root
 Wait-Url 'http://127.0.0.1:8080/api/services'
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
 # MySQL and some Windows executables can delegate the listener to a child process.
 $ports=@{mysql=3307;api=5080;frontend=8080;exporter=9104;prometheus=9090;grafana=33000}
 $listeners=netstat -ano
 foreach($record in $records){$port=$ports[$record.name];$line=$listeners | Where-Object {$_ -match ('127\.0\.0\.1:' + $port + '\s+.*LISTENING\s+(\d+)')};if($line -and ($line -match 'LISTENING\s+(\d+)')){$actual=Get-Process -Id ([int]$Matches[1]);$record.pid=$actual.Id;$record.started=$actual.StartTime.ToUniversalTime().Ticks.ToString()}}
 Save-Json $records $processFile
 Write-Host 'Site: http://127.0.0.1:8080/account';Write-Host 'Grafana: http://127.0.0.1:33000/d/dateandtime';Write-Host 'Prometheus: http://127.0.0.1:9090';Write-Host "Private credentials: $secretFile"
} catch {Write-Host "Startup failed: $($_.Exception.Message)"; Write-Host 'See output/defense-local logs. Run Stop-Defense-Local.cmd to stop started processes.';throw}







} finally { if($locked){$mutex.ReleaseMutex()};$mutex.Dispose() }
