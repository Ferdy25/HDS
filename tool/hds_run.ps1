# Launch exactly one target. Run from PowerShell using .\hds.cmd hp, emu, web or google.
[CmdletBinding()]
param(
 [Parameter(Mandatory=$true,Position=0)]
 [ValidateSet('hp','emu','web','google','beta')][string]$Target,
 [string]$DeviceId,
 [switch]$Reuse
)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root
$utf8=New-Object System.Text.UTF8Encoding($false)
$api='http://127.0.0.1:8080'
$origin='http://localhost:8731'
$clientId=$env:HDS_GOOGLE_CLIENT_ID
if ([string]::IsNullOrWhiteSpace($clientId)) { $clientId='730508822618-lvc8osdgotfd9avvdsaofrbdc05cc4ln.apps.googleusercontent.com' }
$clientId=$clientId.Trim()
if ($clientId -notmatch '^[a-zA-Z0-9.-]+\.apps\.googleusercontent\.com$'){throw 'Invalid Google web client ID. Never enter a client secret.'}
if ($DeviceId -and $Target -notin @('hp','emu')){throw 'DeviceId is for Android only.'}
if ($Target -eq 'google') {
  Write-Host 'Choose this existing OAuth Web application client in Google Auth Platform > Clients:' -ForegroundColor Cyan
  Write-Host $clientId
  Write-Host 'Under Authorized JavaScript origins, keep the existing entries and add these as separate rows:'
  Write-Host 'http://localhost' -ForegroundColor Green
  Write-Host $origin -ForegroundColor Green
  Write-Host 'Save, allow time for propagation, then refresh HDS. The backend and both apps must use the same client ID.'
  Start-Process 'https://console.cloud.google.com/auth/clients'
  return
}
function Assert-Exit([string]$Step) {
 if ($LASTEXITCODE -ne 0){throw "$Step failed with exit code $LASTEXITCODE"}
}
if ($Target -eq 'beta') {
  $key = Join-Path $env:USERPROFILE 'hds-release.jks'
  if (!(Test-Path -LiteralPath $key -PathType Leaf)) { throw 'Create the HDS beta keystore first.' }
  $secure = Read-Host 'HDS beta keystore password' -AsSecureString
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  try {
    $env:HDS_BETA_KEYSTORE = $key
    $env:HDS_BETA_STORE_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
    & flutter build apk --release --build-name=1.0.0-beta.14 --build-number=1301 '--dart-define=HDS_API_BASE_URL=https://api.habithds.sbs' "--dart-define=HDS_GOOGLE_CLIENT_ID=$clientId" '--dart-define=HDS_BETA_SYNC=true'
    Assert-Exit 'Beta APK build'
    Write-Host 'APK: build/app/outputs/flutter-apk/app-release.apk'
  } finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    Remove-Item Env:HDS_BETA_KEYSTORE,Env:HDS_BETA_STORE_PASSWORD -ErrorAction SilentlyContinue
  }
  return
}
function Test-HdsBackend {
  try {
    $health=Invoke-RestMethod -UseBasicParsing -Uri "$api/readyz" -TimeoutSec 5
    if ($health.status -eq 'ready'){ Write-Host "Backend ready at $api" -ForegroundColor Green; return }
  } catch {}
  Write-Warning "The local backend at $api is offline. HDS can open offline. Sign-in and sync need the backend."
}
function Get-HdsWebFiles {
 [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
 $folder=Join-Path $root 'build/hds-web-2.31.0'
 [IO.Directory]::CreateDirectory($folder) | Out-Null
 $headers=@{'User-Agent'='HDS-local-Flutter'}
 $drift=Invoke-RestMethod -UseBasicParsing -Headers $headers -Uri 'https://api.github.com/repos/simolus3/drift/releases/tags/drift-2.31.0' -TimeoutSec 35
 foreach ($name in @('sqlite3.wasm','drift_worker.dart.js')){
   $release=$drift
   $pattern=if ($name -eq 'sqlite3.wasm'){'^sqlite3\.wasm$'}else{'^drift_worker(\.dart)?\.js$'}
   $asset=$release.assets | Where-Object {$_.name -match $pattern} | Select-Object -First 1
   if (!$asset -and $name -eq 'sqlite3.wasm'){
     foreach ($tag in @('sqlite3-2.9.4','v2.9.4','2.9.4')){
       try {$release=Invoke-RestMethod -UseBasicParsing -Headers $headers -Uri "https://api.github.com/repos/simolus3/sqlite3.dart/releases/tags/$tag" -TimeoutSec 30} catch {continue}
       $asset=$release.assets | Where-Object {$_.name -match $pattern} | Select-Object -First 1
       if ($asset){break}
     }
   }
   if (!$asset -and $name -eq 'sqlite3.wasm'){
     $releases=Invoke-RestMethod -UseBasicParsing -Headers $headers -Uri 'https://api.github.com/repos/simolus3/sqlite3.dart/releases?per_page=100' -TimeoutSec 35
     foreach ($rel in $releases){
       if ($rel.tag_name -match '(^|[-_v])2\.9\.4$'){
         $asset=$rel.assets | Where-Object {$_.name -match $pattern} | Select-Object -First 1
         if ($asset){break}
       }
     }
   }
   if (!$asset -or $asset.browser_download_url -notmatch '^https://github\.com/simolus3/(drift|sqlite3\.dart)/releases/download/'){throw "Could not locate official Drift web asset $name"}
   $dest=Join-Path $folder $name
   if (!(Test-Path -LiteralPath $dest) -or !$asset.digest -or ('sha256:'+(Get-FileHash -LiteralPath $dest).Hash) -ne $asset.digest){
     Write-Host "Fetching $name from $($asset.browser_download_url)"
     Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $asset.browser_download_url -OutFile $dest -TimeoutSec 120
   }
   if ((Get-Item $dest).Length -ne $asset.size -or ($asset.digest -and ('sha256:'+(Get-FileHash -LiteralPath $dest).Hash) -ne $asset.digest)){throw "Invalid download $name"}
 }
}
$defines=@("--dart-define=HDS_API_BASE_URL=$api","--dart-define=HDS_GOOGLE_CLIENT_ID=$clientId",'--dart-define=HDS_SYNC_TRANSPORT_TEST=true')
$cache=Join-Path $root 'build/hds127fix3'
[IO.Directory]::CreateDirectory($cache)|Out-Null
function Test-HdsReuse([string]$Stamp,[string]$Artifact) {
  if (!(Test-Path -LiteralPath $Stamp -PathType Leaf) -or !(Test-Path -LiteralPath $Artifact -PathType Leaf)) {return $false}
  $expected="$clientId|$((Get-FileHash -LiteralPath $Artifact -Algorithm SHA256).Hash)"
  return ([IO.File]::ReadAllText($Stamp) -eq $expected)
}
function Save-HdsStamp([string]$Stamp,[string]$Artifact) {
  [IO.File]::WriteAllText($Stamp,"$clientId|$((Get-FileHash -LiteralPath $Artifact -Algorithm SHA256).Hash)",$utf8)
}
if ($Target -eq 'web') {
  Get-Command dart -ErrorAction Stop | Out-Null
  $portCheck=New-Object System.Net.Sockets.TcpClient
  try{
    try{$portCheck.Connect('127.0.0.1',8731)}catch{}
    if($portCheck.Connected){throw 'Port 8731 is in use. Stop the previous HDS web server with Ctrl+C in its own terminal first.'}
  }finally{$portCheck.Dispose()}
  Test-HdsBackend
  $stamp=Join-Path $cache 'web.ok'
  $js=Join-Path $root 'build/web/main.dart.js'
  if ($Reuse) {
    if (!(Test-HdsReuse $stamp $js)) {throw 'Run hds.cmd web once without -Reuse to build this client.'}
    foreach ($file in @('flutter_bootstrap.js','index.html','sqlite3.wasm','drift_worker.dart.js','hds_book.jpg')){
      if (!(Test-Path -LiteralPath "build/web/$file" -PathType Leaf)){throw 'Missing web assets. Rebuild with hds.cmd web.'}
    }
  }else{
    Get-Command flutter -ErrorAction Stop | Out-Null
    Get-HdsWebFiles
    if (Test-Path -LiteralPath $stamp){Remove-Item -LiteralPath $stamp}
    $html='<!doctype html><html><head><base href="/"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>HDS</title><link rel="icon" href="hds_book.jpg"><style>body{background:#141517;margin:0}#boot{position:fixed;inset:0;margin:auto;width:112px;border-radius:29px}</style></head><body><img id="boot" src="hds_book.jpg" alt="HDS"><script>window.addEventListener("flutter-first-frame",function(){document.getElementById("boot")?.remove()})</script><script src="flutter_bootstrap.js" async></script></body></html>'
    $index=Join-Path $root 'web/index.html'
    $newIndex=!(Test-Path -LiteralPath $index)
    if ($newIndex){
      [IO.Directory]::CreateDirectory((Join-Path $root 'web'))|Out-Null
      [IO.File]::WriteAllText($index,$html,$utf8)
    }
    try{
      & flutter build web --debug --no-pub @defines
      Assert-Exit 'Flutter web build'
    }finally{
      if ($newIndex -and (Test-Path -LiteralPath $index) -and [IO.File]::ReadAllText($index) -eq $html){Remove-Item -LiteralPath $index}
    }
    [IO.File]::WriteAllText((Join-Path $root 'build/web/index.html'),$html,$utf8)
    Copy-Item -LiteralPath 'android/app/src/main/res/drawable-nodpi/hds_book.jpg' -Destination 'build/web/hds_book.jpg' -Force
    foreach ($asset in @('sqlite3.wasm','drift_worker.dart.js')){
      Copy-Item -LiteralPath "build/hds-web-2.31.0/$asset" -Destination "build/web/$asset" -Force
    }
    Save-HdsStamp $stamp $js
  }
  Write-Host "Web origin $origin. For Google OAuth setup use hds.cmd google." -ForegroundColor Cyan
  & dart tool/hds_browser.dart
  Assert-Exit 'HDS browser'
  return
}

$adb=(Get-Command adb.exe -ErrorAction SilentlyContinue).Source
if (!$adb){
  foreach ($sdk in @($env:ANDROID_HOME,$env:ANDROID_SDK_ROOT,"$env:LOCALAPPDATA\Android\Sdk")){
    if ($sdk -and (Test-Path -LiteralPath "$sdk\platform-tools\adb.exe")){$adb="$sdk\platform-tools\adb.exe";break}
  }
}
if (!$adb){throw 'ADB is missing. Check Android SDK platform-tools.'}
$online=@(& $adb devices | ForEach-Object {if ($_ -match '^(\S+)\s+device\s*$'){ $Matches[1] }})
Assert-Exit 'ADB list'
if ($Target -eq 'hp'){
  if (!$DeviceId){$DeviceId='ZLQWFMCIWOPFG6UG'}
  if ($DeviceId -notmatch '^[a-zA-Z0-9_.-]+$' -or $DeviceId -match '^emulator-'){throw 'Use a physical Android serial for hp.'}
}else{
  $emulators=@($online | Where-Object {$_ -match '^emulator-[0-9]+$'})
  if (!$DeviceId) {
    if ($emulators.Count -ne 1){throw 'Start one emulator first. For multiple emulators, use hds.cmd emu -DeviceId emulator-5554 with the exact serial from adb devices.'}
    $DeviceId=$emulators[0]
  }
  if ($emulators -notcontains $DeviceId){throw 'The requested emulator is not online.'}
}
if ($online -notcontains $DeviceId){ & $adb devices -l; throw "Device $DeviceId is not online. No other device will be used." }
$abi=(& $adb -s $DeviceId shell getprop ro.product.cpu.abi | Out-String).Trim()
Assert-Exit 'Read Android CPU architecture'
$platform=switch ($abi) {
  'arm64-v8a' {'android-arm64'}
  'armeabi-v7a' {'android-arm'}
  'x86_64' {'android-x64'}
  default {throw "Unsupported Android ABI $abi"}
}
$apk=Join-Path $root "build/app/outputs/flutter-apk/app-$abi-debug.apk"
$stamp=Join-Path $cache "$abi.ok"
if ($Reuse){
  if (!(Test-HdsReuse $stamp $apk)){throw "Run hds.cmd $Target once without -Reuse to build this client."}
}else{
  Get-Command flutter -ErrorAction Stop | Out-Null
  if (Test-Path -LiteralPath $stamp){Remove-Item -LiteralPath $stamp}
  & flutter build apk --no-pub --debug --split-per-abi "--target-platform=$platform" @defines
  Assert-Exit 'Android debug build'
  Save-HdsStamp $stamp $apk
}
Test-HdsBackend
& $adb -s $DeviceId reverse tcp:8080 tcp:8080 | Out-Null
Assert-Exit 'ADB reverse'
$routes=(& $adb -s $DeviceId reverse --list | Out-String)
Assert-Exit 'ADB reverse list'
if ($routes -notmatch '(?m)\btcp:8080\s+tcp:8080\s*$'){throw "Missing ADB route on $DeviceId"}
Write-Host "Updating only $DeviceId via $api" -ForegroundColor Cyan
& $adb -s $DeviceId install -r $apk
Assert-Exit 'ADB update'
& $adb -s $DeviceId shell am start -n 'com.hds.app.hds/.MainActivity'
Assert-Exit 'Open HDS'

