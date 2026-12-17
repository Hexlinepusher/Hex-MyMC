# 开发与验证命令

在仓库根目录打开 PowerShell。Gradle 命令使用仓库自带的 Wrapper。本机验收和诊断工具使用 Windows、PowerShell 7.4 及以上版本、Git 和完整的 JDK 21。

## 第一次运行

安装 64 位 JDK 21。首次解析 Minecraft 和 NeoForge 开发依赖需要联网，准备开发源码需要较长时间。

```powershell
.\gradlew.bat --version
.\gradlew.bat build
```

`build` 编译代码、生成元数据、打包并运行 Spotless、PMD 和 JUnit。成品位于 `build/libs/`，文件名由 `mod_id` 和 `mod_version` 决定。JUnit 报告位于 `build/reports/tests/test/index.html`。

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
| `.\gradlew.bat check` | 运行格式、静态分析、引用方向和成品检查 | `build/reports/` |
| `.\gradlew.bat spotlessJavaCheck` | 仅检查手写 Java 格式 | 仓库源码 |
| `.\gradlew.bat spotlessJavaApply` | 改写手写 Java 格式，执行后单独审阅差异 | 仓库源码 |
| `.\gradlew.bat test` | 重新检查成品 JAR，输入未变化时可复用上次结果 | `build/test-results/test/` |

普通服务端首次启动可能生成 `eula.txt` 后退出。阅读条款后由运行者本人决定是否接受。GameTest 使用独立工作目录。每个游戏进程的日志都在其工作目录的 `logs/latest.log` 中。

在 IDE 调试时用根目录的 Gradle 项目导入。修改构建脚本或依赖后刷新 Gradle。需要跟踪启动过程时，在 IDE 打开相应的 NeoForge 运行配置并选择调试，入口和源码位置见[源码阅读指南](ReadingMinecraft.md)。

## 提交前检查

```powershell
.\gradlew.bat runData
git status --short --untracked-files=all -- src/generated/resources
.\gradlew.bat build runGameTestServer
```

1. 审阅生成资源的新增、变化和删除。将需要发布的资源与生成代码一同纳入版本管理。`.cache/` 仅供生成器使用。当前空模组预期零份业务数据，`run/data/generation.tsv` 只有表头。先完成生成再启动下一次构建。
2. 在 JUnit 报告中核对 `ModArchiveTest` 确实执行。它会检查最终 JAR 中的入口、元数据、许可证和测试文件隔离。
3. 核对 `run/gameTestServer/reports/registered.tsv`、`cases.xml` 和进程退出状态。当前应执行并通过 `loadscoreonserver`。场景文件在 `src/gameTest/resources/data/newhorizons_core/structure/`。
4. 涉及模型、渲染、界面或输入时，另行运行客户端检查实际表现。涉及联网同步时，需要独立客户端与普通专用服务端联合验证。

[模组检查工作流](../.github/workflows/verify-mod.yml) 在推送 main、提交拉取请求或手动触发时运行。它在 JDK 21 环境校验 Wrapper，检查数据生成结果与仓库的一致性，并执行构建和 GameTest。

## 按改动验收

以下命令在同一终端中执行。先按改动选场景。只改中文名，查成品中的语言键和文本，再进客户端看实际显示。改注册 ID，还要查相关注册表、数据、代码引用、标签和约定兼容的存档。空模组只具备加载与工程检查，新增玩法时先按规格补用例和[预期清单](../tools/acceptance/cases.json)。`-Purpose` 和 `-Outside` 用于记录范围，不会自动生成断言。

```powershell
$accept = './tools/acceptance/Invoke-Acceptance.ps1'
$records = Join-Path $env:LOCALAPPDATA 'Hex-MyMC/acceptance/records'
$record = './tools/acceptance/Get-AcceptanceRecord.ps1'
& $accept -Scenario archive -Optional development -Preview
& $accept -Scenario archive -Purpose '只核对成品内容'
& $accept -Scenario quality,development -Purpose '检查工程及开发服加载' -Outside '普通服联机'
```

`archive` 只运行成品检查方法。`quality` 包括成品检查、全部 JUnit、格式与静态分析。`development` 另外启动开发 GameTest。`-Optional development` 只单列结果。`-Preview` 保存选择但不运行测试。依赖已缓存时可追加 `-Offline`。

启动时显示轮次号和范围，结束后先看 `summary.txt`。`run.json` 保存环境、输入、成品、命令和逐项证据。必需项按失败、受阻、未完成、待人工确认、通过依次判断。验收入口只有整轮通过才返回 0。预演、等待人工或环境受阻也会返回非零。`-PassThru` 可取回结构化结果。

### 缺陷复测与恢复

