package io.github.hexlinepusher.newhorizons_core.fixture.plants;

import io.github.hexlinepusher.newhorizons_core.fixture.materials.Metal;

public final class Harvest {
  public static int collect() {
    return Metal.amount();
  }
}
