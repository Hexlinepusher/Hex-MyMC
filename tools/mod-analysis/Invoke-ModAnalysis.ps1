#requires -Version 7.4
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Project,
  [Parameter(Mandatory)][string[]]$Jar,
  [string[]]$ExpectedHash,
  [string]$Snapshot,
  [ValidatePattern('^[a-z0-9_.-]+:[a-z0-9_./-]+$')][string]$RecipeType,
  [ValidatePattern('^[a-z0-9_.-]+:[a-z0-9_./-]+$')][string]$RecipeId,
  [ValidatePattern('^[a-z0-9_.-]+:[a-z0-9_./-]+$')][string]$Tag,
  [ValidateSet('minecraft:item','minecraft:fluid','minecraft:block')][string]$TagRegistry,
  [ValidatePattern('^[a-z0-9_.-]+:[a-z0-9_./-]+$')][string]$Fluid,
  [ValidatePattern('^[a-z0-9_.-]+:[a-z0-9_./-]+$')][string]$Item
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
. "$PSScriptRoot/RecipeReferences.ps1"
if ($Item -and $Fluid) { throw '请分别反查物品和流体' }
if (!$TagRegistry) { $TagRegistry = if ($Fluid) { 'minecraft:fluid' } else { 'minecraft:item' } }
$TagRegistry = $TagRegistry.ToLowerInvariant()
if (($Item -and $TagRegistry -ne 'minecraft:item') -or ($Fluid -and $TagRegistry -ne 'minecraft:fluid')) {
  throw '对象和标签必须属于同一注册表'
}
$objectId = if ($Fluid) { $Fluid } else { $Item }
$tagFolder = $TagRegistry.Split(':')[1]
$projectPath = (Resolve-Path -LiteralPath $Project).Path
if (!(Test-Path -LiteralPath "$projectPath/upstream/来源.md" -PathType Leaf)) { throw '先从 template 建立独立子项目并填写来源' }
if ($projectPath -eq (Resolve-Path -LiteralPath "$PSScriptRoot/template").Path) { throw '请在模板副本中操作' }
if ($Jar.Count -eq 0) { throw '至少提供一个模组 JAR' }
if ($ExpectedHash -and $ExpectedHash.Count -ne $Jar.Count) { throw '每份 JAR 需要一个对应的 SHA-256' }
foreach ($id in $Tag,$Item,$Fluid,$RecipeType,$RecipeId) {
  if ($id -match '(^|[:/])\.{1,2}(/|$)|[:/]/|/$') { throw "非法 ID $id" }
}
$issues = [Collections.Generic.List[string]]::new()
$entries = [Collections.Generic.List[object]]::new()
$recipes = [Collections.Generic.List[object]]::new()
$references = [Collections.Generic.List[object]]::new()
$tags = [Collections.Generic.List[object]]::new()
$origins = [Collections.Generic.List[object]]::new()
$files = [ordered]@{}
$runtime = @{}
$selected = @{}
$matchesById = @{}
$matchedDefinitions = @{}
$activeReferences = [Collections.Generic.List[object]]::new()
$recordedText = @{}
$missingTags = [Collections.Generic.List[string]]::new()
$tagMembers = @()
$tagLayers = @()

