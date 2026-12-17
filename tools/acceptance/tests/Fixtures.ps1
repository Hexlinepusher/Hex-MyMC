#requires -Version 7.4

function Install-DataFixture {
  param([string]$Project,[string]$Mode)
  $source = "$Project/src/dataGen/java/io/github/hexlinepusher/newhorizons_core/data"
  $anchor = 'register(event, resources);'
  $text = Get-Content -LiteralPath "$source/CoreData.java" -Raw
  if (!$text.Contains($anchor) -or (Test-Path -LiteralPath "$Project/.git")) {
    throw '样例只能装入一次性工程副本'
  }
  [IO.File]::WriteAllText("$source/CoreData.java",$text.Replace($anchor,$anchor + [char]10 + '    SampleProviders.register(event, resources);'))
  Copy-Item -LiteralPath "$Project/tools/acceptance/tests/fixtures/SampleProviders.java" -Destination $source
  [void][IO.Directory]::CreateDirectory("$Project/run/data")
  [IO.File]::WriteAllText("$Project/run/data/fixture.txt",$Mode)
}

function Initialize-RecipeSample {
  param($Run,[string]$Project,[string]$Record,$Expected)
  $recipe = 'data/newhorizons_core/recipe/paper_from_feather.json'
  $sample = 'E25361794E0DC2D1406B883F7F85BB7E43702A635426489EA30F5B9DE5893695'
  if ($Run.fixture -eq 'Borrowed') {
    $foreign = "$Project/tools/acceptance/probe/src/main/resources/$recipe"
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $foreign))
    [IO.File]::WriteAllText($foreign,'{"type":"minecraft:crafting_shapeless","ingredients":[{"item":"minecraft:feather"}],"result":{"id":"minecraft:paper","count":2}}')
    Copy-Item -LiteralPath $foreign -Destination "$Record/borrowed.json"
    return
  }
  $Expected[$recipe] = $sample
  $mode = if ($Run.fixture -eq 'MissingProvider') { 'MissingProvider' } else { 'Paper' }
  Install-DataFixture $Project $mode
  if ($Run.fixture -eq 'StaleCache') {
    $warm = Join-Path (Split-Path -Parent $Project) 'warm'
    Restore-VerificationInputs $Record $warm -FreshGeneration
    Install-DataFixture $warm 'Paper'
    Invoke-RecordedGradle $Run $warm "$Record/first.log" @('runData')
    $file = "$warm/src/generated/resources/$recipe"
    if ((Get-FileHash -LiteralPath $file).Hash -ne $sample) { throw '羽毛制纸原始生成结果已偏离对照' }
    $content = [IO.File]::ReadAllText($file).Replace('"count": 2','"count": 3')
    [IO.File]::WriteAllText($file,$content)
    Invoke-RecordedGradle $Run $warm "$Record/warm.log" @('runData')
    Copy-Item -LiteralPath $file -Destination "$Record/warm.json"
    if ((Get-Content -LiteralPath $file -Raw | ConvertFrom-Json).result.count -ne 3) {
      throw '有缓存时没有复现手改产量被保留'
    }
    $Expected[$recipe] = (Get-FileHash -LiteralPath $file).Hash
  }
  if ($Run.fixture -in 'MissingResource','MissingArchive') {
    $task = if ($Run.fixture -eq 'MissingResource') { 'processResources' } else { 'jar' }
    Add-Content -LiteralPath "$Project/build.gradle" -Value "tasks.named('$task') { exclude '$recipe' }"
  }
}

function Test-RecipeOutput {
  param($Run,[string]$Project,[string]$Record)
  $path = "$Project/src/generated/resources/data/newhorizons_core/recipe/paper_from_feather.json"
  if ($Run.fixture -eq 'Borrowed') {
    if (Test-Path -LiteralPath $path) { throw '借用样例的核心模组中不应有此配方' }
    return
  }
  if (!(Test-Path -LiteralPath $path)) { throw '未生成 paper_from_feather，请检查生成器登记' }
  Copy-Item -LiteralPath $path -Destination "$Record/recipe.json"
  $data = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
  if ($data.type -cne 'minecraft:crafting_shapeless' -or $data.ingredients.Count -ne 1 -or
      $data.ingredients[0].item -cne 'minecraft:feather' -or $data.result.id -cne 'minecraft:paper' -or $data.result.count -ne 2) {
    throw '配方应使用一根羽毛并产出两张纸'
  }
}
