#requires -Version 7.4

function Get-AcceptanceConclusion {
  param([object[]]$Checks)
  $required = @($Checks | Where-Object { $_.required })
  if (!$required.Count) { return '未完成' }
  foreach ($state in '失败','受阻','未完成','待人工确认') {
    if ($required.status -contains $state) { return $state }
  }
  if (@($required | Where-Object { $_.status -ne '通过' }).Count) { return '未完成' }
  return '通过'
}

function New-CaseResult {
  param([string]$Key, [bool]$Required, [string]$Status, [string]$Detail, [string]$Evidence)
  return [ordered]@{ id = $Key; required = $Required; status = $Status; detail = $Detail; evidence = $Evidence }
}

function Get-TestKey($Case) {
  return "$($Case.environment)|$($Case.class)|$($Case.name)"
}

function Get-CaseConflicts {
  param([object[]]$Expected)
  $groups = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
  foreach ($case in $Expected) {
    $key = Get-TestKey $case
    if (!$groups.ContainsKey($key)) { $groups[$key] = [Collections.Generic.List[object]]::new() }
    $groups[$key].Add($case)
  }
  foreach ($key in $groups.Keys) {
    $cases = $groups[$key]
    if ($cases.Count -gt 1) {
      New-CaseResult $key ($cases.required -contains $true) '失败' ("预期标识冲突 " + ($cases.source -join ' / ')) 'cases.json'
    }
  }
}

function Read-TestResults {
  param([object[]]$Expected, [string]$Environment, [string]$Record, [string]$Folder, [datetime]$Started)
  $selected = @($Expected | Where-Object { $_.environment -ceq $Environment })
  $required = $selected.required -contains $true
  $dir = Join-Path $Record $Folder
  $reports = @(Get-ChildItem -LiteralPath $dir -File -Filter *.xml -ErrorAction SilentlyContinue)
  $found = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
  $conflicts = @(Get-CaseConflicts $selected)
  $conflicts
  if (!$reports.Count) {
    New-CaseResult $Environment $required '失败' '运行后缺少本轮 XML' $Folder
    return
  }
  foreach ($file in $reports) {
    $reference = "$Folder/$($file.Name)"
    $xml = [xml]::new()
    $xml.XmlResolver = $null
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = 'Prohibit'
    $reader = [Xml.XmlReader]::Create($file.FullName, $settings)
    try { $xml.Load($reader) } finally { $reader.Dispose() }
    $cases = $xml.SelectNodes('//testcase')
    if (!$cases.Count) {
      New-CaseResult $Environment $required '失败' '空测试报告' $reference
      continue
    }
    foreach ($node in $cases) {
      $key = "$Environment|$($node.GetAttribute('classname'))|$($node.GetAttribute('name'))"
      $timestamp = $node.ParentNode.GetAttribute('timestamp')
      $bad = $node.SelectSingleNode('failure|error|skipped')
      $status = '通过'
      $detail = '断言通过'
      $time = [DateTimeOffset]::MinValue
      if (![DateTimeOffset]::TryParse($timestamp,[ref]$time) -or $time.UtcDateTime -lt $Started.ToUniversalTime() -or
          $time.UtcDateTime -gt [DateTime]::UtcNow -or $file.LastWriteTimeUtc -lt $Started.ToUniversalTime()) {
        $status = '失败'
        $detail = "报告时间不属于本轮 $timestamp"
      } elseif ($bad) {
        $detail = "$($bad.LocalName) $($bad.GetAttribute('message'))".Trim()
        $status = if ($bad.LocalName -eq 'skipped' -and !$bad.GetAttribute('message')) { '未完成' } else { '失败' }
      }
      if (!$found.ContainsKey($key)) { $found[$key] = [Collections.Generic.List[object]]::new() }
      $found[$key].Add(@{ status = $status; detail = $detail; evidence = $reference })
    }
  }
  foreach ($case in $selected) {
    $key = Get-TestKey $case
    if ($conflicts.Count -and $conflicts.id -ccontains $key) { continue }
    $actual = $null
    if (!$found.TryGetValue($key,[ref]$actual)) {
      New-CaseResult $key $case.required '失败' "缺少 $($case.source)" $Folder
      continue
    }
    if ($actual.Count -ne $case.countExpected) {
      New-CaseResult $key $case.required '失败' "应执行 $($case.countExpected) 次，报告 $($actual.Count) 次" $Folder
    } else {
      $errorCase = $actual | Where-Object { $_.status -ne '通过' } | Sort-Object { $_.status -ne '失败' } | Select-Object -First 1
      if ($errorCase) {
        New-CaseResult $key $case.required $errorCase.status $errorCase.detail $errorCase.evidence
      } else {
        New-CaseResult $key $case.required '通过' "实际执行 $($actual.Count) 次，来源 $($case.source)" $actual[0].evidence
      }
    }
    [void]$found.Remove($key)
  }
  foreach ($key in $found.Keys) {
    if ($conflicts.Count -and $conflicts.id -ccontains $key) { continue }
    New-CaseResult $key $required '失败' '报告含清单以外的用例' $Folder
  }
}

