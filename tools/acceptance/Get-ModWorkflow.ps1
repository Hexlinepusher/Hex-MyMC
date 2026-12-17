#requires -Version 7.4
[CmdletBinding()]
param([string]$Commit = 'HEAD',[string]$Repository = 'Hexlinepusher/Hex-MyMC')
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$sha = & git -C "$PSScriptRoot/../.." rev-parse --verify --end-of-options "$Commit^{commit}"
if ($LASTEXITCODE -ne 0 -or $sha -notmatch '^[a-f0-9]{40}$') { throw '无法解析本地提交' }
if ($Repository -notmatch '^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$') { throw '仓库应写作 owner/repo' }
function Read-WorkflowJson {
  param([string[]]$Arguments)
  $reply = & gh @Arguments 2>&1
  if ($LASTEXITCODE -ne 0) { throw "GitHub 查询失败 $($reply -join ' ')" }
  $reply -join [char]10 | ConvertFrom-Json -AsHashtable
}
$result = [ordered]@{
  commit = $sha; repository = $Repository; workflow = '.github/workflows/verify-mod.yml'
  queriedUtc = [datetime]::UtcNow.ToString('o'); status = '未找到'; runs = @(); excluded = @()
}
try {
  $listed = @(Read-WorkflowJson @('run','list','-R',$Repository,'--commit',$sha,'--limit','100','--json',
    'databaseId,attempt,headSha,status,conclusion,url,workflowName'))
  foreach ($row in $listed) {
    $id = [string]$row.databaseId
    $info = Read-WorkflowJson @('api',"repos/$Repository/actions/runs/$id",'--jq','{path,head_sha,run_attempt}')
    if ($info.path -cne $result.workflow) {
      $result.excluded += @{ id = $id; workflow = $info.path; reason = '其他工作流' }
      continue
    }
    if ($info.head_sha -cne $sha -or $row.headSha -cne $sha) { throw "运行 $id 的提交不符" }
    $attempt = [string]$info.run_attempt
    $view = Read-WorkflowJson @('run','view',$id,'-R',$Repository,'--attempt',$attempt,'--json',
      'databaseId,attempt,headSha,conclusion,status,jobs,url')
    if ($view.headSha -cne $sha -or [string]$view.attempt -ne $attempt -or [string]$view.databaseId -ne $id) {
      throw "运行 $id 的提交或轮次已变化"
    }
    $steps = @($view.jobs | ForEach-Object { $_.steps } | ForEach-Object {
      [ordered]@{ name = $_.name; status = $_.status; conclusion = $_.conclusion }
    })
    $required = @('重新生成数据','核对生成资源是否随源码更新','编译并验证成品与服务端加载')
    $unverified = @(foreach ($name in $required) {
      $matchesForStep = @($steps | Where-Object { $_.name -ceq $name })
      if ($matchesForStep.Count -ne 1 -or $matchesForStep[0].status -ne 'completed' -or
          $matchesForStep[0].conclusion -ne 'success') { $name }
    })
    $outcome = if ($view.status -ne 'completed') { '运行中' }
      elseif ($view.conclusion -ne 'success') { '失败' }
      elseif ($unverified.Count) { '步骤待复核' }
      else { '通过' }
    $runUrl = $view.url.TrimEnd('/') -creplace '/attempts/\d+$',''
    $result.runs += [ordered]@{ id = $id; attempt = $attempt; link = "$runUrl/attempts/$attempt"; status = $outcome; unverified = $unverified; steps = $steps }
  }
  if ($result.runs.Count) { $result.status = $result.runs[0].status }
} catch {
  $result.status = '查询受阻'
  $result.reason = $_.Exception.Message
}
$result | ConvertTo-Json -Depth 8
