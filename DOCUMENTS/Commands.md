# 命令说明

## 运行环境

在项目根目录打开 PowerShell。项目自带 Gradle Wrapper，首次构建需要联网下载依赖。

开发和运行游戏使用 64 位 JDK 21。安装了多个 Java 版本时，先检查当前终端使用的运行时和编译器。

```powershell
java -version
javac -version
Get-Command java.exe, javac.exe
```

如果 `javac.exe` 来自 JDK 21 的 `bin` 目录，而 `java.exe` 指向其他版本，可在当前终端切换。

```powershell
$compiler = (Get-Command javac.exe -ErrorAction Stop).Source
$env:JAVA_HOME = Split-Path -Parent (Split-Path -Parent $compiler)
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
```

运行 `.\gradlew.bat --version` 核对 Gradle 版本、启动用的 `Launcher JVM` 和构建用的 `Daemon JVM`。运行 `.\gradlew.bat javaToolchains` 查看 Gradle 找到的 JDK。

## 构建

```powershell
.\gradlew.bat build
```

`build` 编译源码、处理资源、打包并执行构建检查。它使用已有的生成资源，修改生成器后需先运行 [`runData`](#数据生成)。成品位于 `build/libs/`，文件名由[构建属性](../gradle.properties)中的 `mod_id` 和 `mod_version` 决定。

## 启动与调试

- `.\gradlew.bat runClient` 启动开发客户端，工作目录为 `run/client/`。
- `.\gradlew.bat runServer` 启动无图形界面的专用服务端，工作目录为 `run/server/`。

各进程的运行日志位于各自工作目录的 `logs/latest.log`。普通专用服务端首次启动时会生成 `eula.txt`，阅读并接受协议后方可继续。

使用 IDE 调试时，将项目根目录作为 Gradle 工程导入，选用项目自带的 Wrapper 和 JDK 21。修改构建脚本或依赖后，刷新 Gradle 工程。要跟踪启动过程，选择相应的 NeoForge 运行配置，调试[模组入口](../src/README.md#对外接口)。

## 数据生成

修改生成器或其输入后，先运行数据生成任务，检查资源变化。

```powershell
.\gradlew.bat runData
git status --short --untracked-files=all -- src/generated/resources
git diff -- src/generated/resources
```

`runData` 将结果写入 `src/generated/resources/`。核对新增、修改和删除的文件。新文件在 `git status` 中列出，内容需单独查看。交付的资源随生成代码一起提交，`.cache/` 仅供本地使用。

遇到[生成路径冲突](../src/README.md#资源与数据生成)时，按控制台或 `run/data/logs/latest.log` 给出的路径和生成器名称查找重复定义。确定由哪一个生成器写入该文件，修改后重新运行 `runData`。

## 测试与检查

- `.\gradlew.bat check` 执行格式检查、静态分析和 JUnit 测试。
- `.\gradlew.bat test` 运行 [JUnit 测试](../src/README.md#测试与检查)，报告位于 `build/reports/tests/test/index.html`。
- `.\gradlew.bat spotlessJavaCheck` 检查 Java 代码格式。
- `.\gradlew.bat spotlessJavaApply` 直接整理 Java 源文件。运行后检查改动。

`build` 包含 `check`。要一起运行游戏内测试，在构建命令中加上 `runGameTestServer`。

```powershell
.\gradlew.bat build runGameTestServer
```

GameTest 服务器的工作目录为 `run/gameTestServer/`，测试结束后自动退出。查看控制台或 `run/gameTestServer/logs/latest.log` 中的用例数量和失败信息。必测用例失败时，Gradle 任务失败。

涉及模型、渲染、界面或输入时，另用开发客户端检查实际表现。需要验证成品在两端的加载和同步时，使用独立联机环境。

## 独立联机

本机的独立联机环境位于 `%LOCALAPPDATA%\Hex-MyMC\acceptance\standalone\21.1.268`，包含 `client/` 和 `server/` 两个目录。

1. 关闭客户端和服务端。用项目 `build/libs/` 中的同一份成品更新 `client/mods/candidate.jar` 和 `server/mods/candidate.jar`。两端各保留一份本模组，用 `Get-FileHash` 核对三份文件。
2. 在 `server/` 目录打开 PowerShell，确认 `java -version` 为 21，执行 `.\run.bat nogui`。
3. 在 PCL2 中选择 `client/` 下的 `neoforge-21.1.268`，使用正版账号启动客户端。服务端就绪后连接 `127.0.0.1:25579`。
4. 验证存档时，在服务端控制台执行 `stop` 保存并停服。重启同一世界，重连后核对保存结果。
