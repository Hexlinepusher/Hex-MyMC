package io.github.hexlinepusher.newhorizons_core.gametest;

import io.github.hexlinepusher.newhorizons_core.NewHorizonsCore;
import net.minecraft.gametest.framework.GameTest;
import net.minecraft.gametest.framework.GameTestHelper;
import net.neoforged.fml.ModList;
import net.neoforged.neoforge.gametest.GameTestHolder;
import net.neoforged.neoforge.gametest.PrefixGameTestTemplate;

@GameTestHolder(NewHorizonsCore.MOD_ID)
@PrefixGameTestTemplate(false)
public final class CoreLoadingGameTest {
  @GameTest(template = "core_loading_test")
  public static void loadsCoreOnServer(GameTestHelper helper) {
    helper.assertTrue(ModList.get().isLoaded(NewHorizonsCore.MOD_ID), "专用服务端未加载新视野：核心");
    helper.succeed();
  }
}
