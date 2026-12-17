#requires -Version 7.4
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Projects,
  [Parameter(Mandatory)][string]$Snapshot,
  [Parameter(Mandatory)][string]$Create,
  [Parameter(Mandatory)][string]$Addition,
  [Parameter(Mandatory)][string]$PowerGrid,
  [Parameter(Mandatory)][string]$Diesel
)
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'Invoke-ModAnalysis.ps1'
$files = @($Addition,$PowerGrid,$Diesel,$Create)
$hashes = @(
  '71E9C3AC39089E72C1E47A129A44E41EB55EFC9534EECFDEAD8DA8FB64313414',
  'E951A90CF2D4F80F3A5341C9E050B5CD36F8DCD61A0B49B142DF1AC2D7DB6F60',
  'E04EBA6EA9B959F0E8FDFE2AECEAFD445CCD777A0A0E5AACD011123D49CDFFCD',
  'EF87FE5709F1BA1F5B8BB20A2925B5AFB4669E178FD6D8BF10C167759EEFE37A'
)
$project = Join-Path $Projects 'createaddition'
$run = & $tool -Project $project -Jar $files -ExpectedHash $hashes -Snapshot $Snapshot -RecipeType 'createaddition:rolling' -Tag 'c:wires/copper' -Item 'createaddition:copper_wire'
$unknown = & $tool -Project $project -Jar $Addition -ExpectedHash $hashes[0] -RecipeType 'createaddition:rolling'
$wheat = & $tool -Project "$Projects/create" -Jar $Create -ExpectedHash $hashes[3] -RecipeId 'create:milling/wheat' -Snapshot $Snapshot
if ($run.issues -or $unknown.issues -or $wheat.issues -or $run.focused -ne 16 -or $run.registered -ne 11 -or
    $unknown.focused -ne 16 -or $unknown.registered -ne '未知' -or $wheat.focused -ne 1 -or $wheat.registered -ne 1) {
  throw '给定样本的配方登记状态或分析覆盖范围与对照不符'
}
$edges = @(Import-Csv -LiteralPath "$($run.directory)/usage.tsv" -Delimiter ([char]9))
$expected = @(
  'createaddition:crafting/copper_spool input key.W.tag tag c:wires/copper 4',
  'powergrid:crafting/copper_coil input key.W.tag tag c:wires/copper 4',
  'powergrid:crafting/insulated_copper_wire input ingredients[0].tag tag c:wires/copper 1',
  'powergrid:crafting/multimeter input key.W.tag tag c:wires/copper 2',
  'createaddition:rolling/copper_plate output results[0].id item createaddition:copper_wire 2',
  'createdieselgenerators:compat/createaddition/copper_wire output results[0].id item createaddition:copper_wire 1'
)
$actual = @($edges | ForEach-Object { @($_.recipe,$_.role,$_.field,$_.kind,$_.id,$_.count) -join ' ' })
if (Compare-Object $expected $actual -CaseSensitive) { throw '输入、产物或字段定位不符' }
$records = @(Import-Csv -LiteralPath "$($run.directory)/recipes.tsv" -Delimiter ([char]9) |
  Where-Object { $_.id -in $edges.recipe -or $_.jsonType -eq 'createaddition:rolling' })
if (@($records | Where-Object { $_.comparison -ne '一致' -or $_.selected -ne '是' }).Count) { throw '快照来源或配方内容不符' }
$conditional = @($records | Where-Object registered -eq '否')
if ($conditional.Count -ne 5 -or @($conditional | Where-Object conditions -notmatch 'immersiveengineering').Count) {
  throw '未登记配方的条件不符'
}
$dieselEdge = $edges | Where-Object { $_.recipe -like 'createdieselgenerators:*' }
if ($dieselEdge.conditions -notmatch 'neoforge:mod_loaded.*createaddition') { throw '漏掉柴油动力加载条件' }
$tag = Get-Content -LiteralPath "$($run.directory)/tag.json" -Raw | ConvertFrom-Json
if ((Compare-Object @('createaddition:copper_wire','powergrid:wire') @($tag.members)) -or
    (Compare-Object @('mod/createaddition','mod/powergrid') @($tag.sources.source_pack)) -or
    $tag.definitions.Count -ne 2) { throw '铜线成员或提供方不符' }