function Read-ArchiveText($Entry) {
  if (!$Entry -or $Entry.Length -gt 16777216) { throw '缺少条目或条目超过 16 MiB' }
  $reader = [IO.StreamReader]::new($Entry.Open(),[Text.UTF8Encoding]::new($false,$true))
  try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Read-ModIdentity($Archive) {
  $entry = $Archive.GetEntry('META-INF/neoforge.mods.toml')
  if (!$entry) { $entry = $Archive.GetEntry('META-INF/mods.toml') }
  $manifest = $Archive.GetEntry('META-INF/MANIFEST.MF')
  $header = if ($manifest) { Read-ArchiveText $manifest } else { '' }
  $toml = if ($entry) { Read-ArchiveText $entry } else { '' }
  $first = [regex]::Match($toml,'(?ms)^\s*\[\[mods\]\](.*?)(?=^\s*\[|\z)').Groups[1].Value
  $modId = [regex]::Match($first,'(?m)^\s*modId\s*=\s*["'']([^"'']+)').Groups[1].Value
  $version = [regex]::Match($first,'(?m)^\s*version\s*=\s*["'']([^"'']+)').Groups[1].Value
  $license = [regex]::Match($toml,'(?m)^\s*license\s*=\s*["'']([^"'']+)').Groups[1].Value
  $revision = [regex]::Match($header,'(?m)^Git-Hash:\s*(\w+)').Groups[1].Value
  $builtVersion = [regex]::Match($header,'(?m)^Implementation-Version:\s*(\S+)').Groups[1].Value
  if (!$modId) { $issues.Add('未能识别第一条 [[mods]] 声明，请手动核对模组身份') }
  return [ordered]@{ modId=$modId; version=$version; license=$license; revision=$revision; manifestVersion=$builtVersion; metadata=$entry.FullName }
}

function Read-SnapshotFile([string]$Name) {
  $file = Join-Path $Snapshot $Name
  if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "缺少快照文件 $Name" }
  $files[$Name] = (Get-FileHash -LiteralPath $file).Hash
  return Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable -Depth 80
}

function Read-ActiveRecipe($Source) {
  $file = $Source.file
  if (!$file -or $file -match '(^/|:|\\|(^|/)\.{1,2}(/|$))' -or !$file.EndsWith('.json')) {
    throw "快照相对路径异常 $file"
  }
  $relative = "recipes/$file"
  if (!$recordedText.ContainsKey($relative)) {
    $bytes = [IO.File]::ReadAllBytes((Join-Path $Snapshot $relative))
    $files[$relative] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
    $recordedText[$relative] = [Text.UTF8Encoding]::new($false,$true).GetString($bytes).TrimStart([char]0xfeff)
  }
  return $recordedText[$relative]
}

function Read-TagMembers([string]$Id) {
  if ($Id -cnotmatch '^[a-z0-9_.-]+:[a-z0-9_./-]+$' -or $Id -match '(^|[:/])\.{1,2}(/|$)|[:/]/|/$') {
    throw "非法快照标签 $Id"
  }
  $relative = "registry_tags_expanded/minecraft/$tagFolder/" + $Id.Replace(':','/') + '.json'
  if (!(Test-Path -LiteralPath "$Snapshot/$relative" -PathType Leaf)) {
    $missingTags.Add($Id)
    return
  }
  $expanded = Read-SnapshotFile $relative
  if ($expanded.registry -cne $TagRegistry -or $expanded.tag -cne $Id -or
      $expanded.entries -ne @($expanded['values']).Count) { throw "快照标签身份或成员数不符 $Id" }
  $expanded['values']
}

