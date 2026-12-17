#requires -Version 7.4
[CmdletBinding()]
param([string]$Dependency='org.junit.jupiter:junit-jupiter-engine',
  [ValidateSet('compileClasspath','runtimeClasspath','testRuntimeClasspath','gameTestCompileClasspath','dataGenCompileClasspath')]
  [string]$Configuration='testRuntimeClasspath',[switch]$Examples,[switch]$Offline)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../acceptance/Workspace.ps1"
. "$PSScriptRoot/../acceptance/Steps.ps1"

$root = (Resolve-Path "$PSScriptRoot/../..").Path
$run = New-VerificationDirectory 'dependency'
$record = $run.record
$project = "$($run.work)/project"
Write-Host "依赖复核 $record"
$inputInfo = Save-VerificationInputs $root $record
Restore-VerificationInputs $record $project
$original = Get-Content -LiteralPath "$project/build.gradle" -Raw
$plugin = "id 'com.autonomousapps.dependency-analysis' version '3.12.0'"
$base = $original.Replace('plugins {', 'plugins {' + [char]10 + '  ' + $plugin)
[IO.File]::WriteAllText("$project/build.gradle",$base)
$report = [ordered]@{
  input=$inputInfo; environment=Read-VerificationEnvironment $project $Offline.IsPresent; plugin=$plugin
  dependency=$Dependency; configuration=$Configuration; examples=$Examples.IsPresent
  steps=[ordered]@{}; observations=@()
}

function Invoke-DependencyCheck([string]$Name,[string[]]$Tasks,[string]$ExpectedError) {
  Write-Host $Name
  $log = "$record/$Name.log"
  $failed = $false
  try { Invoke-VerificationGradle $project $log $Tasks -Offline:$Offline }
  catch { if (!$ExpectedError) { throw }; $failed=$true }
  if ($ExpectedError -and (!$failed -or !(Select-String -LiteralPath $log -Pattern $ExpectedError))) {
    throw "未复现 $Name 的预期差异，见 $log"
  }
  $report.steps[$Name] = @{ arguments=$Tasks; expectedError=$ExpectedError; log="$Name.log"; failureObserved=$failed }
  if ('projectHealth' -in $Tasks) {
    $lines = Get-Content -LiteralPath $log
    $position = [Array]::IndexOf($lines,'> Task :projectHealth')
    if ($position -lt 0) { throw "未执行 projectHealth，见 $log" }
    $lines | Select-Object -Skip $position | Set-Content -LiteralPath "$record/$Name-advice.txt"
  }
  $report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$record/report.json"
}

$engine = @('dependencyInsight','--configuration','testRuntimeClasspath','--dependency','junit-jupiter-engine')
Invoke-DependencyCheck 'health' @('projectHealth','--rerun')
Invoke-DependencyCheck 'insight' @('dependencyInsight','--configuration',$Configuration,'--dependency',$Dependency)
if ($Examples) {
  Invoke-DependencyCheck 'loader' @('dependencyInsight','--configuration','compileClasspath','--dependency','net.neoforged.fancymodloader:loader')
  Invoke-DependencyCheck 'engine' ($engine+@('test','--rerun'))
  $apiOnly = $base.Replace("testImplementation 'org.junit.jupiter:junit-jupiter'", "testImplementation 'org.junit.jupiter:junit-jupiter-api'")
  if ($base -eq $apiOnly) { throw '当前依赖与 JUnit 对照前提不符' }
  [IO.File]::WriteAllText("$project/build.gradle",$apiOnly)
  Invoke-DependencyCheck 'no-engine' ($engine+@('test','--rerun','--stacktrace')) 'without at least one TestEngine'
  [IO.File]::WriteAllText("$project/build.gradle",$base)
  Invoke-DependencyCheck 'restored' @('test','--rerun')
  $report.observations += '保留 JUnit 聚合依赖。仅保留 API 时缺少测试引擎，恢复后测试执行。'
  Add-Content -LiteralPath "$project/build.gradle" -Value "apply from: 'tools/diagnostics/dependency/example.gradle'"
  Invoke-DependencyCheck 'unused' @('projectHealth','--rerun','test','--rerun')
  Invoke-DependencyCheck 'unused-without' @('test','--rerun','-PomitMath')
  Invoke-DependencyCheck 'math-path' @('dependencyInsight','--configuration','runtimeClasspath','--dependency','commons-math3')
  $dest = "$project/src/main/java/io/github/hexlinepusher/newhorizons_core/DynamicCalculation.java"
  $fixtures = "$project/tools/diagnostics/dependency"
  Copy-Item -LiteralPath "$fixtures/DynamicCalculation.java" -Destination $dest
  Invoke-DependencyCheck 'reflection' @('projectHealth','--rerun','runCalculation')
  Invoke-DependencyCheck 'missing-reflection' @('runCalculation','-PomitMath') 'ClassNotFoundException: org.apache.commons.math3.util.FastMath'
  Copy-Item -LiteralPath "$fixtures/DirectCalculation.java" -Destination "$project/src/main/java/io/github/hexlinepusher/newhorizons_core/DirectCalculation.java"
  Invoke-DependencyCheck 'direct' @('projectHealth','--rerun','runCalculation','-Pdirect')
  foreach ($name in 'unused','reflection') {
    if (!(Select-String -LiteralPath "$record/$name-advice.txt" -Pattern 'commons-math3:3.6.1')) { throw "未看到 $name 的依赖建议" }
  }
  foreach ($name in 'reflection','direct') {
    if (!(Select-String -LiteralPath "$record/$name.log" -SimpleMatch 'PROBE_RESULT=42')) { throw "调用结果不符 $name" }
  }
  if (Select-String -LiteralPath "$record/direct-advice.txt" -Pattern 'commons-math3:3.6.1') { throw '直接引用仍出现删除建议，请复核' }
  $report.observations += '样例中未调用 Commons Math 时，移除后原测试仍通过。动态加载时仍有删除建议，实际移除后 FastMath 加载失败。直接引用后提示消失。'
  $report.observations += '候选库需另查服务发现、事件回调、运行时引擎和对应配置。正式工程依赖未改动。'
  $report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$record/report.json"
  $report.observations | Out-Host
}
