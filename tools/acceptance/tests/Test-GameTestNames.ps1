#requires -Version 7.4
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../Workspace.ps1"

$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$run = New-VerificationDirectory 'gametest-names'
$record = $run.record
Write-Host "注册冲突与改名对照 $record"
Save-VerificationInputs $root $record | ConvertTo-Json -Depth 6 | Set-Content "$record/source.json"
foreach ($variant in 'duplicate','renamed') {
  $project = "$($run.work)/$variant"
  Restore-VerificationInputs $record $project
  $package = 'io.github.hexlinepusher.newhorizons_core.gametest'
  $folder = "$project/src/gameTest/java/$($package.Replace('.','/'))"
  $original = Get-Content -LiteralPath "$folder/CoreLoadingGameTest.java" -Raw
  $server = "$project/run/gameTestServer"
  $target = "$record/$variant"
  New-Item -ItemType Directory -Path $target,$server | Out-Null
  $methods = [ordered]@{ CoreLoadingGameTest = 'loadsCoreOnServer' }
  $methods.TinCases = if ($variant -eq 'duplicate') { 'dropsSelf' } else { 'tinBlockDropsSelf' }
  $methods.CopperCases = if ($variant -eq 'duplicate') { 'dropsSelf' } else { 'copperBlockDropsSelf' }
  $expected = foreach ($owner in $methods.Keys) {
    $method = $methods[$owner]
    $source = $original.Replace('CoreLoadingGameTest', $owner).Replace('loadsCoreOnServer',$method)
    [IO.File]::WriteAllText("$folder/$owner.java",$source)
    @('newhorizons_core:core_loading_test', $method.ToLowerInvariant(), "$package.$owner#$method", 'true') -join [char]9
  }
  $expected | Set-Content -LiteralPath "$server/expected.tsv"
  Copy-Item -LiteralPath "$server/expected.tsv" -Destination $target
  $failed = $false
  try { Invoke-VerificationGradle $project "$target/game.log" @('runGameTestServer') -Offline:$Offline }
  catch { $failed = $true }
  Copy-Item -LiteralPath "$server/reports" -Destination $target -Recurse
  if ($variant -eq 'duplicate') {
    $issues = Get-Content -LiteralPath "$target/reports/conflicts.txt" -Raw
    if (!$failed -or $issues -notmatch 'TinCases#dropsSelf' -or $issues -notmatch 'CopperCases#dropsSelf' -or
        $issues -notmatch '注册标识' -or $issues -notmatch '预期用例重名' -or (Select-String -LiteralPath "$target/game.log" -Pattern 'tests are now running')) {
      throw '注册重名未按预期在执行前拦截'
    }
  } else {
    if ($failed) { throw '消除冲突后仍然失败' }
    [xml]$report = Get-Content -LiteralPath "$target/reports/cases.xml" -Raw
    $names = @($report.SelectNodes('//testcase') | ForEach-Object { $_.GetAttribute('name') })
    if ((Compare-Object @($methods.Values | ForEach-Object { $_.ToLowerInvariant() }) $names -CaseSensitive) -or
        $report.SelectNodes('//failure|//skipped|//error').Count) { throw '改名后用例与预期不符' }
  }
  Write-Host "$variant 对照通过"
}