$fluid = & $tool -Project $project -Jar $files -ExpectedHash $hashes -Snapshot $Snapshot -RecipeType 'create:crushing' -Tag 'c:milk' -Fluid 'create:chocolate'
$food = & $tool -Project $project -Jar $files -ExpectedHash $hashes -Snapshot $Snapshot -Tag 'c:milk' -Item 'create:dough'
if ($fluid.issues -or $food.issues -or $fluid.missingMembership -or $food.missingMembership -or $run.missingMembership) {
  throw '物品或流体查询遇到快照缺口'
}
if ($fluid.focused -ne 239 -or $fluid.registeredIds -ne 82 -or $fluid.registered -ne 81) {
  throw '粉碎配方的文件、唯一 ID 与原件生效数量混淆'
}
function Read-AnalysisRows($Report,[string]$Table) {
  Import-Csv -LiteralPath "$($Report.directory)/$Table.tsv" -Delimiter ([char]9)
}
$static = @(Read-AnalysisRows $fluid 'references')
$active = @(Read-AnalysisRows $fluid 'runtime-references')
$usage = @(Read-AnalysisRows $fluid 'usage')
$meal = @(Read-AnalysisRows $food 'usage')
$originalMeal = @(Read-AnalysisRows $food 'archive-usage')
$definitions = @(Read-AnalysisRows $fluid 'recipes')
$overridden = @($definitions.Where({ $_.idRegistered -eq '是' -and $_.selected -eq '否' }))
if ($overridden.Count -ne 11 -or $overridden.Where({$_.registered -ne '否'}).Count -or
    $active.Where({$_.registered -ne '是' -or $_.selected -ne '是'}).Count) {
  throw '来源被覆盖的原件被列成生效配方'
}
if ($active.Where({$_.recipe -eq 'create:crushing/tuff' -and $_.role -eq 'input' -and $_.selectedPack -eq 'mod/createaddition'}).Count -ne 1 -or
    $active.Where({$_.recipe -eq 'create:crushing/netherrack' -and $_.id -eq 'createcybernetics:titaniumnugget' -and !$_.jar}).Count -ne 1) {
  throw '重复或外部覆盖的配方来源错误'
}
$bread = 'create:campfire_cooking/bread'
if ($originalMeal.Where({$_.recipe -eq $bread -and $_.id -eq 'create:dough' -and $_.registered -eq '否'}).Count -ne 1 -or
    $meal.Where({$_.recipe -eq $bread -and $_.kind -eq 'tag' -and $_.id -eq 'c:dough'}).Count -ne 1 -or
    $meal.Where({$_.recipe -eq $bread -and $_.kind -eq 'item'}).Count) { throw '面包反查混入失效的直接引用或漏掉快照的标签成员' }
