#requires -Version 7.4
[CmdletBinding()]
param([switch]$Commands,[switch]$Offline)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../Standalone.ps1"
. "$PSScriptRoot/../Workspace.ps1"
. "$PSScriptRoot/../Results.ps1"
function Assert-ShouldReject([scriptblock]$Check,[string]$Label,[string]$Expected) {
  try { & $Check | Out-Null } catch {
    if ($Expected -and $_.Exception.Message -notmatch $Expected) { throw }
    return
  }
  throw "未拒绝 $Label"
}
$id = '20261217-000000-bcdef123'
$hash = 'A' * 64
$run = @{ id = $id; artifact = @{ sha256 = $hash } }
$scene = @{ id=$id; sha256=$hash; phase='reconnected' }
$message = '0, 80, 0 has the following block data: [{Slot: 0b, id: "minecraft:paper", count: 3, components: {"minecraft:custom_data": {nh_round: "20261217-000000-bcdef123"}}}]'
Assert-WorldEvidence $message $id
Assert-ShouldReject { Assert-WorldEvidence $message.Replace('0, 80, 0','10, 80, 0') $id } '其他坐标'
if (!(Get-ScenePaper $id).Contains('nh_round:"' + $id + '"')) { throw '准备的物品缺少验收轮次' }
Assert-ShouldReject { Assert-WorldEvidence $message.Replace('0b','2b') $id } '错误槽位'
Assert-ShouldReject { Assert-WorldEvidence $message.Replace('count: 3','count: 1') $id } '错误数量'
Assert-ShouldReject { Assert-WorldEvidence $message.Replace($id,'other') $id } '其他轮次标记'
Assert-ShouldReject { Assert-WorldEvidence ($message + $message) $id } '多余物品'
$sample = New-VerificationDirectory 'standalone-evidence'
$client = "$($sample.work)/client"
[void][IO.Directory]::CreateDirectory("$client/logs")
$log = "$client/logs/latest.log"
$target = "$($sample.record)/client.log"
$launch = @('Found mod file "candidate.jar"','Minecraft 1.21.1 (minecraft)','NeoForge 21.1.268 (neoforge)',
  '新视野：核心 0.1.0-SNAPSHOT (newhorizons_core)')
$connect = 'Connecting to 127.0.0.1, 25579'
$blank = Get-ClientLogCheckpoint $client
@('上一次启动') + $launch | Set-Content -LiteralPath $log
$prior = Get-ClientLogCheckpoint $client
Add-Content -LiteralPath $log -Value $connect
Assert-ShouldReject { Save-ClientEvidence $client $target '0.1.0-SNAPSHOT' first $prior } '追加到旧客户端日志' '沿用'
@('本轮启动') + $launch + @($connect) | Set-Content -LiteralPath $log
$first = Save-ClientEvidence $client $target '0.1.0-SNAPSHOT' first $prior
$initial = Save-ClientEvidence $client $target '0.1.0-SNAPSHOT' first $blank
if ($initial.sha256 -cne $first.sha256 -or $first.connections -ne 1) { throw '首次启动或轮换日志不符' }
Add-Content -LiteralPath $log -Value $connect
$ready = Get-ClientLogCheckpoint $client $first
Assert-ShouldReject { Save-ClientEvidence $client $target '0.1.0-SNAPSHOT' reconnect $ready } '重启前的连接' '本阶段未找到'
Add-Content -LiteralPath $log -Value '[CHAT] Connecting to 127.0.0.1, 25579'
Assert-ShouldReject { Save-ClientEvidence $client $target '0.1.0-SNAPSHOT' reconnect $ready } '聊天内容' '本阶段未找到'
Add-Content -LiteralPath $log -Value $connect
$second = Save-ClientEvidence $client "$($sample.record)/reconnect.log" '0.1.0-SNAPSHOT' reconnect $ready
if ($second.connections -ne 1 -or $second.offset -ne $ready.length) { throw '未限定重连阶段' }
@('换了客户端') + $launch + @($connect,$connect) | Set-Content -LiteralPath $log
Assert-ShouldReject { Get-ClientLogCheckpoint $client $first } '换客户端后再取起点' '替换或截断'
Assert-ShouldReject { Save-ClientEvidence $client $target '0.1.0-SNAPSHOT' reconnect $ready } '重连换客户端' '替换或截断'

