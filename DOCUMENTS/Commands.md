# 开发与验证命令

在仓库根目录打开 PowerShell。以下命令使用仓库自带的 Gradle Wrapper。Linux 和 macOS 将 `.\gradlew.bat` 换成 `bash ./gradlew`。

## 第一次运行

安装 64 位 JDK 21。首次解析 Minecraft 和 NeoForge 开发依赖需要联网，准备开发源码需要较长时间。

```powershell
.\gradlew.bat --version
.\gradlew.bat build
```

`build` 编译主代码、生成元数据、打包并运行 JUnit。成品位于 `build/libs/`，文件名由 `mod_id` 和 `mod_version` 决定。JUnit 报告位于 `build/reports/tests/test/index.html`。

### Windows 上有多个 Java 版本

Wrapper 可以由旧 Java 启动，构建进程与游戏要求 Java 21。如果启动器版本过旧或控制台中文乱码，先用 `Get-Command javac.exe` 确认编译器位置。若该程序确实位于 JDK 21 的 bin 目录，可在当前终端执行以下命令。

```powershell
$compiler = (Get-Command javac.exe -ErrorAction Stop).Source
& $compiler -version
$env:JAVA_HOME = Split-Path -Parent (Split-Path -Parent $compiler)
.\gradlew.bat --version
```

检查 `Launcher JVM` 和 `Daemon JVM`。后者可能显示构建所要求的版本条件。运行 `.\gradlew.bat javaToolchains` 可列出已发现的本机 JDK。关闭终端后，本次环境变量设置失效。

## 调试

| 命令 | 用途 | 工作目录 |
| --- | --- | --- |
| `.\gradlew.bat runClient` | 从开发源码启动客户端，在模组列表核对名称与版本 | `run/client/` |
| `.\gradlew.bat runServer` | 启动无图形界面的普通专用服务端 | `run/server/` |
| `.\gradlew.bat runGameTestServer` | 启动游戏测试服务器，测试结束后自动退出 | `run/gameTestServer/` |
| `.\gradlew.bat runData` | 加载本模组的数据生成器，结果写入 `src/generated/resources/` | `run/data/` |
| `.\gradlew.bat test` | 重新检查成品 JAR，输入未变化时可复用上次结果 | `build/test-results/test/` |

普通服务端首次启动可能生成 `eula.txt` 后退出。阅读条款后由运行者本人决定是否接受。GameTest 使用独立工作目录。每个游戏进程的日志都在其工作目录的 `logs/latest.log` 中。

在 IDE 调试时用根目录的 Gradle 项目导入。修改构建脚本或依赖后刷新 Gradle。需要跟踪启动过程时，在 IDE 打开相应的 NeoForge 运行配置并选择调试，入口和源码位置见[源码阅读指南](ReadingMinecraft.md)。

## 提交前检查

```powershell
.\gradlew.bat runData
git status --short --untracked-files=all -- src/generated/resources
.\gradlew.bat build runGameTestServer
```

1. 审阅生成资源的新增、变化和删除。将需要发布的资源与生成代码一同纳入版本管理。`.cache/` 仅供生成器使用。空模组尚无生成器，零个输出文件是预期结果。
2. 在 JUnit 报告中核对 `ModArchiveTest` 确实执行。它会检查最终 JAR 中的入口、元数据、许可证和测试文件隔离。
3. 在 GameTest 日志中确认 `newhorizons_core` 已加载、至少一项必需测试通过，并核对进程退出状态。场景文件在 `src/gameTest/resources/data/newhorizons_core/structure/`。
4. 涉及模型、渲染、界面或输入时，另行运行客户端检查实际表现。涉及联网同步时，需要独立客户端与普通专用服务端联合验证。

[模组检查工作流](../.github/workflows/verify-mod.yml) 在推送 main、提交拉取请求或手动触发时运行。它在 JDK 21 环境校验 Wrapper，检查数据生成结果与仓库的一致性，并执行构建和 GameTest。
