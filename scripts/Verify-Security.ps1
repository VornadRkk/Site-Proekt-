[CmdletBinding()]
param([string]$BaseUrl = 'https://localhost:8443')

$ErrorActionPreference = 'Stop'
$target = [Uri]$BaseUrl
if (-not $target.IsLoopback) { throw 'This demonstration creates test accounts and requests. Use the local stand only.' }
Add-Type -AssemblyName System.Net.Http
$client = [Net.Http.HttpClient]::new()
$client.Timeout = [TimeSpan]::FromSeconds(20)
$results = [Collections.Generic.List[object]]::new()

function Request {
    param([string]$Method, [string]$Path, $Body = $null, [string]$Token = '')
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($Method), "$($BaseUrl.TrimEnd('/'))$Path")
    if ($Token) { $request.Headers.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $Token) }
    if ($null -ne $Body) { $request.Content = [Net.Http.StringContent]::new(($Body | ConvertTo-Json -Compress), [Text.Encoding]::UTF8, 'application/json') }
    try {
        $response = $client.SendAsync($request).GetAwaiter().GetResult()
        try {
            $content = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            $json = if ($content -and $response.Content.Headers.ContentType.MediaType -eq 'application/json') { ConvertFrom-Json -InputObject $content } else { $null }
            return @{ Status = [int]$response.StatusCode; Json = $json; Headers = $response.Headers.ToString() }
        } finally { $response.Dispose() }
    } finally { $request.Dispose() }
}
function Check {
    param([string]$Name, [bool]$Passed, [string]$Evidence)
    $results.Add([pscustomobject]@{ Check = $Name; Passed = $Passed; Evidence = $Evidence })
    if ($Passed) { Write-Host "PASS $Name : $Evidence" } else { Write-Host "FAIL $Name : $Evidence" -ForegroundColor Red }
}
function Register {
    param([string]$Email, [string]$Password)
    $reply = Request POST '/api/auth/register' @{ email = $Email; password = $Password; displayName = 'Security demo'; role = 'Admin' }
    if ($reply.Status -eq 429) { throw 'Auth rate limit is active. Wait one minute and rerun this script.' }
    if ($reply.Status -ne 200) { throw "Registration failed with status $($reply.Status)." }
    Check 'Server assigns Client despite requested Admin' ($reply.Json.role -eq 'Client') "role=$($reply.Json.role)"
    return $reply.Json.accessToken
}

try {
    $homepageReply = Request GET '/'
    foreach ($header in @('Content-Security-Policy', 'X-Content-Type-Options', 'X-Frame-Options', 'Referrer-Policy', 'Permissions-Policy')) {
        Check "Header $header" ($homepageReply.Headers -match ([regex]::Escape($header) + ':')) 'frontend response'
    }
    $anonymous = Request GET '/api/applications'
    Check 'Anonymous admin API denied' ($anonymous.Status -eq 401) "HTTP $($anonymous.Status)"
    $suffix = [Guid]::NewGuid().ToString('N')
    $password = 'Demo-Aa1!' + [Guid]::NewGuid().ToString('N')
    $emailA = "demo-a-$suffix@example.test"
    $tokenA = Register $emailA $password
    $tokenB = Register "demo-b-$suffix@example.test" $password
    $clientDenied = Request GET '/api/applications' $null $tokenA
    Check 'Client admin API denied' ($clientDenied.Status -eq 403) "HTTP $($clientDenied.Status)"
    $tampered = Request GET '/api/auth/session' $null ($tokenA + 'invalid')
    Check 'Tampered JWT denied' ($tampered.Status -eq 401) "HTTP $($tampered.Status)"
    $created = Request POST '/api/applications' @{
        clientName = 'Security demo'; phone = '+79990000000'; email = $emailA
        eventType = 'birthday'; eventDate = [DateTime]::Today.AddDays(30).ToString('yyyy-MM-dd')
        guestCount = 10; comment = 'Disposable local security demonstration'
    } $tokenA
    Check 'Authenticated application created' ($created.Status -eq 201) "HTTP $($created.Status)"
    $mineA = Request GET '/api/applications/mine' $null $tokenA
    $mineB = Request GET '/api/applications/mine' $null $tokenB
    $itemsA = @($mineA.Json | Where-Object { $null -ne $_ })
    $itemsB = @($mineB.Json | Where-Object { $null -ne $_ })
    Check 'Owner sees application' ($mineA.Status -eq 200 -and $itemsA.Count -eq 1) "HTTP $($mineA.Status); count=$($itemsA.Count)"
    Check 'Other account sees no foreign applications' ($mineB.Status -eq 200 -and $itemsB.Count -eq 0) "HTTP $($mineB.Status); count=$($itemsB.Count)"
    Check 'Session responses cannot be cached' ($tampered.Headers -match 'no-store') 'Cache-Control: no-store'
    $duplicate = Request POST '/api/auth/register' @{ email = $emailA.ToUpperInvariant(); password = $password; displayName = 'Duplicate' }
    Check 'Email uniqueness ignores case' ($duplicate.Status -eq 409) "HTTP $($duplicate.Status)"
    $wrong = Request POST '/api/auth/login' @{ email = $emailA; password = 'Incorrect-password-123' }
    $unknown = Request POST '/api/auth/login' @{ email = "unknown-$suffix@example.test"; password = 'Incorrect-password-123' }
    Check 'Login errors do not reveal account existence' ($wrong.Status -eq 401 -and $unknown.Status -eq 401) "known=$($wrong.Status); unknown=$($unknown.Status)"
    $limited = Request POST '/api/auth/login' @{ email = $emailA; password = 'Incorrect-password-123' }
    Check 'Brute-force rate limit' ($limited.Status -eq 429) "HTTP $($limited.Status)"
} finally {
    $client.Dispose()
    $reportDirectory = Join-Path (Split-Path -Parent $PSScriptRoot) 'output/security'
    New-Item -ItemType Directory -Force -Path $reportDirectory | Out-Null
    [IO.File]::WriteAllText((Join-Path $reportDirectory 'local-verification.json'), ($results | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
}
if (@($results | Where-Object { -not $_.Passed }).Count -gt 0) { throw 'One or more security checks failed. See output/security/local-verification.json.' }
Write-Host 'Completed. Test accounts and one application remain in the local database. No passwords or tokens were saved in the report.'
