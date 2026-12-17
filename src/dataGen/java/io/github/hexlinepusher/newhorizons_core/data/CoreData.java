package io.github.hexlinepusher.newhorizons_core.data;

import io.github.hexlinepusher.newhorizons_core.NewHorizonsCore;
import java.nio.file.Path;
import net.neoforged.bus.api.SubscribeEvent;
import net.neoforged.fml.common.EventBusSubscriber;
import net.neoforged.neoforge.data.event.GatherDataEvent;

@EventBusSubscriber(modid = NewHorizonsCore.MOD_ID)
public final class CoreData {
  private CoreData() {}

  @SubscribeEvent
  public static void gather(GatherDataEvent event) {
    var resources = new GeneratedResources(event.getGenerator(), Path.of("generation.tsv"));
    register(event, resources);
  }

  private static void register(GatherDataEvent event, GeneratedResources resources) {}
}
