package io.github.hexlinepusher.newhorizons_core.data;

import com.google.gson.JsonParser;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CompletableFuture;
import net.minecraft.data.CachedOutput;
import net.minecraft.data.DataProvider;
import net.neoforged.neoforge.data.event.GatherDataEvent;

final class SampleProviders {
  private SampleProviders() {}

  static void register(GatherDataEvent event, GeneratedResources resources) {
    String mode;
    try {
      mode = Files.readString(Path.of("fixture.txt")).strip();
    } catch (IOException error) {
      throw new UncheckedIOException(error);
    }
    var root = event.getGenerator().getPackOutput().getOutputFolder();
    String assets = "assets/newhorizons_core/";
    var model = root.resolve(assets + "models/item/tin_block.json");
    var language = resources.language(root.resolve(assets + "lang/zh_cn.json"));
    switch (mode) {
      case "Duplicate", "Reversed", "Single" -> {
        var block = new Example("BlockStateProvider", model, "{}");
        var item = new Example("ItemModelProvider", model, "{}");
        boolean reversed = mode.equals("Reversed");
        resources.add(true, reversed ? item : block);
        if (!mode.equals("Single")) {
          resources.add(true, reversed ? block : item);
        }
      }
      case "Conflict", "Language" -> {
        language.put("block.newhorizons_core.tin_block", "锡块", "NaturalMetals");
        String key =
            mode.equals("Conflict")
                ? "block.newhorizons_core.tin_block"
                : "block.newhorizons_core.bronze_block";
        language.put(key, "青铜块", "Alloys");
        resources.add(true, language);
      }
      case "MissingProvider" -> {}
      case "Paper" ->
          resources.add(
              true,
              new Example(
                  "PaperRecipe",
                  root.resolve("data/newhorizons_core/recipe/paper_from_feather.json"),
                  """
        {"type":"minecraft:crafting_shapeless","ingredients":[{"item":"minecraft:feather"}],
         "result":{"id":"minecraft:paper","count":2}}
        """));
      default -> throw new IllegalArgumentException(mode);
    }
  }

  private record Example(String name, Path path, String json) implements DataProvider {
    @Override
    public CompletableFuture<?> run(CachedOutput output) {
      return DataProvider.saveStable(output, JsonParser.parseString(json), path);
    }

    @Override
    public String getName() {
      return name;
    }
  }
}
