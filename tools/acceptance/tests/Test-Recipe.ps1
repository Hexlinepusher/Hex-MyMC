#requires -Version 7.4
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
Set-StrictMode -Version Latest
$records = Join-Path $env:LOCALAPPDATA 'Hex-MyMC/acceptance/records'
$failure = $null
$checks = [ordered]@{
  MissingProvider = '未生成 paper_from_feather'
  StaleCache = '修改 data/newhorizons_core/recipe/paper_from_feather.json'
  MissingResource = '生成文件未正确进入资源输出 data/newhorizons_core/recipe/paper_from_feather.json'
  MissingArchive = '成品条目缺失或被替换 data/newhorizons_core/recipe/paper_from_feather.json'
  Borrowed = '生效配方来源错误 mod/acceptance_probe'
}
$results = [ordered]@{}
foreach ($fixture in $checks.Keys) {
  $report = & "$PSScriptRoot/../Invoke-Acceptance.ps1" -Offline:$Offline -PassThru -RecipeFixture $fixture -Purpose "羽毛制纸对照 $fixture"
  if ($LASTEXITCODE -eq 0 -or $report.status -ne '失败' -or ($report.checks.detail -join ' ') -notlike "*$($checks[$fixture])*") {
    throw "$fixture 未定位到预期故障，见 $records/$($report.id)"
  }
  $results[$fixture] = $report.id
  if ($fixture -eq 'MissingProvider') { $failure = $report.id }
}
$fixed = & "$PSScriptRoot/../Invoke-Acceptance.ps1" -Offline:$Offline -PassThru -Mode Retest -From $failure -RecipeFixture Paper -Purpose '修复生成器登记并复测羽毛制纸'
if ($LASTEXITCODE -ne 0 -or $fixed.status -ne '通过' -or $fixed.from -ne $failure -or
    $fixed.loaded -cnotcontains 'PROBE_CRAFT=newhorizons_core:paper_from_feather 2 minecraft:paper' -or
    $fixed.loaded -cnotcontains 'PROBE_RESOURCE_PACK=mod/newhorizons_core') { throw '修复后缺少成品行为依据' }
$results.Paper = $fixed.id
$results | ConvertTo-Json
