#requires -Version 7.4
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Id,
  [string]$CompareTo,
  [string]$RestoreTo
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Workspace.ps1"
. "$PSScriptRoot/Results.ps1"
. "$PSScriptRoot/Steps.ps1"
$records = Join-Path $env:LOCALAPPDATA 'Hex-MyMC/acceptance/records'
$run = Get-RecordedRun $records $Id
$dir = Join-Path $records $Id
Assert-RecordEvidence $run $dir -ReadLegacy
if ($run.artifact -and (Get-FileHash -LiteralPath "$dir/candidate.jar").Hash -cne $run.artifact.sha256) { throw 'JAR 与验收指纹不符' }
if ($RestoreTo) {
  $target = [IO.Path]::GetFullPath($RestoreTo,$PWD.Path)
  if (Test-Path -LiteralPath $target) { throw '恢复目录必须是新路径' }
  Restore-VerificationInputs $dir "$target/project"
  if ($run.artifact) {
    Copy-Item -LiteralPath "$dir/candidate.jar" -Destination "$target/candidate.jar"
    if ((Get-FileHash -LiteralPath "$target/candidate.jar").Hash -cne $run.artifact.sha256) { throw '恢复原件校验失败' }
  }
  Copy-Item -LiteralPath "$dir/run.json" -Destination $target
  if ($run['controller']) {
    Copy-Item -LiteralPath "$dir/controller" -Destination "$target/controller" -Recurse
    Assert-AcceptanceController $run "$target/controller"
  }
  if ($run.fixture) { Write-Host "还原了实验前的输入。样本改动由验收入口的 -RecipeFixture $($run.fixture) 构造。" }
}
if ($CompareTo) {
  $original = Get-RecordedRun $records $CompareTo
  $other = Join-Path $records $CompareTo
  Assert-RecordEvidence $original $other -ReadLegacy
  $before = Get-Content -LiteralPath "$other/inputs.json" -Raw | ConvertFrom-Json -AsHashtable
  $after = Get-Content -LiteralPath "$dir/inputs.json" -Raw | ConvertFrom-Json -AsHashtable
  $changes = @(foreach ($name in (@($before.Keys) + @($after.Keys) | Sort-Object -Unique -CaseSensitive)) {
    if ($before[$name] -cne $after[$name]) {
      [ordered]@{ path=$name; before=$before[$name]; after=$after[$name] }
    }
  })
  [ordered]@{
    before=$original.id; after=$run.id; beforeArtifact=$original.artifact; afterArtifact=$run.artifact
    beforeFixture=$original.fixture; afterFixture=$run.fixture
    beforeController=$original['controller']; afterController=$run['controller']
    inputs=$changes; checks=@(Get-RunComparison $original $run)
  } | ConvertTo-Json -Depth 10
} else {
  Get-Content -LiteralPath "$dir/summary.txt"
  if ($run['format'] -ge 2) { Write-Host "已核对本轮验收脚本、文件指纹和逐项引用 $dir" }
  else { Write-Host "旧记录只核对已保存的文件指纹，未单独留存验收脚本 $dir" }
}
