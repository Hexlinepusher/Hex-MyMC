# 技术栈

## 游戏与模组框架

本项目基于 Minecraft 1.21.1 和 [NeoForge 21.1.268](https://docs.neoforged.net/docs/1.21.1/gettingstarted/) 开发。模组版本取自 `mod_version`。尚未发布的变动记在[变更日志](../CHANGELOG.md)的 `Unreleased` 下，发布时归入对应版本。

[构建属性](../gradle.properties)指定开发和测试使用的版本。[模组声明](../src/main/templates/META-INF/neoforge.mods.toml)限定 Minecraft 版本为 1.21.1，要求 NeoForge 21.1.268 或更高版本。升级 NeoForge 时，一并核对[独立联机环境](Commands.md#独立联机)中两端的版本。

## 开发语言与运行环境

模组使用 Java 21 编写。开发环境使用 64 位 JDK 21。

[构建进程](../gradle/gradle-daemon-jvm.properties)和[Java 工具链](../build.gradle)均指定 Java 21。前者运行 Gradle，后者为编译、测试和游戏运行提供 JDK。

## 构建工具

- [Gradle 9.2.1](../gradle/wrapper/gradle-wrapper.properties) 由项目自带的 Wrapper 启动，负责编译、检查和打包。
- [ModDevGradle 2.0.150](../build.gradle) 准备 Minecraft 和 NeoForge 的开发依赖、源码和运行配置。
- [Parchment 2024.11.17](../gradle.properties) 为 Minecraft 1.21.1 的开发源码补充参数名和文档。
- [Foojay Resolver 1.0.0](../settings.gradle) 在本机缺少匹配的 Java 工具链时，供 Gradle 查找可下载的 JDK。

## 开发时工具

- Git 用于版本管理。生成资源随对应的源码一同维护。
- [命令说明](Commands.md)中的示例使用 PowerShell。
- 分析外部模组时，可用 Vineflower 反编译 JAR，用 JDK 自带的 `javap` 查看字节码。详见[外部模组分析](../tools/mod-analysis/README.md)。

## 测试与检查

[代码检查配置](../gradle/quality.gradle)和[测试依赖](../build.gradle)随工程维护。

- Spotless 8.4.0 调用 google-java-format 1.28.0 检查和整理 Java 代码格式。
- PMD 7.17.0 检查 `BrokenNullCheck` 和 `EqualsNull` 两类空值判断错误。
- JUnit Jupiter 5.11.4 运行本地测试。ArchUnit 1.4.1 分析类引用，NightConfig TOML 3.8.3 解析成品中的模组声明。
- [GameTest](https://docs.neoforged.net/docs/1.21.1/misc/gametest/) 在 Minecraft 测试服务器中运行游戏内测试。

[GitHub Actions](../.github/workflows/verify-mod.yml) 在推送到 `main`、提交拉取请求或手动触发时，核对生成资源，构建模组并运行 GameTest。
