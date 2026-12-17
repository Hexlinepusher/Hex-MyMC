# 依赖与性能诊断

这两项调查都使用[验收工具](../acceptance/README.md)保存的工程输入，在各自的新副本中运行。正式构建不加载诊断插件和实验类。命令从仓库根目录运行，缓存已就绪时可加 `-Offline`。

## 哪个库可以移除

```powershell
.\tools\diagnostics\Invoke-DependencyAudit.ps1 -Dependency 'org.junit.jupiter:junit-jupiter-engine' -Configuration testRuntimeClasspath
.\tools\diagnostics\Invoke-DependencyAudit.ps1 -Examples
```

[依赖复核](Invoke-DependencyAudit.ps1)在副本加入 Dependency Analysis。`projectHealth` 提出候选，`dependencyInsight` 解释指定配置的引入路径。先查 `%LOCALAPPDATA%\Hex-MyMC\dependency\records\<轮次>\report.json`，再按步骤查看建议和原始日志。配置可选 `compileClasspath`、`runtimeClasspath`、`testRuntimeClasspath`、`gameTestCompileClasspath` 或 `dataGenCompileClasspath`。

`-Examples` 额外对照未使用、反射调用、直接调用和 JUnit 引擎缺失。移除后复跑实际调用，检查服务发现、模组事件和动态加载。只有确认相关运行路径都不再依赖它，才考虑修改正式声明。脚本只在副本中更换示例依赖。

## 哪个阶段变慢

```powershell
.\tools\diagnostics\Invoke-Performance.ps1
```

[性能对照](Invoke-Performance.ps1)在副本增加[固定方块读取用例](performance/QualityTimingGameTest.java)。统一世界种子、测试结构与相对位置，堆参数为 `-Xms512m -Xmx2g`。先独立预热一次，再按 A、B、A、B、A、B、A 顺序启动进程。每个进程预热 20 批并采集 100 批，A 每批读取 1,048,576 次，B 追加两遍相同查询。最后一次 A 用来观察撤回后的变化。

在 `%LOCALAPPDATA%\Hex-MyMC\performance\records\<轮次>\` 先核对 `conditions.json`，再对照 `series.csv` 的进程启动至用例入口耗时、采样堆、每批耗时中位数、P95 和追加查询耗时。用 `sample-stacks.txt`、同名日志、原始 CSV、XML 和 JFR 核实调用与 GC。启动时间会受缓存和本机负载影响，采样堆不等于进程峰值。条件不同或样本不足时只记录现象。固定工作量用来验证归因方法，不能作为具体玩法的性能阈值。
