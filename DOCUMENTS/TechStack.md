# 开发环境与版本依据

「新视野：核心」以 [NeoForge 1.21.1 官方示例的固定快照](https://github.com/NeoForgeMDKs/MDK-1.21.1-ModDevGradle/tree/6440947d1b46d8eab8a29258ab3be4d3bbf43caf) 为起点。版本以仓库配置为准，更新时对照上游变化，按[验证步骤](Commands.md)复测。

| 组件 | 项目版本 | 用途及配置 |
| --- | --- | --- |
| Minecraft | 1.21.1 | [构建属性](../gradle.properties)指定精确游戏版本 |
| NeoForge | 21.1.268 | 编译与调试固定此版本，[加载声明](../src/main/templates/META-INF/neoforge.mods.toml)要求至少此版本 |
| JDK | 64 位 Java 21 | [构建进程](../gradle/gradle-daemon-jvm.properties)与[Java 工具链](../build.gradle)均指定 21 |
| Gradle | 9.2.1 | [Wrapper](../gradle/wrapper/gradle-wrapper.properties)负责下载和校验，无须单独安装 Gradle |
| ModDevGradle | 2.0.150 | [构建脚本](../build.gradle)生成开发依赖，创建调试、测试和数据生成任务 |
| Parchment | 2024.11.17 | 为 Minecraft 1.21.1 的开发源码补充参数名称和文档 |
| Foojay Resolver | 1.0.0 | [工程设置](../settings.gradle)配置 Java 工具链解析 |
| JUnit Jupiter | 5.11.4 | [成品测试](../src/test/java/io/github/hexlinepusher/newhorizons_core/ModArchiveTest.java)直接检查构建出的 JAR |

## Java 的三个使用位置

1. Wrapper 由当前终端找到的 Java 启动。`--version` 中的 `Launcher JVM` 代表这一层。
2. Gradle 按工程的 `toolchainVersion=21` 选择运行构建的 JVM。机器上应安装能被发现的完整 JDK 21。IDE 导入项目时使用 Gradle Wrapper，并将 Gradle JVM 设为 21。
3. 编译器、测试和游戏运行任务由工程指定的 Java 工具链提供。在运行目录的 `logs/latest.log` 中核对实际加载的 Java、Minecraft 和 NeoForge 版本。

参见 [NeoForge 环境要求](https://docs.neoforged.net/docs/1.21.1/gettingstarted/)、[Gradle 构建 JVM](https://docs.gradle.org/current/userguide/gradle_daemon.html#sec:daemon_jvm_criteria) 和 [Java 工具链](https://docs.gradle.org/current/userguide/toolchains.html)。

## 维护版本

- 修改 Minecraft 版本时一并核对 NeoForge、Parchment、资源目录和数据格式。开发源码可从 [ModDevGradle](https://github.com/neoforged/ModDevGradle) 生成的依赖中查阅。
- 升级 Gradle 时核对 [Wrapper 文档](https://docs.gradle.org/current/userguide/gradle_wrapper.html)和[官方校验值](https://gradle.org/release-checksums/)。发行包 SHA-256 和 Wrapper JAR 的 SHA-256 对应两个文件。
- 模组版本来自 `mod_version`。开发快照可独立构建，正式发布前要重新确认模组版本、目标运行环境及许可证。
