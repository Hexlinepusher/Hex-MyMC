#requires -Version 7.4
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../acceptance/Workspace.ps1"
. "$PSScriptRoot/../acceptance/Steps.ps1"

$root = (Resolve-Path "$PSScriptRoot/../..").Path
$run = New-VerificationDirectory 'performance'
$project = "$($run.work)/project"
$record = $run.record
Write-Host "性能实验 $record"
$inputInfo = Save-VerificationInputs $root $record
Restore-VerificationInputs $record $project
$java = Get-VerificationJava
$parameters = [ordered]@{
  source = $inputInfo
  environment = Read-VerificationEnvironment $project $Offline.IsPresent
  sample = '方块查询'
  seed = 0; block = 'minecraft:stone'; workload = 1048576; warmup = 20; samples = 100
  passes = @{ a = 1; b = 3 }; minHeap = '512m'; maxHeap = '2g'; jfr = 'profile'
  limits = '同一测试结构的相对原点，世界中的绝对坐标由 GameTest 选择。堆为采样点观测值。堆和启动时间按进程比较。'
}
$parameters | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$record/conditions.json"
$fixtures = "$project/tools/diagnostics/performance"
Copy-Item -LiteralPath "$fixtures/QualityTimingGameTest.java" -Destination "$project/src/gameTest/java/io/github/hexlinepusher/newhorizons_core/gametest"
Add-Content -LiteralPath "$project/build.gradle" -Value "apply from: 'tools/diagnostics/performance/timing.gradle'"
foreach ($variant in 'longwarm','a1','b1','a2','b2','a3','b3','a4') {
  Write-Host "运行 $variant"
  Invoke-VerificationGradle $project "$record/$variant.log" @('runGameTestServer',"-PsampleId=$variant") -Offline:$Offline
  $reports = "$project/run/gameTestServer/reports"
  Copy-Item -LiteralPath "$reports/cases.xml" -Destination "$record/$variant.xml"
  [xml]$xml = Get-Content -LiteralPath "$record/$variant.xml" -Raw
  if ($xml.SelectNodes('//testcase[@name="fixedreadworkload"]').Count -ne 1 -or $xml.SelectNodes('//failure|//skipped|//error').Count) {
    throw "性能用例未通过 $variant"
  }
  Copy-Item -LiteralPath "$project/build/$variant.jfr" -Destination $record
  @('kind,sample,tick,uptime_ms,wall_ns,cpu_ns,heap_bytes'
    Select-String -LiteralPath "$record/$variant.log" -Pattern '^NH_SAMPLE,' | ForEach-Object Line
  ) | Set-Content -LiteralPath "$record/$variant.csv"
  & "$($java.home)/bin/jfr.exe" summary "$record/$variant.jfr" *> "$record/$variant-jfr.txt"
  if ($LASTEXITCODE -ne 0) { throw "无法读取 JFR $variant" }
}
& "$($java.home)/bin/java.exe" --source 21 "$fixtures/QualityRecordSummary.java" $record
if ($LASTEXITCODE -ne 0) { throw '条件不同或采样不完整，见记录目录' }
$rows = Import-Csv -LiteralPath "$record/series.csv"
$rows | Select-Object id,entry_s,entry_heap_MiB,max_sampled_heap_MiB,median_ms,p95_ms,median_extra_ms,recheck_stacks,window_gc | Format-Table
