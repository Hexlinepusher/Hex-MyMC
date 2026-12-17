#requires -Version 7.4
$ErrorActionPreference = 'Stop'
$head = & git -C "$PSScriptRoot/../../.." rev-parse HEAD
if ($LASTEXITCODE -ne 0) { throw '读取本地提交失败' }
$workflow = '.github/workflows/verify-mod.yml'
$steps = @('重新生成数据','核对生成资源是否随源码更新','编译并验证成品与服务端加载') | ForEach-Object {
  @{ name=$_; status='completed'; conclusion='success' }
}

function gh {
  if ($sample -eq 'unavailable') { throw '模拟查询受阻' }
  if ($args[0] -eq 'api') {
    $path = if ($sample -eq 'skeleton') { '.github/workflows/workspace.yml' } else { $workflow }
    return (@{ path=$path; head_sha=$head; run_attempt=2 } | ConvertTo-Json)
  }
  if ($args[1] -eq 'list') {
    if ($sample -eq 'empty') { return '[]' }
    return (ConvertTo-Json -InputObject @(@{ databaseId=123; headSha=$head }))
  }
  if ($args[1] -ne 'view' -or $args[2] -ne '123' -or $args[($args.IndexOf('--attempt') + 1)] -ne '2') {
    throw '没有按指定运行和重试轮次查询'
  }
  $view = @{
    databaseId=123; attempt=2; headSha=$head; status='completed'; conclusion='success'
    jobs=@(@{ steps=$steps }); url='https://example.invalid/runs/123'
  }
  switch ($sample) {
    'attemptUrl' { $view.url += '/attempts/2' }
    'failed' { $view.conclusion='failure' }
    'running' { $view.status='in_progress' }
    'missing' { $view.jobs[0].steps=@($steps[1],$steps[2]) }
    'skipped' { $view.jobs[0].steps=@($steps[0],@{ name=$steps[1].name; status='completed'; conclusion='skipped' },$steps[2]) }
    'changed' { $view.attempt=3 }
  }
  $view | ConvertTo-Json -Depth 8
}

$cases = [ordered]@{
  ok='通过'; attemptUrl='通过'; skeleton='未找到'; empty='未找到'; unavailable='查询受阻'; changed='查询受阻'
  failed='失败'; running='运行中'; missing='步骤待复核'; skipped='步骤待复核'
}
foreach ($sample in $cases.Keys) {
  $result = & "$PSScriptRoot/../Get-ModWorkflow.ps1" | ConvertFrom-Json
  if ($result.status -cne $cases[$sample]) { throw "工作流样例 $sample 不符 $($result | ConvertTo-Json -Depth 6)" }
  if ($sample -in 'ok','attemptUrl' -and ($result.runs[0].attempt -ne '2' -or
      $result.runs[0].link -cne 'https://example.invalid/runs/123/attempts/2')) {
    throw "重试轮次或链接不符 $($result.runs[0].link)"
  }
  if ($sample -eq 'skeleton' -and $result.excluded.Count -ne 1) { throw '未记录排除原因' }
  if ($sample -eq 'skipped' -and $result.runs[0].unverified[0] -cne $steps[1].name) { throw '未定位跳过的步骤' }
}
Write-Host "$($cases.Count) 组工作流查询样例通过。未连接远端。"
