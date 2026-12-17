# src/

存放「新视野：核心」的模组源码、资源、数据生成器和测试。

## 文档索引

- [技术栈](../DOCUMENTS/TechStack.md)
- [命令说明](../DOCUMENTS/Commands.md)
- [从一个游戏对象查到代码和数据](../DOCUMENTS/ReadingMinecraft.md)
- [外部模组分析](../tools/mod-analysis/README.md)

## 对外接口

NeoForge 根据 `META-INF/neoforge.mods.toml` 中的模组声明和 [NewHorizonsCore](main/java/io/github/hexlinepusher/newhorizons_core/NewHorizonsCore.java) 上的 `@Mod` 加载「新视野：核心」。两处使用同一个模组 ID `newhorizons_core`。

[构建脚本](../build.gradle)读取[构建属性](../gradle.properties)，将模组 ID、版本和依赖版本填入[模组声明模板](main/templates/META-INF/neoforge.mods.toml)。构建出的 JAR 包含模组声明、正式代码、资源和许可证。

开发客户端和专用服务端加载 `main`。`runData` 额外加载 `dataGen`，将生成的资源写入 `generated/resources/`。`runGameTestServer` 额外加载 `gameTest`，在测试服中运行本模组的用例。生成器、测试代码和测试场景均不随模组发布。

## 内部设计

### 源码组织

需求写明要实现的内容和验收标准，设计说明对象之间的关系、行为和限制。实现时先按主题划分，主题下可以再分子主题，然后按物品、方块、实体等对象类型组织代码。划分到哪一层，取决于主题的规模和内容。

使用方负责引用其他主题提供的对象、数据或接口。修改定义时，除了查找直接引用，还要核对标签、事件订阅和加载条件。改动已发布的注册名时，说明对旧存档的影响。需要兼容旧存档时，注明迁移方式和适用版本，用旧世界的副本验证。

取用外部实现时，在所属目录的 README 说明取用原因、本地位置和改动范围。注明上游项目、版本、修订号或文件哈希、原路径和符号，以及许可与署名要求。

### 命名与注册

基础包为 `io.github.hexlinepusher.newhorizons_core`。包名用小写英文，类和接口用大驼峰，方法、普通字段、参数和局部变量用小驼峰，常量和静态注册字段用大写下划线。容易混淆的单位写进名称，如 `durationTicks`。

自有注册项使用 `newhorizons_core` 命名空间，路径用小写英文、数字和下划线。用注册表和完整 ID 一起定位对象。按注册表分别建立 `DeferredRegister`，接入模组事件总线。注册完成前传递键或延迟引用。

每个对象只在一处声明。注册和数据生成需要共用的定义由所属主题维护，只生成设计中选定的形态和加工规则。

### 资源与数据生成

手写资源放在 `main/resources/`。生成资源放在 `generated/resources/`，改动时修改相应的生成器或输入，再[重新生成](../DOCUMENTS/Commands.md#数据生成)。两个目录下，`assets/` 存放客户端资源，`data/` 存放服务端数据。

每个输出路径只由一处提供。多个主题共用同一份语言文件时，先汇总翻译键，再由一个生成器写入。手写资源与生成资源重名时，`processResources` 会报错。

生成器之间的覆盖发生在资源处理之前，构建时只能看到最后留下的文件。[GeneratedPathCheck](dataGen/java/io/github/hexlinepusher/newhorizons_core/data/GeneratedPathCheck.java) 在 `GatherDataEvent` 中取得已登记的生成器，在每次调用 `CachedOutput.writeIfNeeded` 前检查目标路径。如果不同生成器写入同一路径，即使内容相同也会中止生成，报告冲突路径和双方名称。为避免重试时沿用旧结果，检查程序会清除双方的缓存记录。直接写文件会绕过这项检查。

这项检查通过反射读取 `DataGenerator.providersToRun`，按生成器名称的 SHA-1 定位 `.cache/` 下的记录。升级游戏或框架时，核对该字段和 `HashCache` 的文件命名方式。

### 客户端与服务端

界面、渲染和按键等客户端代码放在所属主题的 `client` 子包。专用服务端独有的实现放在 `dedicated` 子包。两端都可以引用通用代码，通用代码必须能在两端加载。单人和联机游戏中的世界与库存变化都由[逻辑服务端](https://docs.neoforged.net/docs/1.21.1/concepts/sides/)决定。

### 测试与检查

- [ArchitectureTest](test/java/io/github/hexlinepusher/newhorizons_core/ArchitectureTest.java) 检查正式代码的类引用，防止通用代码依赖某一端的专属类型，或两端的专属实现相互引用。
- [ModArchiveTest](test/java/io/github/hexlinepusher/newhorizons_core/ModArchiveTest.java) 核对成品的模组 ID、名称、版本和许可证，逐份比对生成资源、处理后的资源和 JAR 内容，检查是否混入测试、生成器或其他开发文件。
- [CoreLoadingGameTest](gameTest/java/io/github/hexlinepusher/newhorizons_core/gametest/CoreLoadingGameTest.java) 使用[测试场景](gameTest/resources/data/newhorizons_core/structure/core_loading_test.nbt)，按模组 ID 确认测试服已加载本模组。

成品检查能发现打包时漏掉的文件。要发现生成器本身少生成了什么，测试中应根据规格独立写出预期。客户端显示和联机同步分别在开发客户端和[独立联机环境](../DOCUMENTS/Commands.md#独立联机)中验证。

## 目录结构

```text
@/src/
├── main/
│   ├── java/             # 模组源码
│   ├── resources/        # 手写资源和数据，按需建立
│   └── templates/        # 模组声明模板
│
├── dataGen/
│   └── java/             # 数据生成器和生成路径检查
├── generated/
│   └── resources/        # 生成的资源和数据
│
├── test/
│   └── java/             # JUnit 测试
├── gameTest/
│   ├── java/             # 游戏内测试
│   └── resources/        # 测试场景
│
└── README.md             # 本目录说明
```
