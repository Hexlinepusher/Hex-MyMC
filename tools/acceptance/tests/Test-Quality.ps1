#requires -Version 7.4
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../Workspace.ps1"

$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$run = New-VerificationDirectory 'quality'
$record = $run.record
$project = "$($run.work)/project"
Write-Host "质量回归记录 $record"
Save-VerificationInputs $root $record | ConvertTo-Json -Depth 6 | Set-Content "$record/source.json"
Restore-VerificationInputs $record $project
$results = [ordered]@{}

function Write-FaultInput([string]$Name,[string]$Value) {
  $file = Join-Path $project $Name
  [void][IO.Directory]::CreateDirectory((Split-Path -Parent $file))
  [IO.File]::WriteAllText($file, $Value)
}

function Confirm-QualityStep([string]$Name,[string[]]$Tasks,[string[]]$Expected = @(),[string]$Evidence) {
  $log = "$record/$Name.log"
  $failed = $false
  try { Invoke-VerificationGradle $project $log $Tasks -Offline:$Offline }
  catch { if (!$Expected.Count) { throw }; $failed = $true }
  if ($Expected.Count -and !$failed) { throw "$Name 应失败却通过" }
  $text = Get-Content -LiteralPath $log -Raw
  if ($Evidence) {
    Copy-Item -LiteralPath "$project/$Evidence" -Destination "$record/$Name.xml"
    $text += Get-Content -LiteralPath "$record/$Name.xml" -Raw
  }
  foreach ($pattern in $Expected) {
    if ($text -notmatch $pattern) { throw "$Name 未找到诊断 $pattern" }
  }
  $results[$Name] = if ($failed) { '按预期拒绝' } else { '通过' }
  $results | ConvertTo-Json | Set-Content -LiteralPath "$record/checks.json"
}

function Get-JavaFingerprints {
  return Get-ChildItem -LiteralPath "$project/src" -Recurse -Filter *.java | Sort-Object FullName | Get-FileHash | ForEach-Object Hash
}

$qualityFile = 'gradle/quality.gradle'
$rules = Get-Content -LiteralPath "$project/$qualityFile" -Raw
Write-FaultInput $qualityFile ($rules.Replace('version: project.mod_version', "version: project.findProperty('faultVersion') ?: project.mod_version"))
Add-Content -LiteralPath "$project/build.gradle" -Value "tasks.named('processResources') { exclude 'ignored-fixture.txt' }"
$report = 'build/test-results/test/TEST-io.github.hexlinepusher.newhorizons_core.ModArchiveTest.xml'
$before = @(Get-JavaFingerprints)
Confirm-QualityStep 'control' @('build')
if (Compare-Object $before @(Get-JavaFingerprints)) { throw '检查改动了源码' }
Confirm-QualityStep 'format' @('spotlessJavaApply','--rerun')
if (Compare-Object $before @(Get-JavaFingerprints)) { throw '合规源码再次整理出现变化' }
$expectedJar = (Get-ChildItem -LiteralPath "$project/build/libs" -Filter '*.jar' | Get-FileHash).Hash
Confirm-QualityStep 'version' @('test','-PfaultVersion=unexpected') @('mods.*version','unexpected') $report
Confirm-QualityStep 'restore' @('test')
Write-FaultInput 'src/generated/resources/ignored-fixture.txt' 'generated'
Confirm-QualityStep 'generated' @('test') @('生成文件未正确进入资源输出 ignored-fixture.txt') $report
if ($expectedJar -ne (Get-ChildItem -LiteralPath "$project/build/libs" -Filter '*.jar' | Get-FileHash).Hash) { throw '对照 JAR 不同' }
Write-FaultInput 'src/main/java/ExampleNullCheck.java' (@('final class ExampleNullCheck {',
  '  boolean matches(String value) {',
  '    return value != null || value.isEmpty();',
  '  }',
  '  boolean missing(String value) {',
  '    return value.equals(null);',
  '  }',
  '}') -join [char]10)
Confirm-QualityStep 'pmd' @('pmdMain') @('BrokenNullCheck','EqualsNull','ExampleNullCheck.java','beginline="3"','beginline="6"') 'build/reports/pmd/main.xml'
Write-FaultInput 'src/main/java/ExampleNullCheck.java' "final class ExampleNullCheck {}"
Write-FaultInput 'src/main/resources/META-INF/LICENSE' 'same-path'
Confirm-QualityStep 'jar-duplicate' @('jar') @('META-INF[\\/]LICENSE','LICENSE','duplicate|already|copied|copy')
Write-FaultInput 'src/main/resources/same-path.json' '{}'
Write-FaultInput 'src/generated/resources/same-path.json' '{}'
Confirm-QualityStep 'resource-duplicate' @('processResources') @('src[\\/]main[\\/]resources','src[\\/]generated[\\/]resources','same-path.json')
Get-Content -LiteralPath "$record/checks.json"
