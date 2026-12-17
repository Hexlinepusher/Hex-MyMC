#requires -Version 7.4
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/../Workspace.ps1"
. "$PSScriptRoot/../Results.ps1"

$record = (New-VerificationDirectory 'report-checks').record
$start = [datetime]::UtcNow.AddMinutes(-1)
$now = [datetime]::UtcNow.ToString('o')
$old = $start.AddDays(-1).ToString('o')
$expected = @{ environment = 'development'; class = 'core:empty'; name = 'drops'; source = 'Tin#drops'; countExpected = 1; required = $true }
$extra = $expected.Clone()
$extra.source = 'Copper#drops'
$optional = $expected.Clone()
$optional.name = 'optional'
$optional.required = $false
$repeat = $expected.Clone()
$repeat.countExpected = 2
$good = '<testcase classname="core:empty" name="drops"/>'
$wrong = $good.Replace('drops','other')
$optionalFailure = '<testcase classname="core:empty" name="optional"><skipped message="sample failure"/></testcase>'
$results = [ordered]@{}

function Assert-Decision([string]$Name, [object[]]$Checks, [string]$Expected) {
  $actual = Get-AcceptanceConclusion $Checks
  if ($actual -cne $Expected) { throw "$Name 应为 $Expected，实际 $actual" }
  $results[$Name] = $actual
}

function Assert-Sample([string]$Name,[string]$Content,[object[]]$Plan,[string]$Outcome,[string]$Time = $now) {
  $folder = Join-Path $record $Name
  [void][IO.Directory]::CreateDirectory($folder)
  if ($Content) { ('<testsuite timestamp="' + $Time + '">' + $Content + '</testsuite>') | Set-Content -LiteralPath "$folder/cases.xml" }
  $checks = @(Read-TestResults $Plan 'development' $record $Name $start)
  if ($Name -eq 'optional' -and !@($checks | Where-Object { !$_.required -and $_.status -eq '失败' }).Count) {
    throw '未记录带原因的可选失败'
  }
  Assert-Decision $Name $checks $Outcome
}

Assert-Sample 'normal' $good @($expected) '通过'
Assert-Sample 'wrong' $wrong @($expected) '失败'
Assert-Sample 'missing' '' @($expected) '失败'
Assert-Sample 'old' $good @($expected) '失败' $old
Assert-Sample 'mixed' ($good+$wrong) @($expected) '失败'
Assert-Sample 'duplicate' ($good+$good) @($expected) '失败'
Assert-Sample 'expected-collision' $good @($expected,$extra) '失败'
Assert-Sample 'repetition' ($good+$good) @($repeat) '通过'
Assert-Sample 'optional' ($good+$optionalFailure) @($expected,$optional) '通过'
Assert-Sample 'preview' '<testcase classname="core:empty" name="drops"><skipped/></testcase>' @($expected) '未完成'
Assert-Sample 'failure' '<testcase classname="core:empty" name="drops"><failure message="x"/></testcase>' @($expected) '失败'
$passed = New-CaseResult 'auto' $true '通过' '' ''
$blocked = New-CaseResult 'server' $true '受阻' '' ''
$pending = New-CaseResult 'screen' $true '待人工确认' '' ''
$failed = New-CaseResult 'game' $true '失败' '' ''
$notRun = New-CaseResult 'screen' $true '未完成' '' ''
Assert-Decision 'manual' @($passed,$pending) '待人工确认'
Assert-Decision 'blocked' @($pending,$blocked) '受阻'
Assert-Decision 'priority' @($blocked,$pending,$failed) '失败'
Assert-Decision 'not-ready' @($pending,$notRun) '未完成'
Assert-Decision 'empty' @() '未完成'
Assert-Decision 'retest-wrong-source' @(Get-RetestGaps @($expected) @($extra)) '失败'
if (@(Get-RetestGaps @($expected) @($expected,$optional)).Count) { throw '复测不应阻止加入相邻用例' }
$results | ConvertTo-Json | Set-Content -LiteralPath "$record/results.json"
Write-Host "$($results.Count) 组结果判定通过 $record"