$milk = Get-Content -LiteralPath "$($fluid.directory)/tag.json" -Raw | ConvertFrom-Json
$bucket = Get-Content -LiteralPath "$($food.directory)/tag.json" -Raw | ConvertFrom-Json
if ($milk.registry -ne 'minecraft:fluid' -or $bucket.registry -ne 'minecraft:item' -or
    (Compare-Object @('minecraft:milk','minecraft:flowing_milk') @($milk.members)) -or
    (Compare-Object @('minecraft:milk_bucket') @($bucket.members)) -or
    $meal.Where({$_.id -eq 'c:milk' -or $_.registry -ne 'minecraft:item'}).Count -or
    $usage.Where({$_.registry -ne 'minecraft:fluid'}).Count -or $usage.Where({$_.id -eq 'c:milk'}).Count -ne 5) {
  throw '同名牛奶标签跨注册表或混入未登记分支'
}
$chocolate = @($usage.Where({$_.recipe -eq 'create:mixing/chocolate'}))
if ($chocolate.Count -ne 2 -or $chocolate.Where({$_.amount -ne '250' -or $_.count}).Count -or
    $chocolate.Where({$_.kind -eq 'fluid' -and $_.role -eq 'output' -and $_.id -eq 'create:chocolate'}).Count -ne 1) {
  throw '巧克力配方的流体单位或数量错误'
}
$outputs = @($static.Where({$_.role -eq 'output' -and $_.registry -eq 'minecraft:fluid'}))
if ($outputs.Count -ne 44 -or $outputs.Where({$_.registered -eq '是'}).Count -ne 40) { throw '原件流体产出或登记数量不符' }
foreach ($row in $outputs) {
  $recipe = $definitions.Where({$_.id -ceq $row.recipe -and $_.jar -ceq $row.jar},'First')[0]
  $json = Get-Content -LiteralPath "$Snapshot/recipes/$($recipe.snapshotFile)" -Raw | ConvertFrom-Json
  if ($row.field -cnotmatch '^results\[(\d+)\]\.id$' -or $row.count -or !$row.amount -or
      $json.results[[int]$Matches[1]].amount -ne [long]$row.amount -or $json.results[[int]$Matches[1]].id -cne $row.id) {
    throw "流体产出与配方原文不同 $($row.recipe)"
  }
}
if ($static.Where({$_.id -eq 'minecraft:convertable_to_mud' -and $_.registry -eq 'minecraft:block'}).Count -ne 1 -or
    $static.Where({$_.field -eq 'chemical_input.tag' -and $_.registry -eq '未知' -and $_.amount -eq '80'}).Count -ne 1 -or
    $static.Where({$_.field -eq 'sequence[2].ingredients[1].fluid' -and $_.id -eq 'powergrid:acid' -and $_.role -eq 'input' -and $_.amount -eq '250'}).Count -ne 1 -or
    $static.Where({$_.field -eq 'ingredients[1].fluids' -and $_.id -eq 'create:potion' -and $_.amount -eq '25'}).Count -ne 3) {
  throw '方块标签、化学品、装配步骤或带组件的流体识别错误'
}
$indices = @{}
foreach ($kind in 'item','block','fluid') {
  $ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  foreach ($entry in (Get-Content -LiteralPath "$Snapshot/registry_runtime/minecraft/$kind/_entries.json" -Raw | ConvertFrom-Json -AsHashtable)) {
    [void]$ids.Add($entry.id)
  }
  $indices["minecraft:$kind"] = $ids
}
$checkedTags = @{}
$represented = @{}
foreach ($row in $active) {
  $represented[$row.recipe] = $true
  $key = "$($row.recipe) $($row.field) $($row.registry) $($row.id)"
  if (!$indices.ContainsKey($row.registry)) { throw "未识别的生效引用 $key" }
  if ($row.kind -eq 'tag') {
    $file = $row.registry.Replace(':','/') + '/' + $row.id.Replace(':','/') + '.json'
    if (!$checkedTags.ContainsKey($file)) {
      $expanded = Get-Content -LiteralPath "$Snapshot/registry_tags_expanded/$file" -Raw | ConvertFrom-Json -AsHashtable
      if ($expanded.registry -cne $row.registry -or $expanded.tag -cne $row.id) { throw "标签身份不一致 $key" }
      $checkedTags[$file] = $true
    }
  } elseif (!$indices[$row.registry].Contains($row.id)) { throw "引用的对象没有登记 $key" }
  if ($row.registry -eq 'minecraft:fluid') {
    if ($row.count -or [long]$row.amount -le 0) { throw "流体单位错误 $key" }
  } elseif ($row.amount -or [long]$row.count -le 0) { throw "物品或方块计数错误 $key" }
}
$withoutFields = @($definitions.Where({$_.idRegistered -eq '是' -and !$represented.ContainsKey($_.id)}) |
  ForEach-Object id | Sort-Object -Unique -CaseSensitive)
$special = @('create:crafting/curiosities/item_copying','create:crafting/curiosities/toolbox_dyeing','create:crafting/light_cord_patterning')
if (Compare-Object $special $withoutFields -CaseSensitive) { throw '缺少静态引用的配方范围变化，请核对原文与代码' }
Write-Host "按注册表逐项核对 $($active.Count) 条生效引用、$($checkedTags.Count) 个标签。另有 $($special.Count) 张特殊配方需查代码。"
$run,$unknown,$wheat,$fluid,$food | Format-List
