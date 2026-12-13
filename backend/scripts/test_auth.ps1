# V9 local integration test. Creates two disposable accounts, never prints tokens.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath 'compose.yaml')) { throw 'Run from backend directory.' }
$portLine = @(Get-Content -LiteralPath '.env' | Where-Object { $_ -match '^HDS_API_PORT=\d+$' })
$port = if ($portLine.Count -eq 1) { ($portLine[0] -split '=',2)[1] } else { '8080' }
$base = "http://127.0.0.1:$port/api/v1/auth"
function Send([string]$method,[string]$route,$body=$null,[string]$access='') {
    $params = @{Uri="$base/$route";Method=$method;TimeoutSec=20;ErrorAction='Stop'}
    if ($null -ne $body) {
        $params.ContentType = 'application/json'
        $params.Body = ConvertTo-Json -InputObject $body -Compress
    }
    if ($access) { $params.Headers = @{Authorization="Bearer $access"} }
    Invoke-RestMethod @params
}
function Assert-Status([int]$expected,[string]$method,[string]$route,$body=$null,[string]$access='') {
    try { $null = Send $method $route $body $access }
    catch {
        if ($null -ne $_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq $expected) { return }
        throw "Unexpected HTTP failure for $method $route (expected $expected)."
    }
    throw "Expected HTTP $expected for $method $route, but request succeeded."
}
function Assert-True([bool]$ok,[string]$label) {
    if (-not $ok) { throw "FAILED: $label" }
    Write-Host "PASS: $label" -ForegroundColor Green
}
$suffix = [Guid]::NewGuid().ToString('N')
$pwA = [Guid]::NewGuid().ToString('N')
$pwB = [Guid]::NewGuid().ToString('N')
$ca = @{email="v9-a-$suffix@example.invalid";password=$pwA;display_name='Test A'}
$cb = @{email="v9-b-$suffix@example.invalid";password=$pwB;display_name='Test B'}
Assert-Status 401 'GET' 'me'
Write-Host 'PASS: anonymous profile access denied'
$a = Send 'POST' 'register' $ca
$b = Send 'POST' 'register' $cb
Assert-True ([bool]($a.account.id -and $b.account.id -and $a.account.id -ne $b.account.id -and $a.access_token -and $a.refresh_token -and $b.access_token -and $b.refresh_token)) 'registration and distinct account IDs'
Assert-Status 409 'POST' 'register' $ca
Write-Host 'PASS: duplicate registration rejected'
Assert-Status 401 'POST' 'login' @{email=$ca.email;password='definitely-wrong-password'}
Write-Host 'PASS: wrong password rejected'
$loginA = Send 'POST' 'login' @{email=$ca.email;password=$pwA}
Assert-True ($loginA.account.id -eq $a.account.id) 'login'
$edited = Send 'PATCH' 'me' @{display_name='Edited A';bio='Persistence test'} $loginA.access_token
$readB = Send 'GET' 'me' $null $b.access_token
Assert-True ($edited.display_name -eq 'Edited A' -and $readB.id -eq $b.account.id -and $readB.display_name -eq 'Test B') 'profile authorization and isolation'
$rotated = Send 'POST' 'refresh' @{refresh_token=$loginA.refresh_token}
Assert-True ($rotated.refresh_token -ne $loginA.refresh_token -and $rotated.account.id -eq $a.account.id) 'refresh rotation'
Assert-Status 401 'POST' 'refresh' @{refresh_token=$loginA.refresh_token}
Assert-Status 401 'GET' 'me' $null $rotated.access_token
Assert-Status 401 'POST' 'refresh' @{refresh_token=$rotated.refresh_token}
Write-Host 'PASS: refresh replay revokes session'
$null = Send 'POST' 'logout' @{refresh_token=$a.refresh_token}
Assert-Status 401 'GET' 'me' $null $a.access_token
Assert-Status 401 'POST' 'refresh' @{refresh_token=$a.refresh_token}
Write-Host 'PASS: logout revocation'
# Restart both services in dependency order while preserving the existing volume.
& docker compose stop api
if ($LASTEXITCODE -ne 0) { throw 'API stop failed.' }
& docker compose restart db
if ($LASTEXITCODE -ne 0) { throw 'Database restart failed.' }
& docker compose up -d --wait --wait-timeout 180 db
if ($LASTEXITCODE -ne 0) { throw 'Database readiness failed.' }
& docker compose up -d --wait --wait-timeout 180 api
if ($LASTEXITCODE -ne 0) { throw 'API readiness failed.' }
$loginAfterRestart = Send 'POST' 'login' @{email=$ca.email;password=$pwA}
Assert-True ($loginAfterRestart.account.id -eq $a.account.id -and $loginAfterRestart.account.display_name -eq 'Edited A' -and $loginAfterRestart.account.bio -eq 'Persistence test') 'account and profile persisted after restart'
$afterB = Send 'GET' 'me' $null $b.access_token
Assert-True ($afterB.id -eq $b.account.id) 'session persists across restart'
$null = Send 'POST' 'logout' @{refresh_token=$loginAfterRestart.refresh_token}
$null = Send 'POST' 'logout' @{refresh_token=$b.refresh_token}
Write-Host 'V9.1 authentication integration checks passed. Two disposable test accounts remain in the development database.'
