# 新视野：核心

「新视野：核心」是面向 Minecraft 1.21.1 的 NeoForge 模组，注册 ID 为 `newhorizons_core`。本仓库维护核心模组的代码、数据、资源、测试和构建流程。当前版本提供可加载的模组入口，尚未添加玩法内容。

## 快速开始

安装 64 位 JDK 21，在仓库根目录打开 PowerShell。第一次构建需要联网下载依赖。

```powershell
.\gradlew.bat build
.\gradlew.bat runGameTestServer
.\gradlew.bat runClient
```

前两条命令分别验证成品和服务端加载。最后一条启动独立客户端，可在模组列表查看名称和版本。成品生成在 `build/libs/`。开发环境采用 NeoForge 21.1.268。

## 文档索引

- [命令说明](DOCUMENTS/Commands.md)涵盖环境核对、各类运行任务、日志和提交前检查。
- [技术栈](DOCUMENTS/TechStack.md)记录版本来源、工具职责与升级注意事项。
- [从一个游戏对象查到代码和数据](DOCUMENTS/ReadingMinecraft.md)用铁锭、铁块和龙息说明如何阅读当前版本源码。
- [工作区规范](CLAUDE.md)说明过程资料、技术文档与各级 README 的分工。
- [变更日志](CHANGELOG.md)记录对使用者和开发者有影响的变化。

## 构建与加载

[构建属性](gradle.properties)提供版本和模组 ID。[构建脚本](build.gradle)展开[元数据模板](src/main/templates/META-INF/neoforge.mods.toml)，将成品元数据放到 JAR 内的 `META-INF/neoforge.mods.toml`。NeoForge 依据元数据和 [Java 入口](src/main/java/io/github/hexlinepusher/newhorizons_core/NewHorizonsCore.java)上的 `@Mod` 加载模组。两处 ID 要一致。

普通开发运行加载主源码集。GameTest 运行额外加载游戏测试源码和结构模板。JUnit 直接读取打包结果，检查开发测试文件没有进入成品。客户端、普通服务端、数据生成和游戏测试分别使用独立目录。

## 目录

| 路径 | 职责 |
| --- | --- |
| `src/main/java/` | 模组 Java 代码 |
| `src/main/templates/` | 构建时填入版本和 ID 的元数据模板 |
| `src/main/resources/` | 按需添加的手写资源和数据 |
| `src/generated/resources/` | 数据生成器的输出，按需生成 |
| `src/test/` | JUnit 成品检查 |
| `src/gameTest/` | 游戏内测试代码与场景 |
| `gradle/` | Gradle Wrapper 和构建 JVM 要求 |
| `.github/workflows/` | 工作区文件检查与模组自动验证 |
| `DOCUMENTS/`、`.docs/` | 正式说明和本地工作资料 |
| `build/`、`run/` | 本地构建产物及各个开发进程的运行数据，Git 忽略 |

## 许可证

本项目采用 [GPL-2.0-only](LICENSE)。
