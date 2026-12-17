#requires -Version 7.4
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../Workspace.ps1"
. "$PSScriptRoot/Fixtures.ps1"

$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$run = New-VerificationDirectory 'generator-checks'
$record = $run.record
$project = "$($run.work)/project"
Write-Host "生成查重对照 $record"
Save-VerificationInputs $root $record | ConvertTo-Json -Depth 6 | Set-Content "$record/source.json"
Restore-VerificationInputs $record $project -FreshGeneration
Install-DataFixture $project 'Single'
$results = [ordered]@{}
foreach ($variant in 'Single','Duplicate','Reversed','Conflict','Language') {
  $failure = $false
  [IO.File]::WriteAllText("$project/run/data/fixture.txt",$variant)
  try { Invoke-VerificationGradle $project "$record/$variant.log" @('runData') -Offline:$Offline }
  catch { $failure = $true }
  Copy-Item -LiteralPath "$project/run/data/generation.tsv" -Destination "$record/$variant.tsv"
  $trace = Get-Content -LiteralPath "$record/$variant.tsv" -Raw
  $criteria = switch ($variant) {
    'Single' { !$failure -and $trace -match 'models/item/tin_block.json\s+BlockStateProvider' }
    'Duplicate' { $failure -and $trace -match 'conflict\s+assets/newhorizons_core/models/item/tin_block.json\s+BlockStateProvider / ItemModelProvider' }
    'Reversed' { $failure -and $trace -match 'conflict\s+assets/newhorizons_core/models/item/tin_block.json\s+ItemModelProvider / BlockStateProvider' }
    'Conflict' { $failure -and $trace -match 'conflict\s+block.newhorizons_core.tin_block\s+NaturalMetals / Alloys' }
    'Language' {
      $language = Get-Content -LiteralPath "$project/src/generated/resources/assets/newhorizons_core/lang/zh_cn.json" -Raw | ConvertFrom-Json -AsHashtable
      !$failure -and $language['block.newhorizons_core.tin_block'] -ceq '锡块' -and $language['block.newhorizons_core.bronze_block'] -ceq '青铜块'
    }
  }
  if (!$criteria) { throw "$variant 查重结果与预期不符，见 $record" }
  $results[$variant] = if ($failure) { '按预期拦截' } else { '通过' }
  $results | ConvertTo-Json | Set-Content -LiteralPath "$record/checks.json"
}
Get-Content -LiteralPath "$record/checks.json"
