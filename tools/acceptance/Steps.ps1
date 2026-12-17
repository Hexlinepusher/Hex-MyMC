#requires -Version 7.4
. "$PSScriptRoot/Evidence.ps1"

function New-RunPlan {
  param([string]$Catalog,[string[]]$Required,[string[]]$Optional,[switch]$Existing)
  $environments = Get-Content -LiteralPath $Catalog -Raw | ConvertFrom-Json -AsHashtable
  foreach ($environment in $environments.Keys) {
    foreach ($case in $environments[$environment]) {
      if ($case.scenario -notin ($Required + $Optional)) { continue }
      if ($Existing -and $environment -eq 'junit' -and $case.scenario -ne 'archive') { continue }
      $case.environment = $environment
      $case.required = ($case.scenario -in $Required) -and ($case['requiredInGame'] -ne $false)
      if (!$case['countExpected']) { $case.countExpected = 1 }
      $case
    }
  }
}

function Invoke-RecordedStep {
  param($Run,[string]$Name,[string]$Evidence,[scriptblock]$Action)
  $required = $Name -in $Run.required
  $start = [DateTime]::UtcNow.ToString('o')
  $first = $Run.checks.Count
  try {
    & $Action
    $details = @($Run.checks | Select-Object -Skip $first | Where-Object { ($_.required -or !$required) -and $_.status -ne '通过' })
    $status = if (!$required -and $details.Count) { $details[0].status } elseif ($details.Count) { Get-AcceptanceConclusion $details } else { '通过' }
    $detail = if ($details.Count) { '详见逐项结果' } else { '已执行' }
  } catch {
    $status = if ($_.Exception -is [System.IO.FileNotFoundException] -or $_.Exception -is [System.InvalidOperationException] -and $_.Exception.Data['blocked']) { '受阻' } else { '失败' }
    $detail = $_.Exception.Message
  }
  $Run.steps[$Name] = @{ startedUtc = $start; endedUtc = [DateTime]::UtcNow.ToString('o') }
  $Run.checks += New-CaseResult $Name $required $status $detail $Evidence
}

function Stop-BlockedCheck([string]$Reason) {
  $exception = [System.InvalidOperationException]::new($Reason)
  $exception.Data['blocked'] = $true
  throw $exception
}

function Invoke-RecordedGradle {
  param($Run,[string]$Project,[string]$Log,[string[]]$Tasks,[string]$Wrapper = "$Project/gradlew.bat")
  $command = [ordered]@{ arguments = $Tasks; log = (Split-Path -Leaf $Log); exit = $null }
  $Run.commands += $command
  try {
    Invoke-VerificationGradle $Project $Log $Tasks -Offline:$Run.environment.offline -Wrapper $Wrapper
    $command.exit = 0
  } catch {
    $command.exit = $LASTEXITCODE
    throw
  }
}

function Copy-TestReport {
  param($Run,[string]$Folder,[string]$Origin,[string]$Record,[string]$Environment,[datetime]$Started)
  $target = Join-Path $Record $Folder
  [void][IO.Directory]::CreateDirectory($target)
  if (Test-Path -LiteralPath $Origin) {
    Get-ChildItem -LiteralPath $Origin -File |
      Where-Object { $_.Extension -in '.xml','.tsv','.txt' } | Copy-Item -Destination $target
  }
  if ($Environment -ne 'junit' -and !(Test-Path -LiteralPath "$target/registered.tsv")) {
    $Run.checks += New-CaseResult "$Environment.registration" ($Environment -in $Run.required) '失败' '缺少实际注册信息' $Folder
  }
  if (Test-Path -LiteralPath "$target/optional-conflicts.txt") {
    $detail = Get-Content -LiteralPath "$target/optional-conflicts.txt" -Raw
    $Run.checks += New-CaseResult "$Environment.optional" $false '失败' $detail "$Folder/optional-conflicts.txt"
  }
  $Run.checks += @(Read-TestResults $Run.cases $Environment $Record $Folder $Started)
}

