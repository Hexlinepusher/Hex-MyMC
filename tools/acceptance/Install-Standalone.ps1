#requires -Version 7.4
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Workspace.ps1"

$java = Get-VerificationJava
$version = '21.1.268'
$homePath = Join-Path $env:LOCALAPPDATA "Hex-MyMC/acceptance/standalone/$version"
$jar = "neoforge-$version-installer.jar"
$hash = '6E9DA1F350AB34B303EBDEC2D446389BD176632D84B61F7BA52EB5A80086C8FF'
[void][IO.Directory]::CreateDirectory($homePath)
if (!(Test-Path -LiteralPath "$homePath/$jar")) {
  Invoke-WebRequest -Uri "https://maven.neoforged.net/releases/net/neoforged/neoforge/$version/$jar" -OutFile "$homePath/$jar"
}
if ((Get-FileHash -LiteralPath "$homePath/$jar").Hash -ne $hash) { throw 'NeoForge 安装器 SHA-256 不符' }
foreach ($side in 'server','client') {
  $path = "$homePath/$side"
  $artifact = "$path/libraries/net/neoforged/neoforge/$version/neoforge-$version-$side.jar"
  if (Test-Path -LiteralPath $artifact) { continue }
  [void][IO.Directory]::CreateDirectory($path)
  if ($side -eq 'client' -and !(Test-Path -LiteralPath "$path/launcher_profiles.json")) {
    [IO.File]::WriteAllText("$path/launcher_profiles.json",'{"profiles":{}}')
  }
  Push-Location -LiteralPath $path
  try {
    & "$($java.home)/bin/java.exe" '-Djava.awt.headless=true' -jar "$homePath/$jar" "--install-$side" $path *> "$homePath/$side-install.log"
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $artifact)) { throw "安装失败，见 $homePath/$side-install.log" }
  } finally { Pop-Location }
}

$server = "$homePath/server"
if (!(Test-Path -LiteralPath "$server/server.properties")) {
  @('server-ip=127.0.0.1','server-port=25579','enable-rcon=false','enable-query=false','online-mode=true',
    'max-players=1','view-distance=4','simulation-distance=4','level-type=minecraft:flat',
    'spawn-protection=0','gamemode=survival','difficulty=peaceful','level-name=acceptance') |
    Set-Content -LiteralPath "$server/server.properties" -Encoding ascii
}
if (!(Test-Path -LiteralPath "$server/eula.txt")) {
  Push-Location -LiteralPath $server
  try {
    & "$($java.home)/bin/java.exe" '-Djava.awt.headless=true' '@user_jvm_args.txt' "@libraries/net/neoforged/neoforge/$version/win_args.txt" '--nogui' *> "$homePath/server-first.log"
    if (!(Test-Path -LiteralPath "$server/eula.txt")) { throw "首次启动未完成，见 $homePath/server-first.log" }
  } finally { Pop-Location }
}
Write-Host "两端文件位于 $homePath，普通服务端协议由使用者本人阅读和处理。"
