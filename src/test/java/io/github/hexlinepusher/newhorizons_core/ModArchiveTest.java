package io.github.hexlinepusher.newhorizons_core;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.jar.JarFile;
import org.junit.jupiter.api.Test;

final class ModArchiveTest {
  @Test
  void packagesTheCoreWithoutDevelopmentFiles() throws IOException {
    try (var jar = new JarFile(System.getProperty("newhorizons.jar"))) {
      var entryPoint = NewHorizonsCore.class.getName().replace('.', '/') + ".class";
      assertNotNull(jar.getEntry(entryPoint), "缺少模组入口");
      assertNotNull(jar.getEntry("META-INF/LICENSE"), "缺少许可证");

      var metadata = jar.getEntry("META-INF/neoforge.mods.toml");
      assertNotNull(metadata, "缺少 NeoForge 元数据");
      try (var input = jar.getInputStream(metadata)) {
        var text = new String(input.readAllBytes(), StandardCharsets.UTF_8);
        assertFalse(text.contains("${"), "成品仍含未展开的元数据占位符");
        assertTrue(text.contains(NewHorizonsCore.MOD_ID), "模组 ID 与入口不一致");
        assertTrue(text.contains("新视野：核心"), "模组显示名缺失或乱码");
      }

      assertFalse(jar.stream().map(entry -> entry.getName()).anyMatch(path ->
          path.contains("/gametest/") || path.endsWith("/core_loading_test.nbt")
          || path.endsWith("/ModArchiveTest.class") || path.startsWith(".cache/")),
          "成品混入开发测试文件或数据生成缓存");
    }
  }
}
