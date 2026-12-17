# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- 初始化「新视野：核心」的 Minecraft 1.21.1、NeoForge 21.1.268 和 Java 21 开发工程。
- 增加独立的客户端、专用服务端、数据生成和 GameTest 运行配置。
- 增加 JAR 验收测试、游戏内加载测试、持续集成和开发文档。
- 构建时检查 Java 格式、空值错误、依赖方向和成品条目，数据生成时核对输出来源。
- 提供局部验收、失败复测、指定 JAR 验证和独立联机场景入口，可按轮次取回输入、成品和报告。
- 增加依赖复核与性能对照工具，以及外部模组分析模板和配方、标签核对工具。

### Changed

### Deprecated

### Removed

### Fixed

- GitHub Actions 的验收链接兼容已含重试轮次的地址，直接打开对应的那一轮。
- 验收快照按目录取 Git 差异，核对被忽略的构建输入，支持大量资源及名为 `logs` 等的资源目录。
- 配方反查按注册表区分标签及流体用量，分别列出归档引用、运行时覆盖和唯一登记数。
- 复核旧包时单独保存本轮验收脚本，检查证据引用，并按联机阶段核对日志与截图。

### Security
