#requires -Version 7.4

function Save-AcceptanceController([string]$Record) {
  $files = [ordered]@{}
  foreach ($name in 'Invoke-Acceptance.ps1','Workspace.ps1','Steps.ps1','Evidence.ps1','Candidate.ps1','Results.ps1',
      'Standalone.ps1','Invoke-Standalone.ps1','Get-AcceptanceRecord.ps1','Get-ModWorkflow.ps1','tests/Fixtures.ps1') {
    $path = Join-Path "$Record/controller" $name
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    Copy-Item -LiteralPath "$PSScriptRoot/$name" -Destination $path
    $files[$name] = (Get-FileHash -LiteralPath $path).Hash
  }
  return $files
}

function Assert-AcceptanceController($Run,[string]$Directory = $PSScriptRoot) {
  if (!$Run['controller'] -or !$Run.controller.Count) { throw '旧记录未单独留存验收脚本，请另开候选轮次' }
  foreach ($name in $Run.controller.Keys) {
    if ($name -cnotmatch '^(tests/)?[A-Za-z-]+\.ps1$' -or
        (Get-FileHash -LiteralPath "$Directory/$name").Hash -cne $Run.controller[$name]) {
      throw "验收脚本已改变 $name，请使用该轮 controller 中的脚本或另开候选轮次"
    }
  }
}

function Get-RecordHashes([string]$Record) {
  $hashes = [ordered]@{}
  Get-ChildItem -LiteralPath $Record -Recurse -File | Sort-Object FullName | ForEach-Object {
    $relative = [IO.Path]::GetRelativePath($Record,$_.FullName).Replace('\','/')
    if ($relative -cne 'run.json') {
      $hashes[$relative] = (Get-FileHash -LiteralPath $_.FullName).Hash
    }
  }
  return $hashes
}

function Test-ListedEvidence($Hashes,[string]$Name) {
  if (!$Name -or $Name -match '(^/|:|\\|(^|/)\.{1,2}(/|$))') { return $false }
  if ($Hashes.Contains($Name)) { return $true }
  foreach ($key in $Hashes.Keys) {
    if ($key.StartsWith("$Name/",[StringComparison]::Ordinal)) { return $true }
  }
  return $false
}

function Complete-CheckEvidence($Run,[string]$Record) {
  if ($Run.reused) { return }
  $missing = @()
  foreach ($check in $Run.checks) {
    if (!$check.evidence -and $check.status -ne '通过') { continue }
    if ($check.evidence) {
      $path = Join-Path $Record $check.evidence
      if ((Test-Path -LiteralPath $path -PathType Leaf) -or
          ((Test-Path -LiteralPath $path -PathType Container) -and
          (Get-ChildItem -LiteralPath $path -Recurse -File | Select-Object -First 1))) { continue }
    }
    $missing += [ordered]@{ id=$check.id; missing=$check.evidence; detail=$check.detail }
    if ($check.status -eq '通过') {
      $check.status = '失败'
      $check.detail = "缺少通过依据 $($check.evidence)"
    }
    $check.evidence = 'missing-evidence.json'
  }
  if ($missing.Count) { ConvertTo-Json -InputObject $missing -Depth 6 | Set-Content -LiteralPath "$Record/missing-evidence.json" }
}

function Assert-RecordEvidence {
  param($Run,[string]$Directory,[switch]$ReadLegacy)
  if (!$Run.evidence -or !$Run.evidence.Count) { throw '原轮次没有可校验的证据' }
  $hashes = Get-RecordHashes $Directory
  foreach ($name in $Run.evidence.Keys) {
    if ($hashes[$name] -cne $Run.evidence[$name]) { throw "原轮次证据缺失或已改变 $name" }
  }
  if ($Run['format'] -ge 2) {
    Assert-AcceptanceController $Run "$Directory/controller"
    foreach ($name in $Run.controller.Keys) {
      if ($Run.evidence["controller/$name"] -cne $Run.controller[$name]) { throw "验收脚本缺少指纹 $name" }
    }
    if (!$Run.evidence['summary.txt']) { throw '摘要未列入校验' }
  }
  if ($Run.reused) {
    $records = Split-Path -Parent $Directory
    $origin = Get-RecordedRun $records $Run.reused
    if ($origin.reused -or $origin.id -eq $Run.id) { throw '不能多次转引验收结果' }
    Assert-RecordEvidence $origin (Join-Path $records $origin.id)
  }
  foreach ($check in $Run.checks) {
    $name = $check.evidence
    if (!$name -and $check.status -ne '通过') { continue }
    $listed = $Run.evidence
    if ($Run.reused -and $name.StartsWith("../$($Run.reused)/",[StringComparison]::Ordinal)) {
      $listed = $origin.evidence
      $name = $name.Substring($Run.reused.Length + 4)
    }
    if (!(Test-ListedEvidence $listed $name)) {
      $message = "检查 $($check.id) 引用的证据未留存 $($check.evidence)"
      if ($ReadLegacy -and !$Run['format'] -and $check.status -ne '通过') { Write-Warning $message; continue }
      throw $message
    }
  }
}
