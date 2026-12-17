# 从一个游戏对象查到代码和数据

查一个对象，先确定它属于哪张注册表。查一种行为，从触发这个行为的地方开始。

## 源码与资源

在 IDE 里按类名搜索 Minecraft 和 NeoForge 的源码，也可以在[本地构建](Commands.md#构建)后，打开 `build/moddev/artifacts/` 下的两个归档。

- `neoforge-21.1.268-sources.jar` 包含当前开发环境使用的 Java 源码。
- `neoforge-21.1.268-client-extra-aka-minecraft-resources.jar` 包含原版的 `assets/` 和 `data/`。

以下例子使用 Minecraft 1.21.1。

## 铁锭和铁块

### 铁锭的定义和图标

在 `net.minecraft.world.item.Items` 中搜索 `IRON_INGOT`，找到创建 `Item` 的代码。沿 `registerItem` 的重载往下读，可以看到它以 `minecraft:iron_ingot` 为名登记到 `BuiltInRegistries.ITEM`。

要找铁锭的图标，打开 `assets/minecraft/models/item/iron_ingot.json`。模型的 `textures.layer0` 指向 `minecraft:item/iron_ingot`，对应的文件是 `assets/minecraft/textures/item/iron_ingot.png`。

### 铁块的放置和合成

`minecraft:iron_block` 同时是方块 ID、物品 ID 和配方 ID。要查铁块如何放置，从物品入手。要查它如何合成，从配方入手。

- 铁块的方块定义在 `net.minecraft.world.level.block.Blocks.IRON_BLOCK`，注册表为 `BuiltInRegistries.BLOCK`。
- `Items.IRON_BLOCK` 调用 `registerBlock(Blocks.IRON_BLOCK)`，创建指向该方块的 `BlockItem`，登记到物品注册表。继续读 `BlockItem.place`，可以看到放置时如何确定方块状态、写入世界。
- `data/minecraft/recipe/iron_block.json` 中的 `key` 将 `#` 对应到铁锭，`pattern` 排出三行三列，`result` 指定产出一个铁块。`RecipeManager.apply` 负责解析配方，`getRecipeFor` 按配方类型和实际输入查找匹配项。

### 在模组中追查注册

使用 [`DeferredRegister`](https://docs.neoforged.net/docs/1.21.1/concepts/registries/) 的模组通常把声明和实际注册分开。先找到注册名和创建对象的代码，再查 `DeferredRegister.register(IEventBus)` 在哪里接入模组事件总线。收到对应注册表的 `RegisterEvent` 时，`addEntries` 提交注册项。

如果读取对象时注册尚未完成，沿调用处反查第一次取值的时机。项目内的写法见[命名与注册](../src/README.md#命名与注册)。

## 龙息

从“拿玻璃瓶收集龙息”这个动作入手，可以分别找到收集条件、地面效果和瓶装物品。

1. 先读 `net.minecraft.world.item.BottleItem.use`。它将玩家的碰撞箱向各方向扩展两格，在这个范围内查找仍然存活、所有者为 `EnderDragon` 的效果云 `AreaEffectCloud`。
2. 找到符合条件的云后，方法把第一朵云的半径减小半格，再用 `Items.DRAGON_BREATH` 创建收集到的物品。
3. 沿 `net.minecraft.world.entity.EntityType.DRAGON_FIREBALL` 找到 `DragonFireball.onHit`。龙火球击中方块或发射者以外的实体时，服务端会创建效果云。若发射者是生物，它就是云的所有者。

两朵云即使用了相同的粒子，只有末影龙拥有的云才能被玻璃瓶收集。

要调整收集范围，查 `BottleItem.use` 中的搜索区域。要调整效果云的持续时间，查 `DragonFireball.onHit` 中的 `setDuration(600)`。

## 改动何时生效

先确认改动已经进入游戏实际读取的文件。由生成器写出的资源，先按[数据生成](Commands.md#数据生成)重新生成并核对。开发环境中可用 `.\gradlew.bat processResources` 更新构建目录中的资源。

- Java 定义和注册流程在启动时生效。重新编译并启动相应的开发进程。
- [配方](https://docs.neoforged.net/docs/1.21.1/resources/server/recipes/)和[标签](https://docs.neoforged.net/docs/1.21.1/resources/server/tags/)由服务端加载。在有权限的测试世界中执行 `/reload`，查看服务端日志并验证实际行为。
- 语言、纹理和模型由客户端加载。按 `F3 + T` 重新加载资源。
- 群系等动态注册表随世界加载。以 `RegistryDataLoader` 中的 `Registries.BIOME` 为例，重启服务端或重新打开单人世界后核对。验证地形生成时，查看新生成的区块。
