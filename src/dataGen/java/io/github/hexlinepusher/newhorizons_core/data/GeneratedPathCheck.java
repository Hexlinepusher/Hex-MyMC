package io.github.hexlinepusher.newhorizons_core.data;

import com.mojang.logging.LogUtils;
import io.github.hexlinepusher.newhorizons_core.NewHorizonsCore;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import net.minecraft.data.CachedOutput;
import net.minecraft.data.DataGenerator;
import net.minecraft.data.DataProvider;
import net.neoforged.bus.api.EventPriority;
import net.neoforged.bus.api.SubscribeEvent;
import net.neoforged.fml.common.EventBusSubscriber;
import net.neoforged.fml.util.ObfuscationReflectionHelper;
import net.neoforged.neoforge.data.event.GatherDataEvent;
import org.apache.commons.codec.digest.DigestUtils;

@EventBusSubscriber(modid = NewHorizonsCore.MOD_ID)
public final class GeneratedPathCheck {
  private final Path outputRoot;
  private final Map<Path, String> providerByPath = new ConcurrentHashMap<>();

  private GeneratedPathCheck(DataGenerator generator) {
    outputRoot = generator.getPackOutput().getOutputFolder().toAbsolutePath().normalize();
  }

  @SubscribeEvent(priority = EventPriority.LOWEST)
  public static void checkGeneratedPaths(GatherDataEvent event) {
    var generator = event.getGenerator();
    Map<String, DataProvider> providers =
        ObfuscationReflectionHelper.getPrivateValue(
            DataGenerator.class, generator, "providersToRun");
    providers.replaceAll(new GeneratedPathCheck(generator)::wrap);
  }

  private DataProvider wrap(String providerName, DataProvider provider) {
    return new DataProvider() {
      @Override
      public String getName() {
        return provider.getName();
      }

      @Override
      public CompletableFuture<?> run(CachedOutput output) {
        return provider.run(
            (path, data, hash) -> {
              claimPath(path, providerName);
              output.writeIfNeeded(path, data, hash);
            });
      }
    };
  }

  private void claimPath(Path path, String providerName) {
    Path target = path.toAbsolutePath().normalize();
    String firstProvider = providerByPath.putIfAbsent(target, providerName);
    if (firstProvider == null || firstProvider.equals(providerName)) {
      return;
    }

    String relativePath = outputRoot.relativize(target).toString().replace('\\', '/');
    String message = "生成路径冲突 " + relativePath + "，生成器 " + firstProvider + " 与 " + providerName;
    LogUtils.getLogger().error(message);
    var conflict = new IllegalStateException(message);
    for (String name : List.of(firstProvider, providerName)) {
      try {
        Files.deleteIfExists(outputRoot.resolve(".cache").resolve(DigestUtils.sha1Hex(name)));
      } catch (IOException error) {
        conflict.addSuppressed(error);
      }
    }
    throw conflict;
  }
}
