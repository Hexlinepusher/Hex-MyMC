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
    var core = ModList.get().getModContainerById(NewHorizonsCore.MOD_ID);
    helper.assertTrue(core.isPresent(), "服务器未加载新视野核心模组");
    var info = core.orElseThrow().getModInfo();
    helper.assertTrue("新视野：核心".equals(info.getDisplayName()), "模组显示名不正确");
    helper.succeed();
  }
}