function Export-GameTestPlan {
  param([object[]]$Expected,[string]$Environment,[string]$Server)
  [void][IO.Directory]::CreateDirectory($Server)
  $rows = foreach ($case in $Expected) {
    if ($case.environment -ceq $Environment) {
      @($case.class,$case.name,$case.source,([string]$case.requiredInGame).ToLowerInvariant()) -join [char]9
    }
  }
  if (!$rows) { throw "缺少 $Environment 的预期用例" }
  $rows | Set-Content -LiteralPath "$Server/expected.tsv" -Encoding utf8
}

function Get-RecordedRun {
  param([string]$Records,[ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{8}$')][string]$Id)
  $path = Join-Path $Records $Id
  $run = Get-Content -LiteralPath "$path/run.json" -Raw | ConvertFrom-Json -AsHashtable
  if ($run.id -cne $Id) { throw '原记录编号不符' }
  return $run
}

function Get-RunComparison {
  param($Original,$Current)
  $keys = @(@($Original.checks | ForEach-Object { $_.id }) + @($Current.checks | ForEach-Object { $_.id })) | Sort-Object -Unique -CaseSensitive
  foreach ($key in $keys) {
    $before = @($Original.checks | Where-Object { $_.id -ceq $key } | ForEach-Object { $_.status })
    $after = @($Current.checks | Where-Object { $_.id -ceq $key } | ForEach-Object { $_.status })
    [ordered]@{ id = $key; before = $before; after = $after }
  }
}

function Save-AcceptanceRun {
  param($Run,[string]$Record)
  Complete-CheckEvidence $Run $Record
  $Run.status = Get-AcceptanceConclusion $Run.checks
  $Run.endedUtc = [datetime]::UtcNow.ToString('o')
  $summary = @(
    "$($Run.id)　$($Run.status)　$($Run.purpose)"
    "必需项　$($Run.required -join '、')"
    "可选项　$($Run.optional -join '、')"
    "未覆盖　$($Run.outside -join '、')"
    foreach ($check in $Run.checks) {
      $kind = if ($check.required) { '必需' } else { '可选' }
      "$kind　$($check.status)　$($check.id)　$($check.detail)　$($check.evidence)"
    }
  )
  $summary | Set-Content -LiteralPath "$Record/summary.txt" -Encoding utf8
  $Run.evidence = Get-RecordHashes $Record
  $Run | ConvertTo-Json -Depth 18 | Set-Content -LiteralPath "$Record/run.json" -Encoding utf8
  $summary | Out-Host
  Write-Host "记录目录 $Record"
}

function Get-RetestGaps {
  param([object[]]$Original,[object[]]$Current)
  foreach ($case in $Original) {
    if (!$case.required) { continue }
    $key = Get-TestKey $case
    $matching = @($Current | Where-Object { (Get-TestKey $_) -ceq $key -and $_.source -ceq $case.source -and
      $_.required -and $_.countExpected -ge $case.countExpected })
    if ($matching.Count -ne 1) {
      New-CaseResult $key $true '失败' '复测漏掉原有必需用例或来源已改变，请核对场景' 'cases.json'
    }
  }
}