function Invoke-LocalBuild {
  param($Run,[string]$Project,[string]$Record)
  $tasks = @('test','--rerun')
  if ('quality' -in ($Run.required + $Run.optional)) {
    $tasks = @('build','test','--rerun')
  } else {
    foreach ($case in $Run.cases) {
      if ($case.environment -eq 'junit') { $tasks += @('--tests',$case.source) }
    }
  }
  $start = [datetime]::UtcNow
  try { Invoke-RecordedGradle $Run $Project "$Record/build.log" $tasks }
  finally {
    Copy-TestReport $Run 'junit' "$Project/build/test-results/test" $Record 'junit' $start
    if (Test-Path -LiteralPath "$Project/build/reports/pmd") {
      Copy-Item -LiteralPath "$Project/build/reports/pmd" -Destination "$Record/pmd" -Recurse
    }
    if (Test-Path -LiteralPath "$Project/build/verification/archive.tsv") {
      Copy-Item -LiteralPath "$Project/build/verification/archive.tsv" -Destination $Record
    }
    $files = @(Get-ChildItem -LiteralPath "$Project/build/libs" -File -Filter '*.jar' -ErrorAction SilentlyContinue)
    if ($files.Count -eq 1) {
      Copy-Item -LiteralPath $files[0].FullName -Destination "$Record/candidate.jar"
      $Run.artifact = [ordered]@{
        name = $files[0].Name; sha256 = (Get-FileHash -LiteralPath "$Record/candidate.jar").Hash
        version = $Run.environment.mod_version; buildRun = $Run.id
      }
    }
  }
  if (!$Run.artifact) { throw '构建输出中找不到唯一的 JAR' }
}

function Invoke-DevelopmentTests {
  param($Run,[string]$Project,[string]$Record)
  $server = "$Project/run/gameTestServer"
  Export-GameTestPlan $Run.cases 'development' $server
  $start = [datetime]::UtcNow
  try { Invoke-RecordedGradle $Run $Project "$Record/development.log" @('runGameTestServer') }
  finally {
    Copy-TestReport $Run 'development' "$server/reports" $Record 'development' $start
    Copy-Item -LiteralPath "$server/expected.tsv" -Destination "$Record/development"
  }
}

function Read-VerificationEnvironment {
  param([string]$Project,[bool]$Offline)
  $java = Get-VerificationJava
  $props = Get-Content -LiteralPath "$Project/gradle.properties" -Raw | ConvertFrom-StringData
  $wrapper = Get-Content -LiteralPath "$Project/gradle/wrapper/gradle-wrapper.properties" -Raw
  return [ordered]@{
    java = $java.version
    javaBinary = (Get-FileHash -LiteralPath "$($java.home)/bin/java.exe").Hash
    os = [Environment]::OSVersion.VersionString
    architecture = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    powershell = $PSVersionTable.PSVersion.ToString()
    gradle = [regex]::Match($wrapper,'gradle-(\d+(?:\.\d+)+)-bin').Groups[1].Value
    mod_version = $props.mod_version
    minecraft = $props.minecraft_version
    neoforge = $props.neo_version
    jvm = $props['org.gradle.jvmargs']
    offline = $Offline
    cache = 'no-build-cache'
  }
}

function Import-LocalChecks {
  param($Run,$Source,[string]$Directory,[string]$Record)
  if ($Source.mode -ne 'Local' -or $Source.status -ne '通过' -or $Source.preview -or $Source.reused) {
    throw '只能复用实测通过的局部轮次'
  }
  Assert-RecordEvidence $Source $Directory
  if ($Run.input.inputs -ne $Source.input.inputs -or
      (ConvertTo-Json $Run.environment -Compress) -cne (ConvertTo-Json $Source.environment -Compress) -or
      (ConvertTo-Json $Run.cases -Depth 6 -Compress) -cne (ConvertTo-Json $Source.cases -Depth 6 -Compress) -or
      ($Run.required -join '|') -cne ($Source.required -join '|') -or
      ($Run.optional -join '|') -cne ($Source.optional -join '|')) {
    throw '判据、输入、场景或运行环境有变化，必须实测'
  }
  $Run.reused = $Source.id
  $Run.checks = $Source.checks
  foreach ($check in $Run.checks) {
    if ($check.evidence) { $check.evidence = "../$($Source.id)/$($check.evidence)" }
  }
  $Run.artifact = $Source.artifact
  if ($Source.artifact) { Copy-Item -LiteralPath "$Directory/candidate.jar" -Destination $Record }
}
