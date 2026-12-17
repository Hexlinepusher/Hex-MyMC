#requires -Version 7.4

function Get-GeneratedFiles {
  param([string]$Directory)
  $files = [ordered]@{}
  if (Test-Path -LiteralPath $Directory) {
    foreach ($file in Get-ChildItem -LiteralPath $Directory -Recurse -File -Force) {
      $key = [IO.Path]::GetRelativePath($Directory,$file.FullName).Replace('\','/')
      if ($key -match '(^|/)\.cache/') { continue }
      $files[$key] = (Get-FileHash -LiteralPath $file.FullName).Hash
    }
  }
  return $files
}

function Invoke-DataGeneration {
  param($Run,[string]$Project,[string]$Record)
  $output = "$Project/src/generated/resources"
  if (Test-Path -LiteralPath $output) { throw '候选验收必须从空的生成目录和缓存开始' }
  $expected = [ordered]@{}
  $inventory = Get-Content -LiteralPath "$Record/inputs.json" -Raw | ConvertFrom-Json -AsHashtable
  $prefix = 'src/generated/resources/'
  foreach ($name in $inventory.Keys) {
    if ($name.StartsWith($prefix)) { $expected[$name.Substring($prefix.Length)] = $inventory[$name] }
  }
  if ($Run.fixture) {
    Initialize-RecipeSample $Run $Project $Record $expected
  }
  try { Invoke-RecordedGradle $Run $Project "$Record/generation.log" @('runData') }
  finally {
    if (Test-Path -LiteralPath "$Project/run/data/generation.tsv") {
      Copy-Item -LiteralPath "$Project/run/data/generation.tsv" -Destination "$Record/generation.tsv"
    }
  }
  if (!(Test-Path -LiteralPath "$Record/generation.tsv")) { throw '缺少本轮生成器查重记录' }
  $owners = [ordered]@{}
  $header = Get-Content -LiteralPath "$Record/generation.tsv" -TotalCount 1
  if ($header -cne (@('kind','path','provider') -join [char]9)) { throw '生成记录表头不符' }
  foreach ($row in Import-Csv -LiteralPath "$Record/generation.tsv" -Delimiter ([char]9)) {
    if ($row.kind -ne 'file' -or !$row.provider -or $owners.Contains($row.path)) { throw "生成来源冲突 $($row.path)" }
    $owners[$row.path] = $row.provider
  }
  $actual = Get-GeneratedFiles $output
  $paths = @(@($expected.Keys) + @($actual.Keys) + @($owners.Keys) | Sort-Object -Unique -CaseSensitive)
  $comparison = @(foreach ($path in $paths) {
    $state = if (!$actual.Contains($path)) { '缺失' }
      elseif (!$owners.Contains($path)) { '缺少来源' }
      elseif (!$expected.Contains($path)) { '新增' }
      elseif ($actual[$path] -cne $expected[$path]) { '修改' }
      else { '一致' }
    [ordered]@{ path = $path; state = $state; expected = $expected[$path]; actual = $actual[$path]; provider = $owners[$path] }
  })
  ConvertTo-Json -InputObject $comparison -Depth 6 | Set-Content -LiteralPath "$Record/generated.json"
  $Run.generatedCount = $actual.Count
  if ($Run.fixture) { Test-RecipeOutput $Run $Project $Record }
  $different = @($comparison | Where-Object { $_.state -ne '一致' })
  if ($different.Count) {
    $differences = @($different | ForEach-Object { "$($_.state) $($_.path)" })
    throw "生成结果与待交付文件不同 $($differences -join '，')"
  }
  if (!$Run.fixture -and $actual.Count) { throw '空模组规格要求零份业务数据，新增功能时先更新验收预期' }
}

function Initialize-ExistingArchive {
  param($Run,[string]$Archive,[string]$Origin,[string]$Records,[string]$Record)
  $Run.sourceCheck = [ordered]@{
    buildRun=$Origin; name=(Split-Path -Leaf $Archive); actualSha256=$null; expectedSha256=$null; detail='检查未完成'
  }
  if (!(Test-Path -LiteralPath $Archive -PathType Leaf)) { Stop-BlockedCheck '指定 JAR 不存在' }
  Copy-Item -LiteralPath $Archive -Destination "$Record/candidate.jar"
  (Get-Item -LiteralPath "$Record/candidate.jar").IsReadOnly = $true
  $Run.artifact = [ordered]@{
    name = (Split-Path -Leaf $Archive); sha256 = (Get-FileHash -LiteralPath "$Record/candidate.jar").Hash
    version = $null; buildRun = $Origin
  }
  $Run.sourceCheck.actualSha256 = $Run.artifact.sha256
  if (!$Origin) { Stop-BlockedCheck '缺少原构建轮次，无法核对包来源及生成记录' }
  $base = "$Records/$Origin"
  try { $original = Get-RecordedRun $Records $Origin }
  catch { Stop-BlockedCheck '无法读取原构建轮次' }
  if (!$original.artifact -or $original.artifact.buildRun -cne $Origin -or $original['fixture']) {
    Stop-BlockedCheck '指定记录不是该候选的原始构建'
  }
  $Run.sourceCheck.expectedSha256 = $original.artifact.sha256
  if ($original.artifact.sha256 -cne $Run.artifact.sha256) { throw '指定 JAR 与原构建的 SHA-256 不同' }
  foreach ($file in 'generation.tsv','generated.json','archive.tsv','source.zip','inputs.json','candidate.jar') {
    if (!(Test-Path -LiteralPath "$base/$file") -or !$original.evidence[$file]) { Stop-BlockedCheck "原构建缺少 $file" }
  }
  Assert-RecordEvidence $original $base
  foreach ($check in 'generation','archive','quality') {
    if (!@($original.checks | Where-Object { $_.id -eq $check -and $_.status -eq '通过' }).Count) {
      Stop-BlockedCheck "原构建缺少通过依据 $check"
    }
  }
  foreach ($file in 'generation.tsv','generated.json','archive.tsv','source.zip','inputs.json','staged.patch','unstaged.patch') {
    Copy-Item -LiteralPath "$base/$file" -Destination $Record
  }
  $Run.input = $original.input
  $Run.artifact.version = $original.artifact.version
  $Run.generatedCount = $original.generatedCount
  $Run.sourceCheck.detail = '成品指纹、原构建输入及生成记录已核实'
}

function Invoke-ArchiveVerification {
  param($Run,[string]$Project,[string]$Record)
  $tasks = @('verifyArchive','--rerun',"-PcandidateJar=$Record/candidate.jar")
  if ($Run.artifact.version) {
    $tasks += @("-PcandidateIndex=$Record/archive.tsv",'-PfullCandidate=true','spotlessJavaCheck','pmdMain','pmdTest','pmdGameTest','pmdDataGen')
  }
  $start = [datetime]::UtcNow
  try { Invoke-RecordedGradle $Run $Project "$Record/build.log" $tasks }
  finally {
    Copy-TestReport $Run 'junit' "$Project/build/test-results/verifyArchive" $Record 'junit' $start
  }
  if (Select-String -LiteralPath "$Record/build.log" -Pattern '^> Task :jar(?:\s|$)') { throw '已有 JAR 的验收错误触发了重新打包' }
  if ((Get-FileHash -LiteralPath "$Record/candidate.jar").Hash -cne $Run.artifact.sha256) { throw '验收期间 JAR 变化' }
}

function Invoke-CandidateProbe {
  param($Run,[string]$Project,[string]$Record)
  $probe = "$Project/tools/acceptance/probe"
  $server = "$probe/run/gameTestServer"
  [void][IO.Directory]::CreateDirectory("$server/mods")
  [IO.File]::WriteAllText("$server/server.properties",'')
  Export-GameTestPlan $Run.cases 'probe' $server
  Copy-Item -LiteralPath "$Record/candidate.jar" -Destination "$server/mods/candidate.jar"
  $expected = $Run.artifact
  if ($Run.probeWithoutBuild) {
    $versions = @(Get-ChildItem -LiteralPath "$Record/junit" -Filter '*.xml' -File |
      Select-String -Pattern 'ARCHIVE_VERSION=([0-9A-Za-z][0-9A-Za-z_.+-]*)\s*$' |
      ForEach-Object { $_.Matches[0].Groups[1].Value })
    if ($versions.Count -ne 1) { Stop-BlockedCheck '缺少唯一可核对的包内版本' }
    $expected.version = $versions[0]
    $expected.versionSource = '包内声明，缺少原始构建依据'
  }
  if ((Get-FileHash -LiteralPath "$server/mods/candidate.jar").Hash -cne $expected.sha256) { throw '装入测试目录的 JAR 不符' }
  $verifyPaper = 'paper' -in $Run.required
  $tasks = @('runGameTestServer',"-PcandidateHash=$($expected.sha256)","-PcandidateVersion=$($expected.version)","-Ppaper=$verifyPaper")
  $start = [datetime]::UtcNow
  try { Invoke-RecordedGradle $Run $probe "$Record/probe.log" $tasks "$Project/gradlew.bat" }
  finally {
    Copy-TestReport $Run 'probe' "$server/reports" $Record 'probe' $start
    Copy-Item -LiteralPath "$server/expected.tsv" -Destination "$Record/probe"
    if (Test-Path -LiteralPath "$Record/probe.log") {
      $Run.loaded = @(Select-String -LiteralPath "$Record/probe.log" -Pattern '^PROBE_' | ForEach-Object Line)
    }
  }
  if ($Run.loaded -cnotcontains "PROBE_SHA256=$($expected.sha256)" -or $Run.loaded -cnotcontains "PROBE_VERSION=$($expected.version)") {
    throw '缺少实际加载的版本或指纹'
  }
}
