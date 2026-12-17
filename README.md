# 新视野：核心

「新视野」的核心模组，基于 Minecraft 1.21.1 和 NeoForge 开发。模组 ID 为 `newhorizons_core`。

## 文档索引

- [技术栈](DOCUMENTS/TechStack.md)
- [命令说明](DOCUMENTS/Commands.md)
- [源码组织与开发约定](src/README.md)
- [从一个游戏对象查到代码和数据](DOCUMENTS/ReadingMinecraft.md)
- [外部模组分析](tools/mod-analysis/README.md)
- [工作区规范](CLAUDE.md)
- [变更日志](CHANGELOG.md)

## 快速开始

安装 64 位 JDK 21，在项目根目录打开 PowerShell。首次构建需要联网下载依赖。安装了多个 Java 版本时，先核对[运行环境](DOCUMENTS/Commands.md#运行环境)。

```powershell
.\gradlew.bat build
```

构建完成后，模组 JAR 位于 `build/libs/`。运行 `.\gradlew.bat runClient` 启动开发客户端。

## 工作区结构

```text
@/
├── .docs/                    # 私有文档
│   ├── wanto/                # 需求收集
│   ├── design/               # 设计文档
│   ├── plan/                 # 工作计划
│   ├── history/              # 历史进度
│   ├── references/           # 参考资料
│   └── trashcan/             # 待删文件暂存区
│
├── DOCUMENTS/                # 公开文档
│   ├── TechStack.md          # 技术选型
│   ├── Commands.md           # 命令说明
│   ├── ReadingMinecraft.md   # Minecraft 源码阅读指南
│   └── 子目录README模板.md   # 子目录自述模板
│
├── src/                      # 模组源码、资源和测试
├── tools/                    # 开发工具
│   └── mod-analysis/         # 外部模组分析
│
├── gradle/                   # Gradle Wrapper 和构建配置
├── gradlew                   # Gradle 启动脚本
├── gradlew.bat               # Gradle 启动脚本（Windows）
├── build.gradle              # 构建脚本
├── gradle.properties         # 构建参数和模组信息
├── settings.gradle           # 工程设置
│
├── .github/                  # GitHub 配置
│   └── workflows/            # 持续集成
│
├── .editorconfig             # 配置: 编辑器
├── .gitattributes            # 配置: Git
│
├── .gitignore                # 忽略规则: Git
│
├── CLAUDE.md                 # 协作指南
├── CHANGELOG.md              # 变更日志
├── README.md                 # 项目自述
└── LICENSE                   # 开源证书
```

## 许可证

本项目根据 GPL-2.0-only 许可证授权，详细内容请参阅 [LICENSE](LICENSE) 文件。
