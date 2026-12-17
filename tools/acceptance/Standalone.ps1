#requires -Version 7.4

function Get-StandaloneBlockers {
  param([string]$Base,[string]$Version)
  $server = "$Base/server"
  if (!(Test-Path -LiteralPath "$server/libraries/net/neoforged/neoforge/$Version/win_args.txt")) { '缺少独立服务端安装' }
  if (!(Test-Path -LiteralPath "$Base/client/versions/neoforge-$Version/neoforge-$Version.json")) { '缺少独立客户端安装' }
  if (!(Test-Path -LiteralPath "$server/eula.txt") -or !(Select-String -LiteralPath "$server/eula.txt" -Pattern '^\s*eula=true\s*$')) {
    '普通服务端协议需使用者本人处理'
  }
  if (Test-Path -LiteralPath "$server/server.properties") {
    $config = @{}
    foreach ($line in Get-Content -LiteralPath "$server/server.properties") {
      if ($line -cmatch '^\s*(server-ip|server-port|online-mode|enable-rcon|enable-query)\s*=\s*(.*)$') {
        $config[$Matches[1]] = $Matches[2].Trim()
      }
    }
    if ($config['server-ip'] -ne '127.0.0.1' -or $config['server-port'] -ne '25579' -or
        $config['enable-rcon'] -ne 'false' -or $config['enable-query'] -ne 'false' -or $config['online-mode'] -ne 'true') {
      '专用服必须仅监听 127.0.0.1:25579，保持正常登录并关闭 RCON 和查询'
    }
  } else { '未找到专用服配置' }
}

function Assert-StandaloneMods([string]$Directory,[string]$Hash) {
  $mods = @(Get-ChildItem -LiteralPath "$Directory/mods" -Force -Recurse -File)
  if ($mods.Count -ne 1 -or $mods[0].FullName -ne [IO.Path]::GetFullPath("$Directory/mods/candidate.jar") -or
      $mods[0].LinkType -or (Get-FileHash -LiteralPath $mods[0].FullName).Hash -cne $Hash) {
    throw "模组文件或指纹不符 $Directory/mods"
  }
}

function Get-ScenePaper([string]$Id) {
  return 'minecraft:paper[minecraft:custom_data={nh_round:"{id}"},minecraft:custom_name=''{"text":"NH-{id}"}''] 3'.Replace('{id}',$Id)
}

function Get-SceneSetup {
  'fill -3 79 -3 3 79 4 minecraft:stone'
  'setblock 0 80 0 minecraft:chest[facing=south]'
  'execute if block 0 80 0 minecraft:chest unless data block 0 80 0 Items[0] run say NH_READY'
}

function Wait-SceneChunks($Session) {
  $end = [datetime]::UtcNow.AddSeconds(40)
  while ([datetime]::UtcNow -lt $end) {
    Send-ServerCommand $Session 'execute if loaded -3 79 -3 if loaded 3 79 -3 if loaded -3 79 4 if loaded 3 79 4 run say NH_LOADED'
    Send-ServerCommand $Session 'say NH_WAIT'
    $line = Wait-ServerText $Session '\bNH_(LOADED|WAIT)\b' 10
    if ($line.Contains('NH_LOADED')) { return }
    Start-Sleep -Milliseconds 500
  }
  throw '等待场地区块加载超时'
}

function Assert-WorldEvidence([string]$Message,[string]$Id) {
  if ($Message -notmatch '(?:^|:\s)0, 80, 0 has the following block data:' -or
      $Message -notmatch 'Slot:\s*0b\b' -or $Message -notmatch 'id:\s*"minecraft:paper"' -or
      $Message -notmatch 'count:\s*3\b' -or $Message -notmatch ('nh_round:\s*"' + [regex]::Escape($Id) + '"') -or
      [regex]::Matches($Message,'Slot:\s*\d+b').Count -ne 1) {
    throw '箱内第一个槽位应只有 3 张带本轮标记的纸'
  }
}

