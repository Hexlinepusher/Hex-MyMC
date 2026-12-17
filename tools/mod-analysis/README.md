# 外部模组分析

从[子项目模板](template/README.md)复制一个独立目录，以实际模组 ID 命名。一个目录对应一个上游模组，功能页分别回答保留、替换或舍弃某项功能的影响。分析材料留在本地。核心模组的构建和运行均不读取这些目录。

## 一项功能怎样查清

| 起点 | 要回答的问题 | 留下的依据 |
| --- | --- | --- |
| 目标行为和来源 | 需要保留什么，原模组是否继续加载，分析哪一个构建 | 在入口限定范围。[来源](template/upstream/来源.md)记录原件位置、完整哈希、版本、修订和分文件许可。源码与 JAR 对不上时标为线索 |
| 模组入口、注册和资源 | 哪个定义参与了行为，哪些机制由其他功能共用 | 在[功能页](template/features/功能分析.md)用注册表和完整 ID 定位对象，以类、方法和描述符定位实现，附文件或条目路径 |
| 使用者与调用路径 | 改动后哪些行为会变，哪些必须保留 | 从输入追到选择、运算和状态变化，再从定义反查调用者、标签、配方、事件、条件及资源。记录未查明的动态调用 |
| 有竞争的解释 | 如何用一次对照区分它们 | [验证记录](template/experiments/验证记录.md)固定环境、配置、输入、预期与实际观察。没有运行环境时写下待做的最小实验 |
| 功能取舍 | 需要带走哪些定义、算法、数据和资源，哪些可以替换 | 建议逐项链接到证据。在入口写明已验证范围、未决问题与下一步。更换原件时保留旧证据，重查受影响的判断 |

例如，判断小麦研磨能否单独取用时，从配方追到石磨读取者、逐份概率计算和面粉模型，再从粉碎轮查回备用研磨路径。检验两份额外产物各有 25% 概率时，可用 0.1、0.8 作为两次输入，预期只多一份。石磨版本变化时还要核对旧库存怎样清理，避免遗留或吞掉物品。

