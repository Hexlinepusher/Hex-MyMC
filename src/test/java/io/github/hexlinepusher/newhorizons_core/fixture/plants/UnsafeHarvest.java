package io.github.hexlinepusher.newhorizons_core.fixture.plants;

import io.github.hexlinepusher.newhorizons_core.fixture.client.Particles;
import net.minecraft.client.Minecraft;

public final class UnsafeHarvest {
  public static void show() {
    Particles.show();
    Minecraft.getInstance();
  }
}
