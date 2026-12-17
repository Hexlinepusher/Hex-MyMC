#requires -Version 7.4
[CmdletBinding()]
param(
  [Parameter(Mandatory)][ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{8}$')][string]$BuildRun,
  [switch]$Offline
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../Workspace.ps1"
. "$PSScriptRoot/../Steps.ps1"
. "$PSScriptRoot/../Results.ps1"

$records = Join-Path $env:LOCALAPPDATA 'Hex-MyMC/acceptance/records'
$source = Get-RecordedRun $records $BuildRun
if ($source.mode -ne 'Candidate' -or !$source.artifact -or $source.artifact.buildRun -cne $BuildRun) {
  throw '需要正式候选的原始构建轮次'
}
$dir = Join-Path $records $BuildRun
Assert-RecordEvidence $source $dir
$original = Join-Path $dir 'candidate.jar'
$root = New-VerificationDirectory 'candidate-checks'
$altered = Join-Path $root.work 'different.jar'
Copy-Item -LiteralPath $original -Destination $altered
$jar = [IO.Compression.ZipFile]::Open($altered,'Update')
try { [void]$jar.CreateEntry('test-only/same-version.txt') } finally { $jar.Dispose() }
$ids = [ordered]@{}
$tool = "$PSScriptRoot/../Invoke-Acceptance.ps1"

function Assert-CandidateStep($Run,[string]$Name,[string]$State) {
  $match = @($Run.checks | Where-Object { $_.id -ceq $Name -and $_.status -ceq $State })
  if ($match.Count -ne 1) { throw "轮次 $($Run.id) 未得到 $Name $State" }
}

foreach ($case in 'mismatch','missing','unlinked','original') {
  $options = @{ Mode='Candidate'; Offline=$Offline; PassThru=$true; CandidateJar=$original; Purpose="已有成品对照 $case" }
  if ($case -in 'mismatch','original') { $options.BuildRun = $BuildRun }
  if ($case -eq 'mismatch') { $options.CandidateJar = $altered }
  if ($case -eq 'unlinked') { $options.ProbeWithoutBuild = $true }
  $r = & $tool @options
  $ids[$case] = $r.id
  $ids | ConvertTo-Json | Set-Content -LiteralPath "$($root.record)/checks.json"
  if ($r.status -eq '通过' -or $LASTEXITCODE -eq 0) { throw '未做联机和画面确认时不能整轮通过' }
  $current = "$records/$($r.id)"
  Assert-RecordEvidence (Get-RecordedRun $records $r.id) $current
  Assert-AcceptanceController $r
  $proof = Get-Content -LiteralPath "$current/source-check.json" -Raw | ConvertFrom-Json -AsHashtable
  $generation = $r.checks | Where-Object id -eq 'generation'
  if ($generation.evidence -cne 'source-check.json' -or $proof.actualSha256 -cne $r.artifact.sha256 -or
      $proof.expectedSha256 -cne $(if ($case -in 'original','mismatch') { $source.artifact.sha256 } else { $null })) {
    throw "成品来源或证据引用不符 $case"
  }
  if ($case -eq 'mismatch') {
    Assert-CandidateStep $r 'generation' '失败'
    if ($r.commands.Count -or ($r.checks.detail -join ' ') -notmatch 'SHA-256') { throw '错包未及时中止' }
    $broken = Get-RecordedRun $records $r.id
    ($broken.checks | Where-Object id -eq 'generation').evidence = 'generation.tsv'
    $rejected = $false
    try { Assert-RecordEvidence $broken $current }
    catch { if ($_.Exception.Message -notmatch 'generation.tsv') { throw }; $rejected=$true }
    if (!$rejected) { throw '未拒绝指向缺失文件的证据' }
    continue
  }
  Assert-CandidateStep $r 'archive' '通过'
  if ((Select-String -LiteralPath "$records/$($r.id)/build.log" -Pattern '^> Task :jar(?:\s|$)') -or
      $r.artifact.sha256 -cne $source.artifact.sha256) { throw '原件不符或发生重新打包' }
  if ($case -eq 'original') {
    foreach ($step in 'generation','quality','development') { Assert-CandidateStep $r $step '通过' }
    if ($r.input.source -cne $source.input.source -or $r.input.inputs -cne $source.input.inputs -or
        $r.evidence['source.zip'] -cne $source.evidence['source.zip']) { throw '旧包构建输入发生替换' }
    $restored = "$($root.work)/restored"
    & "$PSScriptRoot/../Get-AcceptanceRecord.ps1" -Id $r.id -RestoreTo $restored | Out-Null
    $inventory = Get-Content -LiteralPath "$dir/inputs.json" -Raw | ConvertFrom-Json -AsHashtable
    foreach ($name in $r.controller.Keys) {
      if ((Get-FileHash -LiteralPath "$restored/controller/$name").Hash -cne (Get-FileHash -LiteralPath "$PSScriptRoot/../$name").Hash) {
        throw "本次执行脚本未恢复 $name"
      }
      $path = "tools/acceptance/$name"
      if ($inventory.Contains($path) -and (Get-FileHash -LiteralPath "$restored/project/$path").Hash -cne $inventory[$path]) {
        throw "旧包构建脚本被覆盖 $name"
      }
    }
    Add-Content -LiteralPath "$restored/controller/Results.ps1" -Value ' '
    $rejected = $false
    try { Assert-AcceptanceController $r "$restored/controller" }
    catch { if ($_.Exception.Message -notmatch 'Results.ps1') { throw }; $rejected=$true }
    if (!$rejected) { throw '版本改变后继续使用了旧验收脚本' }
  } else {
    Assert-CandidateStep $r 'generation' '受阻'
    if ($r.status -ne '受阻') { throw '缺原构建依据须保持受阻' }
  }
  if ($case -eq 'missing') {
    Assert-CandidateStep $r 'probe' '未完成'
  } else {
    Assert-CandidateStep $r 'probe' '通过'
    if ($r.loaded -cnotcontains "PROBE_VERSION=$($source.artifact.version)") { throw '游戏内版本与预期不符' }
  }
}
Write-Host "同版本错包、缺依据、可信旧包加载、原包及记录对照通过 $($root.record)"
