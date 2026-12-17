package io.github.hexlinepusher.newhorizons_core;

import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.Map;
import java.util.jar.JarEntry;
import java.util.jar.JarFile;
import java.util.jar.JarOutputStream;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

final class ArchiveRegressionTest {
  @TempDir Path temp;

  @Test
  void rejectsBrokenArchives() throws IOException {
    var files = new HashMap<String, byte[]>();
    try (var jar = new JarFile(System.getProperty("newhorizons.jar"))) {
      for (var entry : jar.stream().filter(item -> !item.isDirectory()).toList()) {
        try (var stream = jar.getInputStream(entry)) {
          files.put(entry.getName(), stream.readAllBytes());
        }
      }
    }
    var index = Path.of(System.getProperty("newhorizons.index"));
    String metadata = "META-INF/neoforge.mods.toml";
    String toml = new String(files.get(metadata), StandardCharsets.UTF_8);
    for (String field : new String[] {"modId", "displayName", "version"}) {
      var broken = new HashMap<>(files);
      String edited = toml.replaceFirst("(?m)^" + field + "=.*$", field + "=\"wrong\"");
      broken.put(metadata, edited.getBytes(StandardCharsets.UTF_8));
      reject(broken, index, "[[mods]]." + field);
    }
    var brokenIndex = temp.resolve("changed.tsv");
    Files.writeString(
        brokenIndex, Files.readString(index) + "main\texample/Behavior.class\tabsent\n");
    reject(files, brokenIndex, "example/Behavior.class");
    var modified = new HashMap<>(files);
    modified.put("META-INF/LICENSE", new byte[] {1});
    reject(modified, index, "META-INF/LICENSE");

    for (String path :
        new String[] {
          "data/newhorizons_core/structure/core_loading_test.nbt",
          "extra/.cache/log",
          "model.bbmodel",
          getClass().getName().replace('.', '/') + ".class"
        }) {
      var leaked = new HashMap<>(files);
      leaked.put(path, new byte[] {1});
      reject(leaked, index, path);
    }
    var duplicate = new HashMap<>(files);
    duplicate.put("pair-A", new byte[] {1});
    duplicate.put("pair-B", new byte[] {2});
    Path archive = pack(duplicate);
    byte[] bytes = Files.readAllBytes(archive);
    var renamed = new String(bytes, StandardCharsets.ISO_8859_1).replace("pair-B", "pair-A");
    Files.write(archive, renamed.getBytes(StandardCharsets.ISO_8859_1));
    checkError(archive, index, "重复路径 pair-A");
  }

  private void reject(Map<String, byte[]> files, Path index, String message) throws IOException {
    checkError(pack(files), index, message);
  }

  private void checkError(Path archive, Path index, String message) {
    var failure = assertThrows(AssertionError.class, () -> ModArchiveTest.verify(archive, index));
    assertTrue(failure.getMessage().contains(message), failure::getMessage);
    System.out.println("正确拦截 " + failure.getMessage());
  }

  private Path pack(Map<String, byte[]> files) throws IOException {
    var archive = temp.resolve("broken.jar");
    try (var out = new JarOutputStream(Files.newOutputStream(archive))) {
      for (var file : files.entrySet()) {
        out.putNextEntry(new JarEntry(file.getKey()));
        out.write(file.getValue());
        out.closeEntry();
      }
    }
    return archive;
  }
}
