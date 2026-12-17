# 新视野：核心

「新视野：核心」是面向 Minecraft 1.21.1 的 NeoForge 模组，注册 ID 为 `newhorizons_core`。本仓库维护核心模组的代码、数据、资源、测试和构建流程。当前版本提供可加载的模组入口，尚未添加玩法内容。

## 快速开始

安装 64 位 JDK 21，在仓库根目录打开 PowerShell。第一次构建需要联网下载依赖。

```powershell
.\gradlew.bat build
.\gradlew.bat runGameTestServer
.\gradlew.bat runClient
```

前两条命令分别验证代码与成品、开发服加载。最后一条从开发源码启动客户端，可在模组列表查看名称和版本。成品生成在 `build/libs/`。开发环境采用 NeoForge 21.1.268。

## 文档索引

- [命令说明](DOCUMENTS/Commands.md)涵盖环境核对、各类运行任务、日志和提交前检查。
- [技术栈](DOCUMENTS/TechStack.md)记录版本来源、工具职责与升级注意事项。
- [从一个游戏对象查到代码和数据](DOCUMENTS/ReadingMinecraft.md)用铁锭、铁块和龙息说明如何阅读当前版本源码。
- [工作区规范](CLAUDE.md)说明过程资料、技术文档与各级 README 的分工。
- [变更日志](CHANGELOG.md)记录对使用者和开发者有影响的变化。

## 构建与加载

[构建属性](gradle.properties)提供版本和模组 ID。[构建脚本](build.gradle)展开[元数据模板](src/main/templates/META-INF/neoforge.mods.toml)，将成品元数据放到 JAR 内的 `META-INF/neoforge.mods.toml`。NeoForge 依据元数据和 [Java 入口](src/main/java/io/github/hexlinepusher/newhorizons_core/NewHorizonsCore.java)上的 `@Mod` 加载模组。两处 ID 要一致。

普通开发运行加载主源码集。`runData` 额外加载数据生成器，`runGameTestServer` 额外加载游戏测试与结构。各进程使用独立工作目录。构建时按[质量检查配置](gradle/quality.gradle)复核格式、空值错误、类引用、成品内容和测试隔离。

