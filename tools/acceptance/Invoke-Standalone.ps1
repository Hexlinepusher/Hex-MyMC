#requires -Version 7.4
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{8}$')][string]$Id,
  [ValidateSet('Prepare','Play','Confirm')][string]$Action = 'Prepare',
  [ValidatePattern('^[A-Za-z0-9_]{1,16}$')][string]$Player,
  [string]$Launcher,
  [ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$Sha256,
  [ValidateSet('Pass','Fail')][string]$Decision,
  [string]$Observation
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/Workspace.ps1"
. "$PSScriptRoot/Steps.ps1"
. "$PSScriptRoot/Results.ps1"
. "$PSScriptRoot/Standalone.ps1"

$area = Join-Path $env:LOCALAPPDATA 'Hex-MyMC/acceptance'
$record = "$area/records/$Id"
$run = Get-RecordedRun "$area/records" $Id
if ($run.preview -or !$run.artifact -or $run.mode -eq 'Local' -or $run.fixture -or
    'multiplayer' -notin $run.required -or 'display' -notin $run.required) { throw '需要有实测成品的候选轮次' }
Assert-RecordEvidence $run $record
Assert-AcceptanceController $run
$other = @($run.checks | Where-Object { $_.required -and $_.id -notin 'display','multiplayer' })
if ((Get-AcceptanceConclusion $other) -ne '通过') { throw '先完成生成、构建和两类 GameTest' }
$hash = $run.artifact.sha256
if ((Get-FileHash -LiteralPath "$record/candidate.jar").Hash -cne $hash) { throw '成品原件指纹不符' }
$version = $run.environment.neoforge
if ($version -ne '21.1.268' -or $run.environment.minecraft -ne '1.21.1') { throw '须先准备对应版本的独立环境' }
$base = "$area/standalone/$version"
$server = "$base/server"
$client = "$base/client"
$world = "acceptance-$Id"
$evidence = "$record/standalone"
$sceneFile = "$evidence/scene.json"
[void][IO.Directory]::CreateDirectory($evidence)
$scene = if (Test-Path -LiteralPath $sceneFile) { Get-Content -LiteralPath $sceneFile -Raw | ConvertFrom-Json -AsHashtable }
else { [ordered]@{
  id = $Id; sha256 = $hash; phase = 'new'; world = $world; address = '127.0.0.1:25579'
  dimension = 'minecraft:overworld'; position = @(0,80,0); slot = 0; count = 3
  item = 'minecraft:paper'; marker = "NH-$Id"; connections = 0
} }

function Save-Scene {
  $scene | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $sceneFile
  if ($run.from) {
    $previous = Get-RecordedRun "$area/records" $run.from
    $run.comparison = @(Get-RunComparison $previous $run)
    ConvertTo-Json -InputObject $run.comparison -Depth 5 | Set-Content -LiteralPath "$record/comparison.json"
  }
  Save-AcceptanceRun $run $record
}

if ($Action -eq 'Confirm') {
  if (!$Sha256 -or !$Decision -or [string]::IsNullOrWhiteSpace($Observation)) { throw '确认需要成品指纹、结论和实际观察' }
  Assert-StandaloneReview $run $Id $Sha256.ToUpperInvariant() $scene
  if (!(Test-Path -LiteralPath "$evidence/mod-list.png") -or !(Test-Path -LiteralPath "$evidence/chest.png")) {
    throw '缺少本轮模组列表与重连箱子截图'
  }
  $state = if ($Decision -eq 'Pass') { '通过' } else { '失败' }
  $scene.phase = 'reviewed'
  $scene.review = @{ time=[datetime]::UtcNow.ToString('o'); observation=$Observation; status=$state; sha256=$hash; id=$Id }
  Set-StandaloneCheck $run 'display' $state $Observation 'standalone/scene.json'
  Save-Scene
  if ($run.status -ne '通过') { exit 1 }
  exit 0
}

if ($scene.phase -notin 'new','prepared') { throw '本轮已开始过读写测试，请按原记录复查或另开候选轮次' }
$blockers = @(Get-StandaloneBlockers $base $version)
if (!(Test-Path -LiteralPath "$server/libraries") -or !(Test-Path -LiteralPath "$client/versions/neoforge-$version")) {
  throw '先运行 Install-Standalone.ps1 准备两端'
}
foreach ($dir in $server,$client) {
  [void][IO.Directory]::CreateDirectory("$dir/mods")
  if ((Get-Item -LiteralPath "$dir/mods").LinkType) { throw '独立目录不能链接到其他实例' }
  $target = "$dir/mods/candidate.jar"
  if (!(Test-Path -LiteralPath $target)) { Copy-Item -LiteralPath "$record/candidate.jar" -Destination $target }
  Assert-StandaloneMods $dir $hash
}
$scene.phase = 'prepared'
$scene.loader = $version
$scene.preparedUtc = [datetime]::UtcNow.ToString('o')
$scene.blockers = $blockers
$scene.steps = @(
  "用独立客户端 $client 的 NeoForge $version 配置正常登录。打开模组列表，确认新视野：核心 $($run.artifact.version)，按 F2。",
  "连接 127.0.0.1:25579，在箱子左上角放入全部 3 张 NH-$Id 纸。等待保存和停服。",
  "用同一角色重连，打开原箱子，悬停左上角的纸，按 F2。核对名称、数量、槽位和显示效果。"
)
$scene.steps | Out-Host
$state = if ($blockers.Count) { '受阻' } else { '未完成' }
$note = if ($blockers.Count) { $blockers -join '，' } else { '两端文件就绪，等待正常登录和联机验证' }
Set-StandaloneCheck $run 'multiplayer' $state $note 'standalone/scene.json'
Set-StandaloneCheck $run 'display' '未完成' '联机后收集本轮画面' 'standalone/scene.json'
Save-Scene
if ($Action -eq 'Prepare') { exit 0 }
if ($blockers.Count) { throw $note }
if (!$Player) { throw '请提供用于线上身份核对的游戏角色名' }
if (Test-Path -LiteralPath "$server/$world") { throw '测试世界已存在，不得重复准备标记' }

$checkpoint = Get-ClientLogCheckpoint $client
$began = [datetime]::UtcNow
$scene.phase = 'starting'
$scene.startedUtc = $began.ToString('o')
Save-Scene
try {
  if ($Launcher) {
    $executable = (Resolve-Path -LiteralPath $Launcher).Path
    if ((Split-Path -Leaf $executable) -ne 'MinecraftLauncher.exe') { throw '自动启动仅支持指定的 Minecraft Launcher' }
    Start-Process -FilePath $executable -ArgumentList @('--workDir',('"' + $client + '"')) -WindowStyle Normal
  }
  foreach ($phase in 'first','reconnect') {
    foreach ($dir in $client,$server) { Assert-StandaloneMods $dir $hash }
    if ($phase -eq 'reconnect' -and !(Test-Path -LiteralPath "$server/$world/level.dat")) { throw '原世界没有保存完成' }
    $scene.stage = "$phase/start"
    $serverLog = "$evidence/$phase-server.log"
    $session = Start-StandaloneServer $server $version $world $serverLog $Player
    try {
      [void](Wait-ServerText $session 'Done \(.*\)' 180)
      $lines = Get-Content -LiteralPath $serverLog -Raw
      if ($lines -notmatch 'Found mod file "candidate\.jar"' -or $lines -notmatch ([regex]::Escape($run.artifact.version)+'\s+\(newhorizons_core\)') -or
          $lines -notmatch '127\.0\.0\.1:25579' -or $lines -notmatch 'NeoForge 21\.1\.268' -or $lines -notmatch 'Minecraft 1\.21\.1') {
        throw '未核实专用服加载版本或监听地址'
      }
      if ($phase -eq 'first') { Send-ServerCommand $session 'forceload add -3 -3 3 4' }
      Wait-SceneChunks $session
      if ($phase -eq 'first') {
        foreach ($command in Get-SceneSetup) { Send-ServerCommand $session $command }
        [void](Wait-ServerText $session 'NH_READY' 20)
      }
      if ($phase -eq 'reconnect') {
        $checkpoint = Get-ClientLogCheckpoint $client $scene.first.clientLog
      }
      $scene.stage = "$phase/join"
      Write-Host "$phase 服务端就绪，请连接 127.0.0.1:25579"
      [void](Wait-ServerText $session ('\b'+[regex]::Escape($Player)+' joined the game') 600)
      $joined = [datetime]::UtcNow
      if ($phase -eq 'first') {
        Send-ServerCommand $session "tp $Player 0.5 80 2.5 180 0"
        Send-ServerCommand $session "give $Player $(Get-ScenePaper $Id)"
        Write-Host "放入全部三张 NH-$Id 纸后，工具会保存并重启同一世界。"
      }
      $scene.stage = "$phase/chest"
      $found = $false
      $end = [datetime]::UtcNow.AddSeconds($(if ($phase -eq 'first') { 300 } else { 25 }))
      while ([datetime]::UtcNow -lt $end) {
        Send-ServerCommand $session 'data get block 0 80 0 Items'
        $line = Wait-ServerText $session 'has the following block data' 10
        if ($line.Contains($Id)) {
          Assert-WorldEvidence $line $Id
          $found = $true
          break
        }
        if ($phase -eq 'reconnect') { throw '重连时标记已丢失' }
        Start-Sleep -Seconds 2
      }
      if (!$found) { throw '放入物品超时' }
      $scene.stage = "$phase/evidence"
      $verified = [datetime]::UtcNow
      $scene[$phase] = @{ joinedUtc=$joined.ToString('o'); utc=$verified.ToString('o'); slot=0; id=$Id; count=3 }
      if ($phase -eq 'first') {
        $picture = Get-ChildItem -LiteralPath "$client/screenshots" -Filter '*.png' -File |
          Where-Object { $_.LastWriteTimeUtc -gt $began -and $_.LastWriteTimeUtc -le $joined } |
          Sort-Object LastWriteTimeUtc | Select-Object -Last 1
        if (!$picture) { throw '找不到本轮入服前的模组列表截图' }
        Assert-ScreenshotTime $picture.LastWriteTimeUtc $began $joined
        Copy-Item -LiteralPath $picture.FullName -Destination "$evidence/mod-list.png"
        Send-ServerCommand $session 'save-all flush'
        [void](Wait-ServerText $session 'Saved the game' 60)
      } else {
        Write-Host "原物品在服务端已确认。请打开箱子并悬停左上角的物品，按 F2。"
        $end = [datetime]::UtcNow.AddSeconds(180)
        do {
          $picture = Get-ChildItem -LiteralPath "$client/screenshots" -Filter '*.png' -File |
            Where-Object LastWriteTimeUtc -gt $verified | Sort-Object LastWriteTimeUtc | Select-Object -Last 1
          if (!$picture) { Start-Sleep -Seconds 2 }
        } while (!$picture -and [datetime]::UtcNow -lt $end)
        if (!$picture) { throw '没有收到重连后的箱子截图' }
        Assert-ScreenshotTime $picture.LastWriteTimeUtc $verified
        Copy-Item -LiteralPath $picture.FullName -Destination "$evidence/chest.png"
      }
      foreach ($dir in $client,$server) { Assert-StandaloneMods $dir $hash }
      $scene[$phase].screenshotUtc = $picture.LastWriteTimeUtc.ToString('o')
      $scene[$phase].clientLog = Save-ClientEvidence $client "$evidence/$phase-client.log" $run.artifact.version $phase $checkpoint
      $scene.connections += $scene[$phase].clientLog.connections
    } finally { Stop-StandaloneServer $session }
  }
  $scene.stage = 'review'
  $scene.phase = 'reconnected'
  Assert-StandaloneReview $run $Id $hash $scene
  Set-StandaloneCheck $run 'multiplayer' '通过' '同一玩家两次入服，服务端保存重启后标记、位置、槽位和数量一致' 'standalone/scene.json'
  Set-StandaloneCheck $run 'display' '待人工确认' '核对模组中文名、版本及箱中同一标记、位置和数量' 'standalone/scene.json'
} catch {
  $scene.phase = 'interrupted'
  $scene.error = $_.Exception.Message.Replace($Player,'<玩家>')
  $status = if ($scene.error -match '超时|未收到|找不到本轮|没有收到') { '未完成' } else { '失败' }
  Set-StandaloneCheck $run 'multiplayer' $status $scene.error 'standalone/scene.json'
} finally { Save-Scene }
if ($run.status -ne '通过') { exit 1 }