```powershell
$failed = Read-Host '原失败轮次'
$fixed = & $accept -Mode Retest -From $failed -Scenario development -PassThru
& $record -Id $fixed.id -CompareTo $failed
& $record -Id $fixed.id -RestoreTo "$env:LOCALAPPDATA\Hex-MyMC\restore\$($fixed.id)"
```

复测用当前修复后的输入，保留原必需项，`-Scenario` 可再加入相邻检查。对照结果按文件和用例列出。恢复目录必须是新路径，`project/` 中是当轮构建输入，旁边保留 `run.json` 和当轮取得的 `candidate.jar`。新版记录还会还原独立的 `controller/`，其中是复核时实际用的脚本。查阅早期记录时，未单独保留的脚本或缺失的失败证据会显示提示。实验样例由 `-RecipeFixture` 在还原后的副本中构造。仅日常局部验收可用 `-Reuse` 指向同判据、输入、场景和环境的实测通过轮次。

### 候选成品

```powershell
$candidate = & $accept -Mode Candidate -IncludeActions -PassThru
$id = $candidate.id
& $record -Id $id
```

从空的生成目录重做数据、核对路径和内容，再构建并执行开发 GameTest 与独立成品 GameTest。联机和画面检查接着用同一轮次。`-IncludeActions` 只查询对应提交的工作流，报告单列。也可运行 `.\tools\acceptance\Get-ModWorkflow.ps1 -Commit HEAD`。未提交改动由本机验证。

已有包可在新轮次直接验收，传入实际 JAR 和首次构建它的候选轮次。以下示例复核刚留存的原件。

```powershell
$recheck = & $accept -Mode Candidate -CandidateJar "$records/$id/candidate.jar" -BuildRun $id -PassThru
```

工具用原构建的清单和源码检查只读副本，跳过重新打包。`source-check.json` 记录来源、能取得的指纹及原因。文件指纹不同会失败。缺少原始构建依据时默认只查包内条目。若可以确认这份旧包可信，省略 `-BuildRun` 并追加 `-ProbeWithoutBuild` 会执行其中的代码，用独立 GameTest 核对包内声明和实际加载。两种情况整轮均受阻。详见[验收工具](../tools/acceptance/README.md)。

### 独立联机与画面

```powershell
.\tools\acceptance\Install-Standalone.ps1
$play = './tools/acceptance/Invoke-Standalone.ps1'
& $play -Id $id -Action Prepare
```

首次安装需要联网。安装器准备[普通专用服](https://docs.neoforged.net/user/docs/server/)和[客户端](https://docs.neoforged.net/user/docs/client/)，目录为 `%LOCALAPPDATA%\Hex-MyMC\acceptance\standalone\21.1.268` 下的 `server` 与 `client`。由运行者本人阅读 [Minecraft EULA](https://www.minecraft.net/zh-hans/eula) 并决定是否在 `server/eula.txt` 接受。工具不会改写协议或读取账号凭据。

`Prepare` 检查两端模组文件和版本，保存场景说明，不启动联机。若独立 `mods/` 中有其他文件或上轮不同的包，先核对并移出它们，再准备本轮。只有生成、构建和两类 GameTest 通过的正式候选可以继续。若工作区验收脚本已变化，可改用 `$play = "$records/$id/controller/Invoke-Standalone.ps1"`。未单独留存脚本的早期轮次需重新验收。

```powershell
$player = Read-Host '实际登录的游戏角色名'
& $play -Id $id -Action Play -Player $player
```

1. 开始 `Play` 后，用独立客户端目录和 NeoForge 21.1.268 配置正常登录。可向命令追加 `-Launcher` 和 `MinecraftLauncher.exe` 的完整路径。模组列表应显示「新视野：核心」及本轮版本，首次入服前按 F2 留图。
2. 服务端就绪后连接 `127.0.0.1:25579`。把收到的三张带本轮标记的纸放进箱子左上角。工具核对后保存、停服并重启同一世界。
3. 保留同一客户端，等服务端再次提示就绪后重连。收到原物品已确认的提示后，打开原箱子，悬停左上角，按 F2。核对标记、位置和数量。查看本轮 `standalone/` 中的场景、两端日志及截图。若中断，保留这一轮，另开复测。
4. 实际核对后填写结论与观察。确认仅适用于已完成重连且成品指纹匹配的同一轮次。

```powershell
$sha = (Get-FileHash -LiteralPath "$records/$id/candidate.jar" -Algorithm SHA256).Hash
$decision = Read-Host '符合预期填 Pass，存在差异填 Fail'
$observation = Read-Host '实际名称、版本和重连后箱内标记、槽位与数量'
& $play -Action Confirm -Id $id -Sha256 $sha -Decision $decision -Observation $observation
```

## 专项调查

[诊断工具](../tools/diagnostics/README.md)提供依赖移除实验和同一场景的性能对照。[外部模组分析](../tools/mod-analysis/README.md)介绍如何复制子项目、查找配方使用者、对照登记情况和标签成员。