日常调试可直接使用 Wrapper。要留下可复查的记录或验证指定成品时，按[验收命令](DOCUMENTS/Commands.md#按改动验收)选场景。验收工具从本次输入恢复副本，独立 GameTest 从 `mods/` 加载同一份 JAR。普通客户端、普通专用服和人工判断另有记录。

## 目录

| 路径 | 职责 |
| --- | --- |
| `src/main/java/` | 模组 Java 代码 |
| `src/main/templates/` | 构建时填入版本和 ID 的元数据模板 |
| `src/main/resources/` | 按需添加的手写资源和数据 |
| `src/dataGen/` | 生成器登记、输出路径和翻译键查重 |
| `src/generated/resources/` | 数据生成器的输出，按需生成 |
| `src/test/` | JUnit 成品、引用规则和故障样例 |
| `src/gameTest/` | 游戏内测试代码与场景 |
| `gradle/` | Gradle Wrapper、构建 JVM 要求和质量检查 |
| [tools/acceptance/](tools/acceptance/README.md) | 选择用例、验收成品、复测和还原记录 |
| [tools/diagnostics/](tools/diagnostics/README.md) | 按需复核依赖和测量性能 |
| [tools/mod-analysis/](tools/mod-analysis/README.md) | 外部模组分析流程、子项目模板和配方与标签核对工具 |
| `.github/workflows/` | 工作区文件检查与模组自动验证 |
| `DOCUMENTS/`、`.docs/` | 正式说明和本地工作资料 |
| `build/`、`run/` | 本地构建产物及各个开发进程的运行数据，Git 忽略 |

## 共同开发约定

### 从规格找到实现

需求写明目标、范围和验收标准，设计补足对象关系、行为和约束。先按主题逐层细分，再按对象类型安排实现，深度由具体内容决定。主题特有的规则写在对应目录的 README。关键预期依据规格独立写进测试，避免注册和生成同时漏项却互相印证。

基础包为 `io.github.hexlinepusher.newhorizons_core`。包名用小写英文，类与接口用大驼峰，方法、普通字段、参数和局部变量用小驼峰，单位需要区分时写进名称，如 `durationTicks`。常量与静态注册字段用大写下划线。自有注册项使用 `newhorizons_core` 命名空间，路径用小写英文、数字和下划线。以注册表和完整 ID 一起定位对象。

每项定义只有一处创建声明。注册按类型组织，使用 `DeferredRegister` 接入模组事件总线，注册完成前传递键或延迟引用。反复使用的内容定义由主题维护，注册与生成共用。只展开明确选用的形态和加工规则。手写与生成文件分别进入上表中的资源目录，每个成品路径只由一处提供。共享语言文件按键汇总，修改生成输入时一并审阅输出。

以尚未加入的锡块为例，假设它可放置，用合适工具开采会掉落自身。

| 需要定位 | 位置与验证 |
| --- | --- |
| 定义和行为 | `materials.naturalmetals.block.NaturalMetalBlocks.TIN_BLOCK` 登记方块，特殊行为留在同包。`materials.naturalmetals.item.NaturalMetalItems.TIN_BLOCK` 登记指向它的 `BlockItem`。两张表分别使用 `newhorizons_core:tin_block`。 |
| 显示 | 在 `assets/newhorizons_core/` 核对 `blockstates/tin_block.json`、`models/block/tin_block.json`、`models/item/tin_block.json`、`textures/block/tin_block.png` 和 `lang/zh_cn.json` 中的 `block.newhorizons_core.tin_block`。客户端复看名称、图标和世界模型。 |
| 行为 | 检查 `data/newhorizons_core/loot_table/blocks/tin_block.json` 和采掘标签。成品测试查文件，GameTest 分表查注册与关联，再验证放置及掉落的种类和数量。 |

### 引用和运行环境

使用方引用提供方约定的对象、数据或接口。植物掉落锡块时，掉落表归植物主题，引用锡块物品 ID。材料无需反向依赖植物。共同决定状态的机制在所属主题约定输入、状态归属和使用方。变更时核对直接引用，也沿标签、事件、加载条件与实际调用反查间接影响。

客户端专属实现放到所属主题的 `client` 子包，负责界面、渲染与按键。专用服务端独有实现放在 `dedicated` 子包。其他通用代码需能在两端加载，两端专属实现可以依赖通用代码。单人及联机游戏的世界和库存变化均由逻辑服务端决定。例如采收粒子在客户端显示，掉落逻辑不得直接引用客户端类。自动检查类引用和服务端行为，联机确认同步与可见效果。

JUnit 与 GameTest 的辅助代码和样例跟随各自源码集，独立实验用副本。测试类、场景、缓存和调试材料不得混入成品。一次验证的范围、输入、结果和未验证项随当轮记录保留。

### 取用与变更

取用外部实现时，在本地实现所属目录的 README 记下上游项目、版本、修订或归档哈希、原路径和符号、许可与署名依据、本地位置、取用原因和改动范围。例如评估 NeoForge 的 `DeferredRegister.Items.registerSimpleBlockItem(Holder<Block>, Item.Properties)` 时，定位到对应版本的 `DeferredRegister.java`、文件头和具体重载，分清保留的路径提取与本地改写的异常处理。自动核对哈希与差异，人工复核取舍和随包声明。升级时从原取用版本分别比较上游和本地变化。

按可独立验证的目的组织改动，实现、资源与测试合并审阅，纯格式整理单列。版本取自 `mod_version`，沿用语义化版本。影响使用者的变化写入[变更日志](CHANGELOG.md)的 `Unreleased`，发布时归入对应版本。开发期逐项声明兼容范围。

译名调整只影响语言资源和显示，公开 Java 字段改名还要查调用方。若改动已发布的锡块注册名，分别核对方块与物品的旧名、新名、代码、资源、配方、掉落、标签和脚本。说明迁移方式和适用版本。承诺旧存档兼容时，用旧世界副本验证已放置的方块、背包及容器物品，保存、重启后复查状态、数量、放置和掉落。未验证的升级路径明示待验证。

## 许可证

本项目采用 [GPL-2.0-only](LICENSE)。
