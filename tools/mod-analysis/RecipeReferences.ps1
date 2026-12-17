#requires -Version 7.4

function Add-RecipeReference {
  param($Context,[string]$Role,[string]$Field,[string]$Registry,[bool]$IsTag,
    [string]$Value,[long]$Count,$Amount)
  if (!$Value -or $Value -cnotmatch '^#?([a-z0-9_.-]+:)?[a-z0-9_./-]+$') { return }
  if ($Value.StartsWith('#')) { $IsTag = $true; $Value = $Value.Substring(1) }
  if (!$Value.Contains(':')) { $Value = "minecraft:$Value" }
  $kind = if ($IsTag) { 'tag' } elseif ($Registry -eq '未知') { 'unknown' } else { $Registry.Split(':')[1] }
  $Context.edges.Add([pscustomobject][ordered]@{
    recipe=$Context.recipe; role=$Role; field=$Field; registry=$Registry; kind=$kind; id=$Value
    count=if ($Registry -in @('minecraft:item','minecraft:block')) { $Count } else { $null }
    amount=$Amount; jar=$Context.jar; path=$Context.path; conditions=$Context.conditions
    selectedPack=$Context.selectedPack; selected=$Context.selected; comparison=$Context.comparison
    idRegistered=$Context.idRegistered; registered=$Context.registered
  })
}

function Get-ReferenceRegistry($Node,[string]$Key,[string]$Field,[string]$RecipeType,[string]$Role) {
  if ($Key -in 'fluid','fluids','fluid_tag' -or $Node.type -in 'fluid_tag','fluid_stack') { return 'minecraft:fluid' }
  if ($Node.type -eq 'neoforge:block_tag') { return 'minecraft:block' }
  if ($Key -eq 'item') { return 'minecraft:item' }
  if ($Field -eq 'effect' -and $RecipeType -eq 'jeed:effect_provider') { return 'minecraft:mob_effect' }
  if ($Field -eq 'chemical_input') { return '未知' }
  if ($Node.Contains('amount')) {
    if ($Node.type -in 'neoforge:single','neoforge:tag','neoforge:components' -or
        ($Role -eq 'output' -and $RecipeType -match '^(create:(mixing|emptying|compacting)|createdieselgenerators:(basin_fermenting|bulk_fermenting|casting|distillation))$')) {
      return 'minecraft:fluid'
    }
    return '未知'
  }
  if ($Role -in 'input','output','intermediate') { return 'minecraft:item' }
  return '未知'
}

function Find-RecipeReferences {
  param($Context,$Node,[string]$Field,[string]$Role,[long]$Count = 1,[int]$Depth = 0,[string]$RecipeType)
  if ($Depth -gt 32) { throw "嵌套超过 32 层 $Field" }
  if ($Node -is [Collections.IDictionary]) {
    $recipeRoot = !$Field -or $Field -cmatch '^sequence\[\d+\]$'
    if ($recipeRoot) { $RecipeType = $Node.type }
    if ($Node['count'] -is [long] -or $Node['count'] -is [int]) { $Count *= $Node['count'] }
    foreach ($key in $Node.Keys) {
      $child = $Node[$key]
      $path = if ($Field) { "$Field.$key" } else { $key }
      if ($key -in 'conditions','neoforge:conditions','components','nbt','pattern','count','amount','type','chance') { continue }
      $next = $Role
      if ($recipeRoot) {
        $next = switch -Regex ($key) {
          '^(result|results|output|outputs|ores|spoils)$' { 'output'; break }
          '^(key|input|inputs|ingredient|ingredients|base|addition|template|catalyst|item_input|chemical_input|providers)$' { 'input'; break }
          '^transitional_item$' { 'intermediate'; break }
          default { 'unknown' }
        }
      }
      $times = $Count
      if ($Field -eq 'key' -and $Context.pattern) {
        $times = [regex]::Matches($Context.pattern,[regex]::Escape($key)).Count
      }
      if ($key -in 'item','tag','id','fluid','fluids','fluid_tag' -and
          ($child -is [string] -or ($key -eq 'fluids' -and $child -is [array]))) {
        $registry = Get-ReferenceRegistry $Node $key $Field $RecipeType $next
        $values = @($child)
        for ($i=0; $i -lt $values.Count; $i++) {
          $location = if ($child -is [array]) { "$path[$i]" } else { $path }
          Add-RecipeReference $Context $next $location $registry ($key -in 'tag','fluid_tag') $values[$i] $times $Node['amount']
        }
      } elseif ($child -is [Collections.IDictionary] -or $child -is [array] -or
          ($child -is [string] -and $next -ne 'unknown' -and ($recipeRoot -or $Field -eq 'key'))) {
        Find-RecipeReferences $Context $child $path $next $times ($Depth+1) $RecipeType
      }
    }
  } elseif ($Node -is [array]) {
    for ($i=0; $i -lt $Node.Length; $i++) {
      Find-RecipeReferences $Context $Node[$i] "$Field[$i]" $Role $Count ($Depth+1) $RecipeType
    }
  } elseif ($Node -is [string] -and $Role -ne 'unknown') {
    Add-RecipeReference $Context $Role $Field 'minecraft:item' $false $Node $Count $null
  }
}

function Get-TagClosure {
  param($Definitions,[string]$Registry,[string[]]$Seeds,[switch]$Reverse)
  $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  $queue = [Collections.Generic.Queue[string]]::new()
  foreach ($seed in $Seeds) { if ($seed -and $seen.Add($seed)) { $queue.Enqueue($seed) } }
  while ($queue.Count) {
    $key = $queue.Dequeue()
    foreach ($edge in $Definitions) {
      if ($edge.registry -cne $Registry -or !$edge.nested) { continue }
      if ($Reverse) {
        if ($edge.member -cne $key) { continue }
        $next = $edge.tag
      } else {
        if ($edge.tag -cne $key) { continue }
        $next = $edge.member
      }
      if ($seen.Add($next)) { $queue.Enqueue($next) }
    }
  }
  return @($seen | Sort-Object -CaseSensitive)
}