function Add-ArchiveRecipe($Identity,[string]$JarName,[string]$Path,[string]$Id,[string]$Raw) {
  $json = $Raw | ConvertFrom-Json -AsHashtable -Depth 80
  $conditions = if ($json['neoforge:conditions']) { ConvertTo-Json -InputObject $json['neoforge:conditions'] -Depth 18 -Compress } else { '' }
  $active = $selected[$Id]
  $live = $runtime[$Id]
  $idState = if (!$Snapshot) { '未知' } elseif ($live) { '是' } else { '否' }
  $chosen = if (!$Snapshot -or !$Identity.modId -or (!$active -and $live)) { '未知' }
    elseif ($active.source_pack -ceq "mod/$($Identity.modId)") { '是' } else { '否' }
  $comparison = '未核对'
  if ($chosen -eq '是') {
    try {
      $recorded = [Text.Json.Nodes.JsonNode]::Parse((Read-ActiveRecipe $active))
      $comparison = if ([Text.Json.Nodes.JsonNode]::DeepEquals([Text.Json.Nodes.JsonNode]::Parse($Raw),$recorded)) { '一致' } else { '不同' }
    } catch { $issues.Add("$Id 无法核对快照原文 $($_.Exception.Message)") }
  }
  if (!$json['type']) { $issues.Add("未识别配方类型 $Path") }
  $state = if ($idState -eq '否' -or $chosen -eq '否' -or $comparison -eq '不同') { '否' }
    elseif ($idState -eq '是' -and $chosen -eq '是' -and $comparison -eq '一致' -and $live.serializer -ceq $json.type) { '是' }
    else { '未知' }
  $recipes.Add([pscustomobject][ordered]@{
    id=$Id; jsonType=$json['type']; jar=$JarName; path=$Path; conditions=$conditions
    selectedPack=$active.source_pack; selected=$chosen; idRegistered=$idState; registered=$state
    runtimeType=$live.type; serializer=$live.serializer; snapshotFile=$active.file; comparison=$comparison
  })
  $matchesById[$Id] = $true
  $context = @{
    recipe=$Id; jar=$JarName; path=$Path; selectedPack=$active.source_pack; selected=$chosen
    idRegistered=$idState; registered=$state; comparison=$comparison; conditions=$conditions
    pattern=($json['pattern'] -join ''); edges=$references
  }
  $first = $references.Count
  Find-RecipeReferences $context $json '' 'unknown'
  if ($state -eq '是' -and !$matchedDefinitions.ContainsKey($Id)) {
    for ($i=$first; $i -lt $references.Count; $i++) { $activeReferences.Add($references[$i]) }
    $matchedDefinitions[$Id] = $true
  }
}

function Add-OverriddenRecipe([string]$Id) {
  $active = $selected[$Id]
  if (!$active) { $issues.Add("$Id 已登记但快照无资源来源，无法确定实际引用"); return }
  $json = (Read-ActiveRecipe $active) | ConvertFrom-Json -AsHashtable -Depth 80
  if (!$json.type -or $json.type -cne $runtime[$Id].serializer) {
    $issues.Add("$Id 快照资源类型与实际登记的序列化器不一致")
    return
  }
  $context = @{
    recipe=$Id; jar=''; path="recipes/$($active.file)"; selectedPack=$active.source_pack; selected='是'
    idRegistered='是'; registered='是'; comparison='快照原文'; pattern=($json['pattern'] -join ''); edges=$activeReferences
    conditions=if ($json['neoforge:conditions']) { ConvertTo-Json -InputObject $json['neoforge:conditions'] -Depth 18 -Compress } else { '' }
  }
  Find-RecipeReferences $context $json '' 'unknown'
}

