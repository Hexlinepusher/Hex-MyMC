# 从一个游戏对象查到代码和数据

下面的例子按 Minecraft 1.21.1、NeoForge 21.1.268 核对。先按[命令说明](Commands.md)执行本地构建，在 IDE 的外部依赖中按完整类名搜索。搜索路径时可以直接打开项目内 `build/moddev/artifacts/` 下的两个归档。

| 归档 | 用来查什么 |
| --- | --- |
| `neoforge-21.1.268-sources.jar` | 与开发环境匹配的 Minecraft 和 NeoForge Java 源码 |
| `neoforge-21.1.268-client-extra-aka-minecraft-resources.jar` | 原版的 `assets/` 和 `data/` 文件 |

这些归档由本地开发构建生成。持续集成可以走较快的二进制处理流程，调试源码时用本地构建。

## 铁锭和铁块

**先确定正在查的注册表。** 同一个 `minecraft:iron_block` 出现在方块、物品和配方中，各自的查找位置不同。

| 想知道什么 | 从哪里开始 | 下一步 |
| --- | --- | --- |
| 铁锭由哪段代码创建 | `net.minecraft.world.item.Items.IRON_INGOT` | 沿 `registerItem` 查看对象怎样进入 `BuiltInRegistries.ITEM` |
| 铁块可以放置的原因 | `net.minecraft.world.item.Items.IRON_BLOCK` | 沿 `registerBlock` 查看 `BlockItem` 引用的 `Blocks.IRON_BLOCK`，再查 `BlockItem.place` |
| 九个铁锭合成铁块 | `data/minecraft/recipe/iron_block.json` | 核对输入物品、形状和结果，再查 `RecipeManager.apply` |
| 铁锭的图标 | `assets/minecraft/models/item/iron_ingot.json` | 沿 `layer0` 追到 `assets/minecraft/textures/item/iron_ingot.png` |

`Items` 展示原版的创建过程。写模组时可从 [NeoForge 注册表指南](https://docs.neoforged.net/docs/1.21.1/concepts/registries/)的 `DeferredRegister` 开始。其 `register(IEventBus)` 在模组事件总线上监听注册事件，`addEntries` 在对应的 `RegisterEvent` 中提交定义。追查注册问题时，把声明、事件触发和第一次读取分开检查。

## 龙息

沿游戏里发生的动作追踪，可以找到名称完全不同的实现。

1. `net.minecraft.world.entity.EntityType.DRAGON_FIREBALL` 指向龙火球的实体类型。沿 `DragonFireball.onHit` 查看命中后创建的 `AreaEffectCloud`，以及云的所有者来自哪里。
2. `net.minecraft.world.item.BottleItem.use` 在附近查找存活且所有者为 `EnderDragon` 的云。这里决定瓶子能否收集龙息。
3. 收集成功后方法使用 `Items.DRAGON_BREATH` 生成结果。要改变地面效果、收集条件或瓶装物品，分别从上面对应的位置入手。

## 确认改动何时生效

| 变化 | 关键位置 | 验证方式 |
| --- | --- | --- |
| Java 定义、实体类型或注册流程 | `BuiltInRegistries`、`DeferredRegister`、`RegisterEvent` | 重启开发进程，检查启动日志，按行为补充游戏测试 |
| 数据驱动的群系 | `RegistryDataLoader` 对 `Registries.BIOME` 的声明、`RegistryAccess` | 按世界加载流程重进测试世界，涉及生成结果时检查新生成区域 |
| 配方和标签 | `ReloadableServerResources.listeners`、`RecipeManager` | 在有权限的开发世界执行 `/reload`，检查服务端日志及实际结果 |
| 语言、纹理、模型 | 客户端 `assets/<命名空间>/` | 先让改动进入运行时资源路径，再用 F3 + T 重载 |
| 数据生成代码 | `GatherDataEvent`、`DataGenerator` | 执行 `runData`，审阅输出，再构建和加载测试 |

数据生成器在开发时写出文件。服务端或客户端在加载时读取文件。一个生成任务顺利结束，只能证明当次参与的生成器已执行。还要核对文件路径、依赖的注册 ID 和实际加载结果。参见 [资源与数据生成](https://docs.neoforged.net/docs/1.21.1/resources/)、[配方](https://docs.neoforged.net/docs/1.21.1/resources/server/recipes/)、[标签](https://docs.neoforged.net/docs/1.21.1/resources/server/tags/) 和 [客户端与服务端](https://docs.neoforged.net/docs/1.21.1/concepts/sides/)。

## 可以跟读的测试

从本项目的 [CoreLoadingGameTest](../src/gameTest/java/io/github/hexlinepusher/newhorizons_core/gametest/CoreLoadingGameTest.java) 与 [GameTest 指南](https://docs.neoforged.net/docs/1.21.1/misc/gametest/) 开始。上游的 [ItemComponentTests](https://github.com/neoforged/NeoForge/blob/1.21.1/tests/src/main/java/net/neoforged/neoforge/debug/item/ItemComponentTests.java)、[HolderSetTests](https://github.com/neoforged/NeoForge/blob/1.21.1/tests/src/main/java/net/neoforged/neoforge/debug/registries/HolderSetTests.java) 和 [DataMapTests](https://github.com/neoforged/NeoForge/blob/1.21.1/tests/src/main/java/net/neoforged/neoforge/debug/data/DataMapTests.java) 分别展示物品组件、注册项集合和数据映射的测试。它们还使用 NeoForge 自己的测试框架，阅读时重点看准备条件和断言。
