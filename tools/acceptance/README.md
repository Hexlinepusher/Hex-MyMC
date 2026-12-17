# 本机验收

从[命令说明](../../DOCUMENTS/Commands.md#按改动验收)选择局部、复测或候选验收。入口为 [Invoke-Acceptance.ps1](Invoke-Acceptance.ps1)。使用本机 PowerShell 7.4 及以上版本、JDK 21 和 Git。每轮在 `%LOCALAPPDATA%\Hex-MyMC\acceptance` 中建立独立的 `work/<轮次>/` 与 `records/<轮次>/`。开发目录、日常游戏实例和独立联机目录分别使用。

## 怎样确定一次检查有效

1. [Workspace.ps1](Workspace.ps1) 保存 Git 提交号、暂存及未暂存差异和相关的未跟踪输入。`source.zip` 与 `inputs.json` 保存实际构建字节和逐文件 SHA-256。只收集构建、源码、验收、诊断和工作流等指定输入，过滤缓存、常见密钥文件和本地配置。Git 按固定范围取状态与差异，增加文件不会延长命令行。工具逐项核对源码目录，遇到被忽略的构建输入会列出路径并停止。先查忽略规则，敏感材料应移出源码目录。不要把凭据写入源码、用途说明或人工意见。
2. [Steps.ps1](Steps.ps1) 从[用例清单](cases.json)选定方法。JUnit 按环境、类、方法及参数匹配。GameTest 在启动前将结构、用例名、来源方法和游戏内必需性写入 `expected.tsv`，由[共用报告器](shared/java/io/github/hexlinepusher/acceptance/GameTestReports.java)在执行前对照实际注册的 `registered.tsv`。必需标识冲突或者没有唯一来源时停止。当前支持注解方法。若引入动态生成用例，须先补上生成入口与参数的来源映射。
3. [Results.ps1](Results.ps1) 逐项核对 XML 标识、时间、次数和错误。漏测、多跑、重名、旧报告和执行失败都会留下具体原因。可选用例失败单列。复测用原必需项检查本轮清单，防止删掉失败用例就得到通过。
4. [Get-AcceptanceRecord.ps1](Get-AcceptanceRecord.ps1) 通过 [Evidence.ps1](Evidence.ps1) 核对文件指纹和每项引用。缺少通过依据会判失败。旧记录仍可查阅，失败项的失效链接另作提示。可按需比较输入与用例或恢复至新目录。复用轮次还要保留原实测记录。GitHub 查询只读，见 [Get-ModWorkflow.ps1](Get-ModWorkflow.ps1)。工作流按提交、路径、运行编号和尝试次数核对，再查三项实际步骤。

## 成品从哪里来

[Candidate.ps1](Candidate.ps1) 在空目录重建生成文件，与工作区待交付文件和生成来源逐项核对。生成器在 [CoreData.register](../../src/dataGen/java/io/github/hexlinepusher/newhorizons_core/data/CoreData.java) 中通过 [GeneratedResources.add](../../src/dataGen/java/io/github/hexlinepusher/newhorizons_core/data/GeneratedResources.java) 登记。它先记录写入路径再交给缓存，两个生成器输出相同字节仍会报冲突。共用语言文件用同一个 `language(target)` 汇总，按键提供来源。

`build/verification/archive.tsv` 记录正式输出、测试专用输出、生成文件与元数据预期。[成品测试](../../src/test/java/io/github/hexlinepusher/newhorizons_core/ModArchiveTest.java)核对实际条目。原构建记录保留清单和 `candidate.jar`，复查已有包时使用 `verifyArchive`，不会依赖新打包结果。同一份旧包可以用新版验收工具复核。每轮的 `controller/` 保存该轮入口与辅助脚本，`source.zip` 保存构建输入。原构建可核实时，沿用原构建快照中的源码、清单和测试。缺少构建依据时，使用本次工作区快照作有限核对。已有包的 `source-check.json` 会写明本次能取得的实际指纹、预期指纹和核对结果。

开发游戏测试加载主源码和 `src/gameTest`。[成品测试工程](probe/build.gradle)只从自己的 `mods/candidate.jar` 加载核心模组，按实际路径、版本和指纹复核。[测试入口](probe/src/main/java/io/github/hexlinepusher/acceptance_probe/AcceptanceProbe.java)另有羽毛制纸回归样例，对照生效资源提供方、文件字节、匹配配方和实际产量。`tests/fixtures/` 中的内容仅复制到实验副本。

普通联机由 [Invoke-Standalone.ps1](Invoke-Standalone.ps1) 接续候选记录。世界按轮次命名，只在首次启动时放箱子和发放标记纸。第二次启动读取同一世界，核对同一玩家和两端所见。`standalone/scene.json`、日志和两张截图随轮次保存。准备完成仅代表文件就绪，实际联机和画面分别判定。

联机入口校验脚本指纹，工作区脚本变动后可从原轮次 `controller/` 运行留存的联机入口。启动时记录旧日志长度和摘要，拒绝只在旧日志末尾增加连接记录。重连时核实日志保持连续，只从第二次服务端就绪后的新增内容取连接证据。模组列表截图应在本轮开始后、首次入服前拍摄。箱子截图应在重连且服务端核对纸张后拍摄。时间范围仅用于筛选，画面内容仍需本人确认。

## 增加测试

- 在对应源码集中写断言，按规格独立列出预期。把来源方法和报告中的真实标识登记到 `cases.json`。同一用例需要重复时设定 `countExpected`。每项行为的适用范围写在主题规格和入口选择处。
- 目前正式模组预期零份业务数据。第一项内容进入前，在 `Invoke-DataGeneration` 中用具体的规格预期替换空模组限定，补足相应成品和游戏断言。不要从生成器的实际输出反推应有内容。
- 先让错误样本复现原问题，再换修复后的输入复测。只用候选轮次进行联机，不用实验 JAR 替代正式包。

## 验证工具本身

以下脚本均从仓库根目录执行。需要 Gradle 的脚本在依赖已缓存时可加 `-Offline`。部分脚本会刻意触发构建失败，最后还要核对是否命中了指定错误。

| 入口 | 复核内容 |
| --- | --- |
| [Test-Workspace.ps1](tests/Test-Workspace.ps1) | 在本地仓库副本中核对五百余条路径、合法同名目录、被忽略输入和恢复结果。加 `-Build` 实际打包并逐项核对资源 |
| [Test-Results.ps1](tests/Test-Results.ps1) | 五种结论、漏测、错轮、同名、次数、跳过与复测来源 |
| [Test-Workflow.ps1](tests/Test-Workflow.ps1) | 用本地样例复核其他工作流、重试、跳过和查询失败，全程不访问远端 |
| [Test-Quality.ps1](tests/Test-Quality.ps1) | 格式幂等、PMD、重复输入和测试失效条件 |
| [Test-GameTestNames.ps1](tests/Test-GameTestNames.ps1) | 同结构重名冲突与改名后实跑 |
| [Test-Generation.ps1](tests/Test-Generation.ps1) | 同路径的两种登记顺序、语言汇总和重复键 |
| [Test-Candidate.ps1](tests/Test-Candidate.ps1) | 用 `-BuildRun` 指定正式候选的原始构建，复核同版本错包、无记录、可信旧包加载和原包，验证断链拦截、脚本版本与恢复 |
| [Test-Recipe.ps1](tests/Test-Recipe.ps1) | 漏登记、残留缓存、漏处理、漏打包、其他模组补资源及修复复测 |
| [Test-Standalone.ps1](tests/Test-Standalone.ps1) | 位置、数量、标记、旧意见、日志轮换、两次连接和截图时序。加 `-Commands` 在独立 GameTest 中检查真实箱子命令与返回格式，仍需另做联机 |
