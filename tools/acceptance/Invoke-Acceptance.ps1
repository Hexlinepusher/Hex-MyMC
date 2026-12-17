#requires -Version 7.4
[CmdletBinding()]
param(
  [ValidateSet('Local','Retest','Candidate')][string]$Mode = 'Local',
  [ValidateSet('archive','quality','development')][string[]]$Scenario = @('archive'),
  [ValidateSet('development')][string[]]$Optional = @(),
  [string]$Purpose = '检查模组构建与加载',
  [string[]]$Outside = @(),
  [string]$From,
  [string]$Reuse,
  [ValidateSet('Paper','MissingProvider','StaleCache','MissingResource','MissingArchive','Borrowed')][string]$RecipeFixture,
  [string]$CandidateJar,
  [string]$BuildRun,
  [switch]$ProbeWithoutBuild,
  [switch]$PassThru,
  [switch]$IncludeActions,
  [switch]$Preview,
  [switch]$Offline
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/Workspace.ps1"
. "$PSScriptRoot/Results.ps1"
. "$PSScriptRoot/Steps.ps1"
. "$PSScriptRoot/Candidate.ps1"
. "$PSScriptRoot/Standalone.ps1"
. "$PSScriptRoot/tests/Fixtures.ps1"

$root = (Resolve-Path "$PSScriptRoot/../..").Path
$records = Join-Path $env:LOCALAPPDATA 'Hex-MyMC/acceptance/records'
$previous = $null
$required = @($Scenario | Select-Object -Unique)
if ($Mode -eq 'Retest') {
  if (!$From -or $Reuse) { throw '复测必须指定 -From 原轮次并取得新报告' }
  $previous = Get-RecordedRun $records $From
  Assert-RecordEvidence $previous "$records/$From"
  $required = @($previous.required)
  if ($PSBoundParameters.ContainsKey('Scenario')) { $required = @(($required + $Scenario) | Select-Object -Unique) }
  $Optional = @($previous.optional | Where-Object { $_ -notin $required })
  if (!$PSBoundParameters.ContainsKey('Purpose')) { $Purpose = "复测 $From　$($previous.purpose)" }
  if (!$PSBoundParameters.ContainsKey('Outside')) { $Outside = @($previous.outside) }
} elseif ($From) { throw '只有复测可以指定 -From' }
if ($Mode -eq 'Candidate') {
  $required = @('generation','archive','quality','development','probe','multiplayer','display')
  $Optional = @()
}
if ($RecipeFixture) {
  if ($Mode -eq 'Candidate' -or $CandidateJar -or $Reuse) { throw '配方回归与正式候选须分开运行' }
  if ($previous -and !$previous['fixture']) { throw '原轮次没有配方样例' }
  $required = @('generation','archive','probe','paper')
  if ($previous) { $required += @($previous.required | Where-Object { $_ -notin $required }) }
  if ($PSBoundParameters.ContainsKey('Scenario')) { $required += @($Scenario | Where-Object { $_ -notin $required }) }
  $Optional = @()
} elseif ($previous -and $previous['fixture']) {
  throw '复测样例须指定 -RecipeFixture 修复后的输入'
}
if ($Reuse -and ($Mode -ne 'Local' -or $Preview)) { throw '仅实际局部验收可以复用结果' }
if ($CandidateJar -and $Mode -eq 'Local') { throw '指定已有 JAR 时使用 -Mode Candidate' }
if ($CandidateJar -and 'generation' -notin $required) { throw '复核已有成品需要候选版本的原场景' }
if ($ProbeWithoutBuild -and (!$CandidateJar -or $BuildRun)) { throw '仅在明确指定可信 JAR 且未提供原构建轮次时使用 -ProbeWithoutBuild' }
if ($BuildRun -and !$CandidateJar) { throw '指定构建轮次时需要 -CandidateJar' }
if ('quality' -in $required -and 'archive' -notin $required) { $required += 'archive' }
if (@($Optional | Where-Object { $_ -in $required }).Count) { throw '同一场景不可同时设为必需和可选' }
$all = @('generation','archive','quality','development','probe','multiplayer','display')
$chosen = @($required + $Optional)
$outsideItems = @(($Outside + $all) | Where-Object { $_ -and $_ -notin $chosen } | Select-Object -Unique)
$folder = New-VerificationDirectory
$record = $folder.record
$project = Join-Path $folder.work 'project'
$run = [ordered]@{
  format = 2; controller = Save-AcceptanceController $record
  id = $folder.id; startedUtc = [datetime]::UtcNow.ToString('o'); mode = $Mode
  purpose = $Purpose; required = $required; optional = $Optional; outside = $outsideItems
  probeWithoutBuild = $ProbeWithoutBuild.IsPresent
  fixture = $RecipeFixture; preview = $Preview.IsPresent; from = $From; reused = $null
  input = $null; environment = $null; artifact = $null; cases = @()
  steps = [ordered]@{}; commands = @(); checks = @(); status = '未完成'; evidence = @{}
}
Write-Host "轮次 $($run.id)　$Purpose"
Write-Host "必需 $($required -join '、')　可选 $($Optional -join '、')　范围外 $($outsideItems -join '、')"
try {
  if ($CandidateJar -and !$Preview) {
    Invoke-RecordedStep $run 'generation' 'source-check.json' {
      try { Initialize-ExistingArchive $run $CandidateJar $BuildRun $records $record }
      catch { $run.sourceCheck.detail = $_.Exception.Message; throw }
      finally { $run.sourceCheck | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath "$record/source-check.json" }
    }
  }
  if (!$run.input) { $run.input = Save-VerificationInputs $root $record }
  Restore-VerificationInputs $record $project -FreshGeneration:('generation' -in $chosen -and !$CandidateJar)
  $run.environment = Read-VerificationEnvironment $project $Offline.IsPresent
  $run.cases = @(New-RunPlan "$project/tools/acceptance/cases.json" $required $Optional -Existing:([bool]$CandidateJar -and (!$run.artifact -or !$run.artifact.version)))
  ConvertTo-Json -InputObject $run.cases -Depth 6 | Set-Content -LiteralPath "$record/cases.json"
  $run.checks += @(Get-CaseConflicts $run.cases)
  if ($previous) {
    $run.checks += @(Get-RetestGaps $previous.cases $run.cases)
  }
  if (!$Preview -and !@($run.checks | Where-Object { $_.required -and $_.status -eq '失败' }).Count) {
    if ($Reuse) {
      Import-LocalChecks $run (Get-RecordedRun $records $Reuse) "$records/$Reuse" $record
    } else {
      if ('generation' -in $chosen -and !$CandidateJar) {
        Invoke-RecordedStep $run 'generation' 'generated.json' { Invoke-DataGeneration $run $project $record }
      }
      $canBuild = !@($run.checks | Where-Object { $_.required -and $_.status -ne '通过' }).Count
      if ('archive' -in $chosen -and ($canBuild -or ($CandidateJar -and $run.artifact))) {
        Invoke-RecordedStep $run 'archive' 'build.log' {
          if ($CandidateJar) { Invoke-ArchiveVerification $run $project $record }
          else { Invoke-LocalBuild $run $project $record }
        }
        if ('quality' -in $chosen -and $canBuild) {
          $result = $run.checks | Where-Object { $_.id -eq 'archive' }
          $run.checks += New-CaseResult 'quality' $true $result.status '构建、Spotless、PMD 与全部 JUnit' 'build.log'
        }
      }
      if ('development' -in $chosen -and $canBuild) {
        Invoke-RecordedStep $run 'development' 'development.log' { Invoke-DevelopmentTests $run $project $record }
      }
      $unlinked = $ProbeWithoutBuild -and $run.artifact -and
        @($run.checks | Where-Object { $_.id -eq 'generation' -and $_.status -eq '受阻' }).Count
      if ('probe' -in $chosen -and $run.artifact -and ($canBuild -or $unlinked) -and
          @($run.checks | Where-Object { $_.id -eq 'archive' -and $_.status -eq '通过' }).Count) {
        Invoke-RecordedStep $run 'probe' 'probe.log' { Invoke-CandidateProbe $run $project $record }
        if ($RecipeFixture) {
          $result = $run.checks | Where-Object { $_.id -eq 'probe' }
          $run.checks += New-CaseResult 'paper' $true $result.status '羽毛制纸的资源提供方、配方 ID 与实际产量' 'probe.log'
        }
      }
    }
  }
} catch {
  $status = if (!$run.environment) { '受阻' } else { '失败' }
  $run.checks += New-CaseResult 'preparation' $true $status $_.Exception.Message 'error.txt'
  $_.ScriptStackTrace | Set-Content -LiteralPath "$record/error.txt"
} finally {
  if ('multiplayer' -in $chosen -and !$Preview -and !$ProbeWithoutBuild -and $run.environment -and
      @($run.checks | Where-Object { $_.id -eq 'probe' -and $_.status -eq '通过' }).Count) {
    $version = $run.environment.neoforge
    $standalone = Join-Path $env:LOCALAPPDATA "Hex-MyMC/acceptance/standalone/$version"
    $missing = @(Get-StandaloneBlockers $standalone $version)
    if ($missing.Count) {
      $run.checks += New-CaseResult 'multiplayer' $true '受阻' ($missing -join '，') ''
    }
  }
  foreach ($scene in $chosen) {
    if (!@($run.checks | Where-Object { $_.id -eq $scene }).Count) {
      $reason = if ($Preview) { '预演，未运行' } else { '尚未执行，见前置检查或场景要求' }
      $run.checks += New-CaseResult $scene ($scene -in $required) '未完成' $reason ''
    }
  }
  if ($previous) {
    $run.comparison = @(Get-RunComparison $previous $run)
    ConvertTo-Json -InputObject $run.comparison -Depth 5 | Set-Content -LiteralPath "$record/comparison.json"
  }
  if ($IncludeActions -and $run.input) {
    try { $remote = & "$PSScriptRoot/Get-ModWorkflow.ps1" -Commit $run.input.commit }
    catch { $remote = @{ status='查询受阻'; commit=$run.input.commit; reason=$_.Exception.Message } | ConvertTo-Json }
    $remote | Set-Content -LiteralPath "$record/actions.json"
    $run.actions = ($remote | ConvertFrom-Json -AsHashtable).status
    Write-Host "远端结果 $($run.actions)，只对应提交 $($run.input.commit)"
  }
  try { Assert-AcceptanceController $run }
  catch { $run.checks += New-CaseResult 'controller' $true '失败' $_.Exception.Message 'controller' }
  Save-AcceptanceRun $run $record
}
if ($PassThru) { Write-Output $run }
if ($run.status -ne '通过') { exit 1 }
exit 0
