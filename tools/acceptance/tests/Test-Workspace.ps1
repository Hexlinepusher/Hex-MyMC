#requires -Version 7.4
[CmdletBinding()]
param([switch]$Build,[switch]$Offline)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../Workspace.ps1"

$root = (Resolve-Path "$PSScriptRoot/../../..").Path
$run = New-VerificationDirectory 'workspace-inputs'
$sample = "$($run.work)/sample"
$restored = "$($run.work)/restored"
$record = $run.record
Write-Host "快照对照 $record"
& git clone --quiet --local --no-hardlinks -- $root $sample
if ($LASTEXITCODE -ne 0) { throw '无法复制本地提交' }
Copy-Item -LiteralPath "$root/.gitignore" -Destination "$sample/.gitignore" -Force

function Write-SampleInput([string]$Name,[string]$Value) {
  $path = Join-Path $sample $Name
  [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
  [IO.File]::WriteAllText($path,$Value)
}

$prefix = 'src/main/resources/data/newhorizons_core/recipe'
$logRecipe = "$prefix/logs/oak.json"
$expected = @($logRecipe,"$prefix/build/birch.json","$prefix/target/oak.json","$prefix/run/spruce.json",
  'src/generated/resources/assets/newhorizons_core/models/item/logs/oak.json')
foreach ($path in $expected) { Write-SampleInput $path '{}' }
& git -C $sample add -- "$prefix/build/birch.json"
if ($LASTEXITCODE -ne 0) { throw '合法资源仍被忽略' }
Write-SampleInput "$prefix/build/birch.json" '{"changed":true}'
$many = @(foreach ($i in 1..512) {
  $path = "$prefix/crushing/long_sample_name_for_generated_recipe_$i.json"
  Write-SampleInput $path '{}'
  $path
})
$expected += $many
$ignored = @('src/generated/resources/.cache/fixture','tools/acceptance/probe/build/classes/some.bin',
  'tools/acceptance/probe/run/logs/latest.log','tools/acceptance/probe/.gradle/local.bin',
  'tools/acceptance/tests/fake.key','tools/acceptance/tests/.env.example')
foreach ($path in $ignored) { Write-SampleInput $path 'fixture' }
$before = Save-VerificationInputs $sample $record
$files = Get-Content -LiteralPath "$record/inputs.json" -Raw | ConvertFrom-Json -AsHashtable
$length = (@($files.Keys) -join ' ').Length
if ($length -le 32767) { throw '没有覆盖长参数场景' }
Restore-VerificationInputs $record $restored
foreach ($path in $expected) {
  if (!$files.Contains($path) -or (Get-FileHash -LiteralPath "$restored/$path").Hash -cne (Get-FileHash -LiteralPath "$sample/$path").Hash) {
    throw "还原遗漏或字节不符 $path"
  }
}
foreach ($path in $ignored) {
  if ($files.Contains($path) -or (Test-Path -LiteralPath "$restored/$path")) { throw "混入非构建文件 $path" }
}
foreach ($patch in 'staged.patch','unstaged.patch') {
  if (!(Select-String -LiteralPath "$record/$patch" -SimpleMatch "$prefix/build/birch.json")) { throw "缺少变更 $patch" }
}
Write-SampleInput $logRecipe '{"changed":true}'
[void][IO.Directory]::CreateDirectory("$record/changed")
$after = Save-VerificationInputs $sample "$record/changed"
if ($before.inputs -ceq $after.inputs) { throw '修改合法资源没有使旧快照失效' }

$missing = "$prefix/ignored.json"
Write-SampleInput $missing '{}'
Add-Content -LiteralPath "$sample/.git/info/exclude" -Value "/$missing"
[void][IO.Directory]::CreateDirectory("$record/incomplete")
$rejected = $false
try { Save-VerificationInputs $sample "$record/incomplete" | Out-Null }
catch {
  if (!$_.Exception.Message.Contains($missing)) { throw }
  $rejected = $true
}
if (!$rejected -or (Test-Path -LiteralPath "$record/incomplete/source.zip")) { throw '未阻止快照遗漏资源' }
if ($Build) {
  Invoke-VerificationGradle $restored "$record/jar.log" @('jar') -Offline:$Offline
  $jar = Get-Item -Path "$restored/build/libs/*.jar"
  $archive = [IO.Compression.ZipFile]::OpenRead($jar.FullName)
  try {
    foreach ($path in $expected) {
      $entry = $path -replace '^src/(main|generated)/resources/',''
      if (!$archive.GetEntry($entry)) { throw "还原后打包缺少 $entry" }
    }
  } finally { $archive.Dispose() }
}
[ordered]@{
  version=$before.commit; sampleFiles=$expected.Count; inputs=$files.Count; pathLength=$length
  before=$before.inputs; after=$after.inputs; refused=$missing; jarChecked=$Build.IsPresent
} | ConvertTo-Json | Set-Content -LiteralPath "$record/checks.json"
Get-Content -LiteralPath "$record/checks.json"