function Assert-StandaloneReview {
  param($Run,[string]$Id,[string]$Sha256,$Scene)
  if ($Run.id -cne $Id -or $Run.artifact.sha256 -cne $Sha256 -or $Scene.id -cne $Id -or
      $Scene.sha256 -cne $Sha256 -or $Scene.phase -cne 'reconnected') {
    throw '意见与本轮成品或已完成的重连场景不符'
  }
  foreach ($phase in 'first','reconnect') {
    if (!$Scene[$phase] -or !$Scene[$phase].clientLog -or !$Scene[$phase].clientLog.connections -or
        !$Scene[$phase].screenshotUtc -or !$Scene[$phase].joinedUtc -or !$Scene[$phase].utc) {
      throw "缺少相应阶段的客户端或截图记录 $phase"
    }
  }
  Assert-ScreenshotTime $Scene.first.screenshotUtc $Scene.startedUtc $Scene.first.joinedUtc
  Assert-ScreenshotTime $Scene.reconnect.screenshotUtc $Scene.reconnect.utc
  if ([datetime]$Scene.first.utc -lt [datetime]$Scene.first.joinedUtc -or
      [datetime]$Scene.reconnect.joinedUtc -le [datetime]$Scene.first.utc -or
      [datetime]$Scene.reconnect.utc -lt [datetime]$Scene.reconnect.joinedUtc) {
    throw '首次入服、箱子核对和重连时序不符'
  }
}

function Set-StandaloneCheck {
  param($Run,[string]$Name,[string]$Status,[string]$Detail,[string]$Evidence)
  $check = @($Run.checks | Where-Object { $_.id -ceq $Name })
  if ($check.Count -ne 1) { throw "无法唯一定位 $Name" }
  $check[0].status = $Status
  $check[0].detail = $Detail
  $check[0].evidence = $Evidence
}

function Wait-ServerText {
  param($Session,[string]$Pattern,[int]$Timeout = 120)
  $until = [datetime]::UtcNow.AddSeconds($Timeout)
  while ([datetime]::UtcNow -lt $until) {
    $limit = [Math]::Max(1,[int]($until - [datetime]::UtcNow).TotalMilliseconds)
    $timer = [Threading.CancellationTokenSource]::new($limit)
    try {
      $line = $Session.process.StandardOutput.ReadLineAsync($timer.Token).AsTask().GetAwaiter().GetResult()
    } catch [OperationCanceledException] { break }
    finally { $timer.Dispose() }
    if ($null -eq $line) { throw "服务端提前退出，等待 $Pattern" }
    if ($line -match 'Mod List:|Found mod file "candidate\.jar"|newhorizons_core|21\.1\.268|Minecraft 1\.21\.1|127\.0\.0\.1:25579|Done \(|joined the game|Saving|Saved the game|has the following block data|Stopping server|NH_READY|NH_LOADED|ERROR|FATAL') {
      $safe = $line.Replace($Session.player,'<玩家>') -replace '(?i)\b[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}\b','<id>'
      Add-Content -LiteralPath $Session.log -Value $safe
    }
    if ($line -match $Pattern) { return $line }
  }
  throw "服务端超时，最后等待 $Pattern"
}

function Send-ServerCommand($Session,[string]$Command) {
  $Session.process.StandardInput.WriteLine($Command)
  $Session.process.StandardInput.Flush()
}

function Start-StandaloneServer {
  param([string]$Server,[string]$Version,[string]$World,[string]$Log,[string]$Player)
  $java = Get-VerificationJava
  $info = [Diagnostics.ProcessStartInfo]::new()
  $info.FileName = "$($java.home)/bin/java.exe"
  $info.WorkingDirectory = $Server
  $info.CreateNoWindow = $true
  $info.UseShellExecute = $false
  $info.RedirectStandardInput = $true
  $info.RedirectStandardOutput = $true
  $info.RedirectStandardError = $true
  $info.StandardOutputEncoding = [Text.Encoding]::UTF8
  $info.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
  foreach ($value in '-Xms512m','-Xmx2g','-Djava.awt.headless=true','-Dfile.encoding=UTF-8','-Dstdout.encoding=UTF-8',
    "@libraries/net/neoforged/neoforge/$Version/win_args.txt",'--nogui','--world',$World) { $info.ArgumentList.Add($value) }
  $process = [Diagnostics.Process]::Start($info)
  return @{ process=$process; errors=$process.StandardError.ReadToEndAsync(); log=$Log; player=$Player }
}

