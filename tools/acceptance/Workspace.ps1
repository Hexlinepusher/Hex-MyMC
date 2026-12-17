#requires -Version 7.4

function New-VerificationDirectory {
  param([string]$Area = 'acceptance')
  $homePath = Join-Path $env:LOCALAPPDATA "Hex-MyMC/$Area"
  $id = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
  $record = Join-Path $homePath "records/$id"
  $work = Join-Path $homePath "work/$id"
  New-Item -ItemType Directory -Path $record, $work | Out-Null
  return [ordered]@{ id = $id; record = $record; work = $work }
}

function Get-VerificationJava {
  $options = @($env:JAVA_HOME)
  $compiler = Get-Command javac.exe -ErrorAction SilentlyContinue
  if ($compiler) { $options += Split-Path -Parent (Split-Path -Parent $compiler.Source) }
  foreach ($option in $options) {
    if (!$option -or !(Test-Path -LiteralPath "$option/bin/javac.exe")) { continue }
    $version = & "$option/bin/javac.exe" -version
    if ($version -match '^javac 21\b') {
      return [ordered]@{ home = $option; version = $version }
    }
  }
  throw '需要完整 JDK 21，请核对 JAVA_HOME 或 javac.exe'
}

function Save-VerificationInputs {
  param([string]$Root, [string]$Record)
  $scope = @('build.gradle','settings.gradle','gradle.properties','gradlew','gradlew.bat','LICENSE',
    'gradle','src','tools/acceptance','tools/diagnostics','.github/workflows/verify-mod.yml','.editorconfig',
    ':(exclude)tools/acceptance/probe/build',':(exclude)tools/acceptance/probe/run')
  foreach ($pattern in '.env','.env.*','.env/**','.env.*/**','.gradle/**','.cache/**',
    '*.key','*.pem','*.pfx','*.p12','*.jks','*.crt','*.cert','*.local','*.local.*') {
    $scope += ":(exclude,glob,icase)**/$pattern"
  }
  $paths = @(& git -C $Root -c core.quotepath=false ls-files --cached --others --exclude-standard -- $scope)
  if ($LASTEXITCODE -ne 0) { throw '无法枚举构建输入' }
  $paths = @($paths | Sort-Object -Unique -CaseSensitive)
  $included = [Collections.Generic.HashSet[string]]::new([string[]]$paths,[StringComparer]::Ordinal)
  foreach ($folder in 'src','tools/acceptance/probe/src','tools/acceptance/shared/java') {
    $sourceRoot = Join-Path $Root $folder
    if (!(Test-Path -LiteralPath $sourceRoot)) { continue }
    if ((Get-Item -LiteralPath $sourceRoot -Force).LinkType) { throw "输入含链接 $folder" }
    foreach ($entry in Get-ChildItem -LiteralPath $sourceRoot -Recurse -Force) {
      $name = [IO.Path]::GetRelativePath($Root,$entry.FullName).Replace('\','/')
      if ($entry.LinkType) { throw "输入含链接 $name" }
      if ($entry.PSIsContainer -or $name -cmatch '^src/(main|generated)/resources/(.*/)?\.cache/') { continue }
      if (!$included.Contains($name)) { throw "快照漏掉潜在构建输入 $name，请核对 Git 忽略规则和本地文件" }
    }
  }
  if (!$paths.Count) { throw '构建输入为空' }
  foreach ($name in $paths) {
    $source = Join-Path $Root $name
    if (!(Test-Path -LiteralPath $source -PathType Leaf)) { continue }
    if ((Get-Item -LiteralPath $source -Force).LinkType) { throw "输入含链接 $name" }
    if ($name -match '\.(properties|toml|ya?ml)$' -and
        (Select-String -LiteralPath $source -Pattern '(?i)^\s*(?:\w+[.\-_])?(password|access_?token|secret|api_?key)\s*[:=]\s*[^\s$]')) {
      throw "构建文件疑含本地凭据，停止保存 $name"
    }
  }
  $changes = @(& git -C $Root -c core.quotepath=false status --no-renames --porcelain=v1 --untracked-files=all -- $scope)
  if ($LASTEXITCODE -ne 0) { throw '无法取得工作区状态' }
  & git -C $Root diff --no-renames --no-ext-diff --binary --output="$Record/unstaged.patch" -- $scope
  if ($LASTEXITCODE -ne 0) { throw '无法保存本地差异' }
  & git -C $Root diff --no-renames --no-ext-diff --cached --binary --output="$Record/staged.patch" -- $scope
  if ($LASTEXITCODE -ne 0) { throw '无法保存暂存差异' }
  $archive = [IO.Compression.ZipFile]::Open("$Record/source.zip", 'Create')
  $files = [ordered]@{}
  try {
    foreach ($name in $paths) {
      $source = Join-Path $Root $name
      if (!(Test-Path -LiteralPath $source -PathType Leaf)) { continue }
      if ((Get-Item -LiteralPath $source -Force).LinkType) { throw "输入含链接 $name" }
      $files[$name] = (Get-FileHash -LiteralPath $source).Hash
      [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $source, $name)
    }
  } finally { $archive.Dispose() }
  $files | ConvertTo-Json | Set-Content -LiteralPath "$Record/inputs.json" -Encoding utf8
  $commit = & git -C $Root rev-parse --verify HEAD
  if ($LASTEXITCODE -ne 0) { throw '无法核对当前提交' }
  return [ordered]@{
    commit = $commit
    changes = $changes
    inputs = (Get-FileHash -LiteralPath "$Record/inputs.json").Hash
    source = (Get-FileHash -LiteralPath "$Record/source.zip").Hash
  }
}

function Restore-VerificationInputs {
  param([string]$Record, [string]$Destination, [switch]$FreshGeneration)
  if (Test-Path -LiteralPath $Destination) { throw "只允许还原至新目录 $Destination" }
  $files = Get-Content -LiteralPath "$Record/inputs.json" -Raw | ConvertFrom-Json -AsHashtable
  $archive = [IO.Compression.ZipFile]::OpenRead("$Record/source.zip")
  try {
    foreach ($entry in $archive.Entries) {
      $name = $entry.FullName
      if (!$files.Contains($name) -or $name -match '(^/|\\|:|(^|/)\.\.(/|$))') { throw "异常快照条目 $name" }
      if ($FreshGeneration -and $name.StartsWith('src/generated/resources/')) { continue }
      $target = Join-Path $Destination $name
      [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
      [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$target)
      if ((Get-FileHash -LiteralPath $target).Hash -ne $files[$name]) { throw "快照内容不符 $name" }
      $files.Remove($name)
    }
    foreach ($name in $files.Keys) {
      if (!$FreshGeneration -or !$name.StartsWith('src/generated/resources/')) { throw "快照漏项 $name" }
    }
  } finally { $archive.Dispose() }
}

function Invoke-VerificationGradle {
  param([string]$Project, [string]$Log, [string[]]$Tasks, [switch]$Offline, [string]$Wrapper = "$Project/gradlew.bat")
  $java = Get-VerificationJava
  $previousJava = $env:JAVA_HOME
  $PSNativeCommandUseErrorActionPreference = $false
  $options = @('--console=plain', '--no-build-cache')
  if ($Offline) { $options += '--offline' }
  Push-Location -LiteralPath $Project
  try {
    $env:JAVA_HOME = $java.home
    & $Wrapper @options @Tasks *> $Log
    $result = $LASTEXITCODE
    if ($result -ne 0) {
      Get-Content -LiteralPath $Log -Tail 14 | Out-Host
      throw "Gradle 退出码 $result，详见 $Log"
    }
  } finally {
    $env:JAVA_HOME = $previousJava
    Pop-Location
  }
}
