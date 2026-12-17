package io.github.hexlinepusher.newhorizons_core;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.fail;

import com.electronwill.nightconfig.core.UnmodifiableConfig;
import com.electronwill.nightconfig.toml.TomlParser;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.jar.JarFile;
import org.junit.jupiter.api.Test;

final class ModArchiveTest {
  private static final String METADATA = "META-INF/neoforge.mods.toml";

  @Test
  void packagesTheCoreWithoutDevelopmentFiles() throws IOException {
    String index = System.getProperty("newhorizons.index");
    if (index == null && !Boolean.getBoolean("newhorizons.external")) {
      fail("缺少本次构建清单");
    }
    verify(Path.of(System.getProperty("newhorizons.jar")), index == null ? null : Path.of(index));
  }

  static void verify(Path archive, Path index) throws IOException {
    Map<String, String> mod = new HashMap<>();
    Map<String, String> main = new HashMap<>();
    Map<String, String> tests = new HashMap<>();
    Map<String, String> generated = new HashMap<>();
    if (index != null) {
      for (String line : Files.readAllLines(index)) {
        String[] fields = line.split("\\t", -1);
        assertEquals(3, fields.length, "清单格式错误 " + line);
        String path = fields[1];
        switch (fields[0]) {
          case "mod" -> unique(mod, path, fields[2]);
          case "main" -> unique(main, path, fields[2]);
          case "test", "gameTest", "dataGen" -> tests.put(path, fields[0]);
          case "generated" -> unique(generated, path, fields[2]);
          default -> fail("未知清单来源 " + fields[0]);
        }
      }
      for (String key : List.of("id", "version", "name", "entry")) {
        assertTrue(mod.containsKey(key), "清单缺少 " + key);
      }
      if (!Boolean.getBoolean("newhorizons.external")) {
        assertEquals(NewHorizonsCore.MOD_ID, mod.get("id"), "入口与构建属性 mod_id 不符");
      }
      for (String path : List.of(mod.get("entry"), METADATA, "META-INF/LICENSE")) {
        assertTrue(main.containsKey(path), "正式输出缺少 " + path);
      }
    } else {
      mod.put("id", NewHorizonsCore.MOD_ID);
      mod.put("name", "新视野：核心");
      mod.put("entry", NewHorizonsCore.class.getName().replace('.', '/') + ".class");
      System.out.println("缺少原构建清单，仅检查包内结构、入口与模组声明");
    }

    try (var jar = new JarFile(archive.toFile())) {
      Map<String, String> actual = new HashMap<>();
      for (var entry : jar.stream().filter(item -> !item.isDirectory()).toList()) {
        String path = entry.getName();
        assertFalse(
            ("/" + path).contains("/.cache/") || path.endsWith(".bbmodel"), "混入开发文件 " + path);
        if (!main.containsKey(path) && tests.containsKey(path)) {
          fail("混入 " + tests.get(path) + " 专用文件 " + path);
        }
        if (index != null && !main.containsKey(path) && !path.equals("META-INF/MANIFEST.MF")) {
          System.out.println("复核打包附加条目 " + path);
        }
        if (path.endsWith(".psd") || path.endsWith(".blend")) {
          System.out.println("复核美术源文件 " + path);
        }
        try (var input = jar.getInputStream(entry)) {
          var sha = sha256();
          byte[] buffer = new byte[65536];
          for (int n = input.read(buffer); n >= 0; n = input.read(buffer)) {
            sha.update(buffer, 0, n);
          }
          unique(actual, path, HexFormat.of().formatHex(sha.digest()));
        }
      }
      for (String path : List.of(mod.get("entry"), METADATA, "META-INF/LICENSE")) {
        assertTrue(actual.containsKey(path), "成品缺少 " + path);
      }
      try (var input = jar.getInputStream(jar.getJarEntry(METADATA))) {
        String text = new String(input.readAllBytes(), StandardCharsets.UTF_8);
        assertFalse(text.contains("$" + "{"), "成品含未展开占位符 " + METADATA);
        List<UnmodifiableConfig> declarations = new TomlParser().parse(text).get("mods");
        assertNotNull(declarations, "缺少 [[mods]]");
        assertEquals(1, declarations.size(), "[[mods]] 声明数");
        var declaration = declarations.getFirst();
        assertEquals(mod.get("id"), declaration.get("modId"), "[[mods]].modId");
        assertEquals(mod.get("name"), declaration.get("displayName"), "[[mods]].displayName");
        if (index != null) {
          assertEquals(mod.get("version"), declaration.get("version"), "[[mods]].version");
        } else {
          String version = declaration.get("version");
          assertTrue(version != null && !version.isBlank(), "[[mods]].version");
          System.out.println("ARCHIVE_VERSION=" + version);
        }
      }
      generated.forEach((path, sha) -> assertEquals(sha, main.get(path), "生成文件未正确进入资源输出 " + path));
      main.forEach((path, sha) -> assertEquals(sha, actual.get(path), "成品条目缺失或被替换 " + path));
    }
  }

  private static void unique(Map<String, String> map, String path, String value) {
    String previous = map.putIfAbsent(path, value);
    if (previous != null) {
      fail("重复路径 " + path + " " + previous + " 与 " + value);
    }
  }

  private static MessageDigest sha256() {
    try {
      return MessageDigest.getInstance("SHA-256");
    } catch (NoSuchAlgorithmException error) {
      throw new IllegalStateException(error);
    }
  }
}