$now = [DateTime]::UtcNow.AddMinutes(-5)
$scene.startedUtc = $now
$scene.first = @{ joinedUtc=$now.AddSeconds(20); utc=$now.AddSeconds(30); clientLog=$first; screenshotUtc=$now.AddSeconds(5) }
$scene.reconnect = @{ joinedUtc=$now.AddSeconds(60); utc=$now.AddSeconds(65); clientLog=$second; screenshotUtc=$now.AddSeconds(80) }
Assert-StandaloneReview $run $id $hash $scene
$scene.reconnect.screenshotUtc = $now.AddSeconds(40)
Assert-ShouldReject { Assert-StandaloneReview $run $id $hash $scene } '停服后但尚未入服的截图' '截图不在'
$scene.reconnect.screenshotUtc = $now.AddSeconds(63)
Assert-ShouldReject { Assert-StandaloneReview $run $id $hash $scene } '重连后未核对箱子的截图' '截图不在'
$scene.reconnect.screenshotUtc = $now.AddSeconds(80)
$scene.first.screenshotUtc = $now.AddSeconds(21)
Assert-ShouldReject { Assert-StandaloneReview $run $id $hash $scene } '入服后的模组列表截图' '截图不在'
$scene.first.screenshotUtc = $now.AddSeconds(5)
$scene | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$($sample.record)/sample.json"
$scene = Get-Content -LiteralPath "$($sample.record)/sample.json" -Raw | ConvertFrom-Json -AsHashtable
Assert-StandaloneReview $run $id $hash $scene
Write-Host "联机证据样例 $($sample.record)"
Assert-ShouldReject { Assert-StandaloneReview $run $id ('B' * 64) $scene } '旧包确认'
Assert-ShouldReject { Assert-StandaloneReview $run 'other' $hash $scene } '其他轮次'
$scene.phase = 'prepared'
Assert-ShouldReject { Assert-StandaloneReview $run $id $hash $scene } '未完成重连'
Assert-ShouldReject { Assert-ScreenshotTime $now.AddMinutes(-1) $now } '旧截图'
Assert-ScreenshotTime $now.AddSeconds(1) $now
$run.checks = @((New-CaseResult 'multiplayer' $true '通过' '' ''),(New-CaseResult 'display' $true '未完成' '' ''))
Set-StandaloneCheck $run 'display' '待人工确认' '等待画面' 'scene.json'
if ((Get-AcceptanceConclusion $run.checks) -ne '待人工确认') { throw '未确认画面不可判通过' }
Write-Host '联机记录的标记、数量、槽位、意见、截图时序和待确认状态样例通过。'

if ($Commands) {
  $root = (Resolve-Path "$PSScriptRoot/../../..").Path
  $session = New-VerificationDirectory 'chest-commands'
  $record = $session.record
  $project = "$($session.work)/project"
  Write-Host "独立 GameTest 核对箱子命令 $record"
  Save-VerificationInputs $root $record | ConvertTo-Json -Depth 6 | Set-Content "$record/source.json"
  Restore-VerificationInputs $record $project
  $server = "$project/run/gameTestServer"
  [void][IO.Directory]::CreateDirectory($server)
  Copy-Item -LiteralPath "$project/tools/acceptance/tests/fixtures/StandaloneCommands.java" -Destination "$project/src/gameTest/java/io/github/hexlinepusher/newhorizons_core/gametest"
  @(
    Get-SceneSetup
    'data get block 0 80 0 Items'
    "give TestPlayer $(Get-ScenePaper $id)"
    "item replace block 0 80 0 container.0 with $(Get-ScenePaper $id)"
    'data get block 0 80 0 Items'
  ) | Set-Content -LiteralPath "$server/commands.txt"
  Copy-Item -LiteralPath "$server/commands.txt" -Destination $record
  try { Invoke-VerificationGradle $project "$record/game.log" @('runGameTestServer') -Offline:$Offline }
  finally {
    if (Test-Path -LiteralPath "$server/chest.txt") { Copy-Item -LiteralPath "$server/chest.txt" -Destination $record }
    if (Test-Path -LiteralPath "$server/reports") { Copy-Item -LiteralPath "$server/reports" -Destination $record -Recurse }
  }
  $items = @(Get-Content -LiteralPath "$record/chest.txt" | Where-Object { $_ -match 'has the following block data' })
  if ($items.Count -ne 2 -or $items[0] -notmatch 'data: \[\]$') { throw '箱子初始化或读取失败' }
  Assert-WorldEvidence $items[1] $id
  Write-Host "GameTest 已核对真实命令和箱子数据格式，未模拟玩家联机或重启。"
}
