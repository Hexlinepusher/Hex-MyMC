package io.github.hexlinepusher.newhorizons_core.data;

import com.google.gson.JsonObject;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import net.minecraft.data.CachedOutput;
import net.minecraft.data.DataGenerator;
import net.minecraft.data.DataProvider;

public final class GeneratedResources {
  private final DataGenerator generator;
  private final Path root;
  private final Path report;
  private final Map<Path, String> owners = new HashMap<>();

  GeneratedResources(DataGenerator generator, Path report) {
    this.generator = generator;
    this.root = generator.getPackOutput().getOutputFolder().toAbsolutePath().normalize();
    this.report = report;
    try {
      Files.writeString(report, "kind\tpath\tprovider\n");
    } catch (IOException error) {
      throw new UncheckedIOException(error);
    }
  }

  public <T extends DataProvider> T add(boolean enabled, T provider) {
    String name = provider.getName();
    generator.addProvider(
        enabled,
        new DataProvider() {
          @Override
          public String getName() {
            return name;
          }

          @Override
          public CompletableFuture<?> run(CachedOutput output) {
            return provider.run(
                (path, data, hash) -> {
                  claim(path, name);
                  output.writeIfNeeded(path, data, hash);
                });
          }
        });
    return provider;
  }

  private synchronized void claim(Path path, String name) {
    Path file = path.toAbsolutePath().normalize();
    if (!file.startsWith(root)) {
      throw new IllegalArgumentException("超出生成目录 " + file);
    }
    Path relative = root.relativize(file);
    String slashPath = relative.toString().replace('\\', '/');
    String previous = owners.putIfAbsent(relative, name);
    if (previous != null) {
      record("conflict", slashPath, previous + " / " + name);
      throw new IllegalStateException("生成路径冲突 " + slashPath + "，来源 " + previous + " 与 " + name);
    }
    record("file", slashPath, name);
  }

  private synchronized void record(String kind, String path, String source) {
    try {
      Files.writeString(
          report, kind + "\t" + path + "\t" + source + "\n", StandardOpenOption.APPEND);
    } catch (IOException error) {
      throw new UncheckedIOException(error);
    }
  }

  public LanguageFile language(Path target) {
    return new LanguageFile(target);
  }

  public final class LanguageFile implements DataProvider {
    private final Path target;
    private final JsonObject translations = new JsonObject();
    private final Map<String, String> sources = new HashMap<>();

    private LanguageFile(Path target) {
      this.target = target;
    }

    public void put(String key, String text, String source) {
      String previous = sources.putIfAbsent(key, source);
      if (previous != null) {
        record("conflict", key, previous + " / " + source);
        throw new IllegalStateException("翻译键冲突 " + key + "，来源 " + previous + " 与 " + source);
      }
      translations.addProperty(key, text);
    }

    @Override
    public CompletableFuture<?> run(CachedOutput output) {
      return DataProvider.saveStable(output, translations, target);
    }

    @Override
    public String getName() {
      return "语言 " + root.relativize(target.toAbsolutePath().normalize());
    }
  }
}