只有 JAR 时先用 JDK 21 的 `javap -classpath <JAR> -p -s -c <完整类名>` 核对调用与字段，再用 `jdeps -verbose:class -filter:none` 缩小检索范围。缺类先核对依赖和内嵌 JAR。还原代码写在 `derived/`，记录工具版本，关键分支回查字节码。本地尝试放在 `experiments/`。取用前分别核对代码、资源的许可和署名，按[共同约定](../../README.md#取用与变更)交接。

## 新建子项目和查询

在仓库根目录用 PowerShell 7.4 或更高版本运行。以下示例假设上游原件已放在本机 `Hex-MyMC\upstream` 下，按实际文件名调整。先复制模板，填写 `upstream/来源.md`。

```powershell
$homeDir = Join-Path $env:LOCALAPPDATA 'Hex-MyMC'
$project = Join-Path $homeDir 'mod-analysis/createaddition'
if (Test-Path -LiteralPath $project) { throw '请选择新目录' }
[void][IO.Directory]::CreateDirectory((Split-Path -Parent $project))
Copy-Item -LiteralPath ./tools/mod-analysis/template -Destination $project -Recurse
```

每次查询给出要一起核对的 JAR，第一份是主要研究对象。可用 `-ExpectedHash` 按相同顺序传入事先记录的完整 SHA-256。工具按字面路径读取文件，只解析归档和快照，不加载其中的 Java 类。

```powershell
$tool = './tools/mod-analysis/Invoke-ModAnalysis.ps1'
$main = "$homeDir/upstream/createaddition-1.7.2.jar"
& $tool -Project $project -Jar $main -RecipeType 'createaddition:rolling'
$files = @($main, "$homeDir/upstream/powergrid-mc1.21.1-0.6.2.jar",
  "$homeDir/upstream/createdieselgenerators-1.21.1-1.3.16.jar", "$homeDir/upstream/create-1.21.1-6.0.10.jar")
$report = & $tool -Project $project -Jar $files -Snapshot "$homeDir/dump" `
  -RecipeType 'createaddition:rolling' -Tag 'c:wires/copper' -Item 'createaddition:copper_wire'
Import-Csv -LiteralPath "$($report.directory)/usage.tsv" -Delimiter ([char]9)
```

### 反查时先确定注册表

`-RecipeType` 和 `-RecipeId` 缩小 `focus.tsv`。按 ID 查一张配方时，`usage.tsv` 列出它的输入、产物与字段。对象或标签查询覆盖所给归档的全部配方类型，也可以和配方 ID 一起查，结果取并集。

```powershell
$base = @{ Project=$project; Jar=$files; Snapshot="$homeDir/dump" }
$milk = & $tool @base -Tag 'c:milk' -TagRegistry 'minecraft:fluid'
$bucket = & $tool @base -Tag 'c:milk'
$chocolate = & $tool @base -Fluid 'create:chocolate'
$bread = & $tool @base -Item 'create:dough'
$mud = & $tool @base -Tag 'minecraft:convertable_to_mud' -TagRegistry 'minecraft:block'
Import-Csv -LiteralPath "$($bread.directory)/usage.tsv" -Delimiter ([char]9)
```

`-Tag` 默认查物品标签，搭配 `-Fluid` 时默认查流体标签。`-Item` 和 `-Fluid` 分别反查同一注册表的直接引用与标签输入。快照查询通过标签的最终成员确定对象是否能通过该标签进入配方。只给标签时，快照结果列直接引用它的配方。原件结果另沿归档中静态声明的上层标签反查，保留条件、嵌套和覆盖仍需核实的线索。

例如，旧快照中 `c:milk` 在物品表中包含牛奶桶，在流体表中包含牛奶及流动牛奶。巧克力配方引用后者，输入和产出各为 250 单位流体。物品数量见 `count`，流体用量见 `amount`。装配步骤记录单步数量。概率、循环和自定义运行逻辑另查实现。[字段解析](RecipeReferences.ps1)无法确认注册表时保留原文位置，列入 `unknown-registry.tsv`。

### 分清原件与生效定义

`-Snapshot` 指向一次完整导出的根目录。工具按配方 ID 关联 `recipes/_sources.json`、`recipes/_runtime_recipes.json` 和选中的配方原文。按注册表和标签 ID 查 `registry_tags_expanded/` 与 `tags/_resource_stacks/`。缺少快照时，登记状态保持未知。

| 结果 | 怎样阅读 |
| --- | --- |
| `manifest.json`、`entries.tsv` | 查询范围、输入指纹、归档条目、内嵌 JAR、声明、解析异常和无法核实最终成员的标签 |
| `recipes.tsv`、`focus.tsv` | 每个原件的文件和加载条件。`idRegistered` 只说明同名 ID 已登记。`selectedPack` 是快照来源。`registered` 为是还要求来源、JSON 内容与序列化器一致 |
| `references.tsv`、`archive-usage.tsv` | 归档内的全部已识别引用及本次命中项，保留被替代和未登记的定义 |
| `runtime-references.tsv`、`usage.tsv` | 有快照时，按唯一 ID 取生效配方的全部已识别引用和本次命中项。若覆盖来自其他包，保留快照路径和来源包，JAR 栏留空。没有快照时只写原件查询到 `usage.tsv` |
| `tags.tsv`、`tag.json` | 原始标签定义、指定注册表中的静态关系、快照来源和最终成员 |
| `unmatched-runtime.tsv` | 快照中已登记、给定归档中没有同名文件的配方。此类 ID 未进入反查范围 |

摘要中 `focused` 按文件计数，`registeredIds` 按已登记的唯一 ID 计数，`registered` 按确认使用了所给原件定义的唯一 ID 计数。例如面包配方在别的包里改为使用 `c:dough`，查原件仍能看到 `create:dough`，快照则会给出实际标签和来源。游戏运行效果还需按具体行为复测。

结果保存在子项目的 `derived/`。目录包含主模组版本、原件与本次输入的指纹。查询、原件、使用的快照内容或工具改变时会另存结果。复用前核对 `checksums.json`。

## 用历史快照核对影响

[Test-ModAnalysis.ps1](Test-ModAnalysis.ps1) 接收 `-Projects`（含 `create`、`createaddition` 两个模板副本）、`-Snapshot`、`-Create`、`-Addition`、`-PowerGrid` 和 `-Diesel`。脚本固定了四份原件的哈希及以下对照。其他版本请直接运行查询。

- 原件含 16 张轧制配方，样本快照登记 11 张。另 5 张带有与沉浸工程相关的条件。修改条件需在对应环境重查登记和实际匹配。
- 铜线标签由两份包提供，成员为 `createaddition:copper_wire` 和 `powergrid:wire`。修改线轴配方只改变这一个使用者。扩充标签还会影响线圈、绝缘铜线和万用表的候选输入。
- 轧制铜板和柴油动力兼容配方直接产出原铜线。修改标签不会重写产物 ID。柴油动力这一路还需检查创想附加的加载条件。
- 四份样本有 239 份粉碎配方文件，快照中有 82 个对应 ID 登记，81 个采用给定归档的定义。地狱岩粉碎采用另一包提供的定义。
- 对照全部 44 条流体产出及其数量，检查牛奶同名标签、泥巴的方块标签、装配注液和面包配方覆盖。`chemical_input.tag` 的化学品注册表在这批材料中留待核实。