if ($Snapshot) {
  $Snapshot = (Resolve-Path -LiteralPath $Snapshot).Path
  foreach ($source in Read-SnapshotFile 'recipes/_sources.json') {
    $id = $source.recipe_id
    if (!$id -or $selected.ContainsKey($id)) { throw "来源索引缺少唯一配方 ID $id" }
    $selected[$id] = $source
  }
  foreach ($recipe in Read-SnapshotFile 'recipes/_runtime_recipes.json') {
    $id = $recipe.id
    if (!$id -or $runtime.ContainsKey($id)) { throw "运行索引缺少唯一配方 ID $id" }
    $runtime[$id] = $recipe
  }
  if ($Tag) {
    $namespace,$key = $Tag.Split(':',2)
    $membersFile = "registry_tags_expanded/minecraft/$tagFolder/$namespace/$key.json"
    $layersFile = "tags/_resource_stacks/$namespace/tags/$tagFolder/$key.json.stack/_sources.json"
    $tagMembers = @(Read-TagMembers $Tag)
    if ($missingTags.Count) { $issues.Add("没有 $TagRegistry $Tag 的运行时成员快照") }
    if (Test-Path -LiteralPath "$Snapshot/$layersFile") {
      $tagLayers = @((Read-SnapshotFile $layersFile).layers)
    } else { $issues.Add("没有 $Tag 的标签来源快照") }
  }
}
for ($i=0; $i -lt $Jar.Length; $i++) {
  $source = Get-Item -LiteralPath $Jar[$i]
  $sha = (Get-FileHash -LiteralPath $source.FullName).Hash
  if ($ExpectedHash -and $sha -ne $ExpectedHash[$i]) { throw "原件哈希不符 $($source.Name)" }
  if ($origins | Where-Object { $_.sha256 -eq $sha -or $_.name -ceq $source.Name }) { throw "重复输入或同名歧义 $($source.Name)" }
  $archive = [IO.Compression.ZipFile]::OpenRead($source.FullName)
  try {
    $identity = Read-ModIdentity $archive
    $origins.Add([ordered]@{ name=$source.Name; sha256=$sha; identity=$identity })
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($entry in $archive.Entries) {
      if (!$entry.Name) { continue }
      $path = $entry.FullName
      if (!$seen.Add($path)) { throw "同一归档条目重名 $path" }
      if ($path -match '(^/|:|\\|(^|/)\.\.(/|$))') { $issues.Add("跳过不安全路径 $path"); continue }
      $nestedHash = ''
      if ($path.EndsWith('.jar')) {
        $stream = $entry.Open()
        try { $nestedHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($stream)) }
        finally { $stream.Dispose() }
      }
      $entries.Add([pscustomobject]@{ jar=$source.Name; path=$path; size=$entry.Length; nestedHash=$nestedHash })
      try {
        if ($path -cmatch '^data/([^/]+)/recipe/(.+)\.json$') {
          $id = "$($Matches[1]):$($Matches[2])"
          Add-ArchiveRecipe $identity $source.Name $path $id (Read-ArchiveText $entry)
        } elseif ($path -cmatch '^data/([^/]+)/tags/(item|block|fluid|entity_type)/(.+)\.json$') {
          $tagName = "$($Matches[1]):$($Matches[3])"
          $registry = "minecraft:$($Matches[2])"
          $json = (Read-ArchiveText $entry) | ConvertFrom-Json -AsHashtable -Depth 80
          foreach ($value in $json['values']) {
            $member = if ($value -is [string]) { $value } else { $value.id }
            if (!$member) { throw "标签成员无 ID $tagName" }
            $nested = $member.StartsWith('#')
            $member = $member.TrimStart('#')
            if (!$member.Contains(':')) { $member = "minecraft:$member" }
            $tags.Add([pscustomobject][ordered]@{
              registry=$registry; tag=$tagName; member=$member; nested=$nested
              required=($value -is [string] -or $value['required'] -ne $false)
              replace=($json['replace'] -eq $true); jar=$source.Name; path=$path
            })
          }
        }
      } catch {
        $issues.Add("$($source.Name) $path $($_.Exception.Message)")
      }
    }
  } finally { $archive.Dispose() }
  if ((Get-FileHash -LiteralPath $source.FullName).Hash -ne $sha) { throw "分析期间原件改变 $($source.Name)" }
}

if ($Snapshot) {
  foreach ($id in ($matchesById.Keys | Sort-Object -CaseSensitive)) {
    if ($runtime.ContainsKey($id) -and !$matchedDefinitions.ContainsKey($id)) {
      try { Add-OverriddenRecipe $id }
      catch { $issues.Add("$id 读取覆盖后的配方失败 $($_.Exception.Message)") }
    }
  }
}
$children = @(Get-TagClosure $tags $TagRegistry @($Tag))
$seeds = @()
if ($Tag) { $seeds += $Tag }
if ($objectId) {
  $seeds += @($tags | Where-Object { $_.registry -ceq $TagRegistry -and !$_.nested -and $_.member -ceq $objectId } | ForEach-Object tag)
}
$ancestors = @(Get-TagClosure $tags $TagRegistry $seeds -Reverse)
$runtimeTags = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
if ($Tag) { [void]$runtimeTags.Add($Tag) }
if ($Snapshot -and $objectId) {
  $mentioned = @($activeReferences | Where-Object { $_.registry -ceq $TagRegistry -and $_.kind -eq 'tag' } |
    ForEach-Object id | Sort-Object -Unique -CaseSensitive)
  foreach ($id in $mentioned) {
    if ($id -ceq $Tag) { continue }
    if (@(Read-TagMembers $id) -ccontains $objectId) { [void]$runtimeTags.Add($id) }
  }
}