function Stop-StandaloneServer {
  param($Session)
  $process = $Session.process
  if (!$process.HasExited) {
    Send-ServerCommand $Session 'stop'
    $remaining = $process.StandardOutput.ReadToEndAsync()
    if (!$process.WaitForExit(90000)) { throw "停服超时，保留进程 $($process.Id) 以便检查" }
    if ($remaining) {
      $remaining.Result.Split([char]10) | Where-Object { $_ -match 'Stopping server|Saving chunks|All dimensions are saved' } |
        Add-Content -LiteralPath $Session.log
    }
  }
  $exitCode = $process.ExitCode
  $process.Dispose()
  if ($exitCode -ne 0) { throw "服务端退出码 $exitCode" }
}

function Read-ClientLog([string]$Client) {
  $file = Join-Path $Client 'logs/latest.log'
  if (!(Test-Path -LiteralPath $file -PathType Leaf)) { return ,([byte[]]::new(0)) }
  $stream = [IO.File]::Open($file,'Open','Read',([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
  try {
    $bytes = [byte[]]::new($stream.Length)
    $stream.ReadExactly($bytes,0,$bytes.Length)
    return ,$bytes
  } finally { $stream.Dispose() }
}

function Test-ClientLogPrefix([byte[]]$Bytes,$Checkpoint) {
  if (!$Checkpoint -or !$Checkpoint.length -or $Bytes.Length -lt $Checkpoint.length) { return $false }
  $sha = [Security.Cryptography.SHA256]::Create()
  try { return [Convert]::ToHexString($sha.ComputeHash($Bytes,0,$Checkpoint.length)) -ceq $Checkpoint.sha256 }
  finally { $sha.Dispose() }
}

function Get-ClientLogCheckpoint([string]$Client,$Previous) {
  $bytes = Read-ClientLog $Client
  if ($Previous -and !(Test-ClientLogPrefix $bytes $Previous)) { throw '首次连接后的客户端日志被替换或截断' }
  return [ordered]@{ length=$bytes.Length; sha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) }
}

function Save-ClientEvidence {
  param([string]$Client,[string]$Target,[string]$Version,[ValidateSet('first','reconnect')][string]$Phase,$Checkpoint)
  $bytes = Read-ClientLog $Client
  if (!$bytes.Length -or !$Checkpoint) { throw '缺少客户端日志或本阶段起点' }
  $continues = Test-ClientLogPrefix $bytes $Checkpoint
  $offset = 0
  if ($Phase -eq 'first') {
    if ($continues) { throw '客户端仍在沿用开始验收前的日志，请在 Play 开始后重新启动游戏' }
  } else {
    if (!$continues) { throw '重连时客户端日志被替换或截断' }
    $offset = $Checkpoint.length
  }
  $pattern = 'Found mod file "candidate\.jar"|newhorizons_core|NeoForge 21\.1\.268|Minecraft 1\.21\.1|Connecting to 127\.0\.0\.1, 25579\b|Loaded \d+ advancements'
  $lines = @([Text.Encoding]::UTF8.GetString($bytes,$offset,$bytes.Length-$offset) -split '\r?\n' |
    Where-Object { $_ -match $pattern -and $_ -notmatch '\[CHAT\]' })
  $launches = @($lines -match 'Found mod file "candidate\.jar"')
  if ($Phase -eq 'first') {
    if ($launches.Count -ne 1 -or !($lines -match ('\b' + [regex]::Escape($Version) + '\s+\(newhorizons_core\)')) -or
        !($lines -match 'NeoForge 21\.1\.268') -or !($lines -match 'Minecraft 1\.21\.1')) {
      throw '客户端缺少唯一的本轮模组加载记录或版本不符'
    }
  } elseif ($launches.Count) { throw '重连时检测到客户端重新启动' }
  $connections = @($lines -match 'Connecting to 127\.0\.0\.1, 25579\b')
  if (!$connections.Count) { throw '本阶段未找到客户端连接回环地址的记录' }
  $lines | Set-Content -LiteralPath $Target
  return [ordered]@{
    length=$bytes.Length; sha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
    offset=$offset; previousHash=$Checkpoint.sha256; connections=$connections.Count
  }
}

function Assert-ScreenshotTime([datetime]$Captured,[datetime]$Since,[datetime]$Until = [datetime]::UtcNow) {
  if ($Captured.ToUniversalTime() -le $Since.ToUniversalTime() -or $Captured.ToUniversalTime() -gt $Until.ToUniversalTime()) {
    throw '截图不在当前场景的时间范围内'
  }
}
