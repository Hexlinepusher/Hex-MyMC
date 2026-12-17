package io.github.hexlinepusher.newhorizons_core.gametest;

import io.github.hexlinepusher.acceptance.GameTestReports;
import io.github.hexlinepusher.newhorizons_core.NewHorizonsCore;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.Collections;
import net.minecraft.gametest.framework.GameTestServer;
import net.neoforged.bus.api.SubscribeEvent;
import net.neoforged.fml.ModList;
import net.neoforged.fml.common.EventBusSubscriber;
import net.neoforged.neoforge.event.server.ServerAboutToStartEvent;
import net.neoforged.neoforge.gametest.GameTestHolder;

@EventBusSubscriber(modid = NewHorizonsCore.MOD_ID)
public final class DevelopmentReports {
  private DevelopmentReports() {}

  @SubscribeEvent
  public static void prepare(ServerAboutToStartEvent event) throws ClassNotFoundException {
    if (!(event.getServer() instanceof GameTestServer)) {
      return;
    }
    var methods = new ArrayList<Method>();
    for (var file : ModList.get().getAllScanData()) {
      for (var annotation : file.getAnnotations()) {
        if (annotation.annotationType().getClassName().equals(GameTestHolder.class.getName())
            && NewHorizonsCore.MOD_ID.equals(annotation.annotationData().get("value"))) {
          var owner =
              Class.forName(
                  annotation.clazz().getClassName(),
                  false,
                  DevelopmentReports.class.getClassLoader());
          Collections.addAll(methods, owner.getDeclaredMethods());
        }
      }
    }
    GameTestReports.prepare(methods);
  }
}