function Select-RecipeUsage($Edges,$MatchingTags) {
  $Edges | Where-Object {
    ($RecipeId -and $_.recipe -ceq $RecipeId) -or ($_.registry -ceq $TagRegistry -and (
      ($objectId -and $_.kind -ne 'tag' -and $_.id -ceq $objectId) -or
      ($_.kind -eq 'tag' -and $MatchingTags -ccontains $_.id)))
  } | Sort-Object recipe,field,jar -CaseSensitive
}
$archiveUses = @(Select-RecipeUsage $references $ancestors)
$uses = @(if ($Snapshot) { Select-RecipeUsage $activeReferences $runtimeTags } else { $archiveUses })
$focus = @($recipes | Where-Object {
  (!$RecipeType -or $_.jsonType -ceq $RecipeType) -and (!$RecipeId -or $_.id -ceq $RecipeId)
} | Sort-Object id,jar -CaseSensitive)
$summary = [ordered]@{
  format=2; parser=(Get-FileHash -LiteralPath "$PSScriptRoot/RecipeReferences.ps1").Hash; version=$PSVersionTable.PSVersion.ToString(); script=(Get-FileHash -LiteralPath $PSCommandPath).Hash
  sources=$origins.ToArray(); snapshot=$files; queries=[ordered]@{ type=$RecipeType; recipe=$RecipeId; item=$Item; fluid=$Fluid; tag=$Tag; registry=$TagRegistry }
  scope='原件按文件列出。登记数按唯一 ID 统计，另列来源、内容、序列化器均已核实的原件数。快照反查只覆盖给定归档中的配方 ID，包含外部覆盖。'
  usageSource=if ($Snapshot) { '快照' } else { '原件' }
  recipeFiles=$recipes.Count; references=$references.Count; tagEdges=$tags.Count
  unknownRegistry=@($references | Where-Object registry -eq '未知').Count
  focused=$focus.Count
  registeredIds=if ($Snapshot) { @($focus | Where-Object idRegistered -eq '是' | ForEach-Object id | Sort-Object -Unique -CaseSensitive).Count } else { '未知' }
  registered=if ($Snapshot) { @($focus | Where-Object registered -eq '是' | ForEach-Object id | Sort-Object -Unique -CaseSensitive).Count } else { '未知' }
  archiveMatches=$archiveUses.Count; missingMembership=$missingTags.ToArray()
  matches=$uses.Count; issues=$issues.ToArray()
}
$key = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($summary | ConvertTo-Json -Compress -Depth 20))))
$first = $origins[0]
$label = ("$($first.identity.modId)-$($first.identity.version)" -replace '[^A-Za-z0-9_.-]','_').Trim('.')
if ($label.Length -gt 64) { $label = $label.Substring(0,64) }
$derived = Join-Path $projectPath 'derived'
$group = Join-Path $derived "$label-$($first.sha256.Substring(0,12))"
$dest = Join-Path $group $key.Substring(0,16)
foreach ($folder in $derived,$group,$dest) {
  if ((Test-Path -LiteralPath $folder) -and (Get-Item -LiteralPath $folder -Force).LinkType) { throw "输出路径包含链接 $folder" }
}
if (Test-Path -LiteralPath $dest) {
  if (!(Test-Path -LiteralPath "$dest/checksums.json")) { throw "同名目录缺少输出校验记录 $dest" }
  $checksums = Get-Content -LiteralPath "$dest/checksums.json" -Raw | ConvertFrom-Json -AsHashtable
  $expectedFiles = @('entries.tsv','recipes.tsv','focus.tsv','references.tsv','usage.tsv','archive-usage.tsv',
    'unknown-registry.tsv','tags.tsv','unmatched-runtime.tsv','tag.json','manifest.json')
  if ($Snapshot) { $expectedFiles += 'runtime-references.tsv' }
  if (Compare-Object $expectedFiles @($checksums.Keys) -CaseSensitive) { throw "同名目录的校验清单不完整 $dest" }
  foreach ($name in $checksums.Keys) {
    if ($name -notmatch '^[A-Za-z0-9_-]+\.(tsv|json|txt)$' -or
        (Get-FileHash -LiteralPath "$dest/$name").Hash -ne $checksums[$name]) { throw "已有输出不符 $name" }
  }
} else {
  New-Item -ItemType Directory -Path $dest | Out-Null
  function Export-Index([string]$Name,$Rows) {
    if ($Rows.Count) {
      $Rows | Export-Csv -LiteralPath "$dest/$Name.tsv" -Delimiter ([char]9) -Encoding utf8 -UseQuotes AsNeeded
    } else { [IO.File]::WriteAllText("$dest/$Name.tsv",'') }
  }
  Export-Index 'entries' @($entries | Sort-Object jar,path -CaseSensitive)
  Export-Index 'recipes' @($recipes | Sort-Object id,jar -CaseSensitive)
  Export-Index 'focus' $focus
  Export-Index 'references' @($references | Sort-Object recipe,field,jar -CaseSensitive)
  Export-Index 'unknown-registry' @($references | Where-Object registry -eq '未知' | Sort-Object recipe,field,jar -CaseSensitive)
  Export-Index 'archive-usage' $archiveUses
  Export-Index 'usage' $uses
  if ($Snapshot) { Export-Index 'runtime-references' @($activeReferences | Sort-Object recipe,field -CaseSensitive) }
  Export-Index 'tags' @($tags | Sort-Object registry,tag,member,jar -CaseSensitive)
  Export-Index 'unmatched-runtime' @($runtime.Keys | Sort-Object -CaseSensitive | Where-Object { !$matchesById.ContainsKey($_) } | ForEach-Object {
    [pscustomobject]@{ id=$_; source=$selected[$_].source_pack; type=$runtime[$_].type; serializer=$runtime[$_].serializer }
  })
  $details = [ordered]@{
    registry=$TagRegistry; tag=$Tag; sources=$tagLayers; members=$tagMembers
    status=if ($Snapshot -and $Tag -and $files.Contains($membersFile)) { '已提供快照' } else { '未知' }
    staticNestedTags=$children; staticParents=$ancestors
    definitions=@($tags | Where-Object { $_.registry -ceq $TagRegistry -and $children -ccontains $_.tag })
  }
  $details | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath "$dest/tag.json" -Encoding utf8
  $summary | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath "$dest/manifest.json" -Encoding utf8
  $checksums = [ordered]@{}
  Get-ChildItem -LiteralPath $dest -File | Sort-Object Name | ForEach-Object { $checksums[$_.Name] = (Get-FileHash -LiteralPath $_.FullName).Hash }
  $checksums | ConvertTo-Json | Set-Content -LiteralPath "$dest/checksums.json" -Encoding utf8
}
[pscustomobject]@{ directory=$dest; recipes=$recipes.Count; focused=$focus.Count; registeredIds=$summary.registeredIds; registered=$summary.registered; references=$uses.Count; usageSource=$summary.usageSource; unknownRegistry=$summary.unknownRegistry; missingMembership=$missingTags.Count; issues=$issues.Count }
if ($issues.Count) { Write-Warning "有 $($issues.Count) 处证据缺口，详见 manifest.json" }
