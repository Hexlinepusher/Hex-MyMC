package io.github.hexlinepusher.newhorizons_core;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.electronwill.nightconfig.core.UnmodifiableConfig;
import com.electronwill.nightconfig.toml.TomlParser;
import java.io.File;
import java.io.IOException;
import java.nio.file.FileSystems;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.List;
import org.junit.jupiter.api.Test;

final class ModArchiveTest {
  @Test
  void packagesTheCoreWithoutDevelopmentFiles() throws IOException {
    Path resources = Path.of(System.getProperty("newhorizons.resources"));
    checkFiles(Path.of("src/generated/resources"), resources, "资源处理");

    var mainOutputs = outputDirectories("newhorizons.main");
    try (var jar = FileSystems.newFileSystem(Path.of(System.getProperty("newhorizons.jar")))) {
      Path root = jar.getPath("/");
      checkMetadata(root.resolve("META-INF/neoforge.mods.toml"));
      checkFile(Path.of("LICENSE"), root.resolve("META-INF/LICENSE"), "成品");
      for (Path output : mainOutputs) {
        checkFiles(output, root, "成品");
      }
      checkDevelopmentFiles(root, mainOutputs);
    }
  }

  private static void checkMetadata(Path metadata) throws IOException {
    String text = Files.readString(metadata);
    assertFalse(text.contains("${"), "成品含未展开占位符 " + metadata);
    List<UnmodifiableConfig> mods = new TomlParser().parse(text).get("mods");
    assertNotNull(mods, "缺少 [[mods]]");
    assertEquals(1, mods.size(), "[[mods]] 声明数");
    var mod = mods.getFirst();
    assertEquals(NewHorizonsCore.MOD_ID, System.getProperty("newhorizons.id"), "构建属性 mod_id");
    assertEquals(NewHorizonsCore.MOD_ID, mod.get("modId"), "[[mods]].modId");
    assertEquals("新视野：核心", mod.get("displayName"), "[[mods]].displayName");
    assertEquals(System.getProperty("newhorizons.version"), mod.get("version"), "[[mods]].version");
  }

  private static List<Path> outputDirectories(String property) {
    return Arrays.stream(System.getProperty(property).split(File.pathSeparator))
        .map(Path::of)
        .toList();
  }

  private static void checkFiles(Path source, Path target, String stage) throws IOException {
    if (!Files.isDirectory(source)) {
      return;
    }
    try (var files = Files.walk(source)) {
      for (Path file : files.filter(Files::isRegularFile).toList()) {
        String relativePath = source.relativize(file).toString().replace(File.separatorChar, '/');
        if (!isDevelopmentFile(relativePath)) {
          checkFile(file, target.resolve(relativePath), stage);
        }
      }
    }
  }

  private static void checkFile(Path source, Path target, String stage) throws IOException {
    assertTrue(Files.isRegularFile(target), stage + "缺少 " + target);
    assertEquals(-1L, Files.mismatch(source, target), stage + "内容不符 " + target);
  }

  private static boolean isDevelopmentFile(String name) {
    return ("/" + name).contains("/.cache/") || name.endsWith(".bbmodel");
  }

  private static void checkDevelopmentFiles(Path root, List<Path> mainOutputs) throws IOException {
    var developmentOutputs = outputDirectories("newhorizons.development");
    try (var entries = Files.walk(root)) {
      for (Path entry : entries.filter(Files::isRegularFile).toList()) {
        String name = root.relativize(entry).toString();
        assertFalse(isDevelopmentFile(name), "混入开发文件 " + name);
        if (mainOutputs.stream().noneMatch(dir -> Files.isRegularFile(dir.resolve(name)))) {
          assertFalse(
              developmentOutputs.stream().anyMatch(dir -> Files.isRegularFile(dir.resolve(name))),
              "混入测试或生成器专用文件 " + name);
        }
      }
    }
  }
}
