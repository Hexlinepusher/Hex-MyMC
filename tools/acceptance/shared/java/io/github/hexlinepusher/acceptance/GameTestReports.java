package io.github.hexlinepusher.acceptance;

import java.io.IOException;
import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import javax.xml.parsers.ParserConfigurationException;
import net.minecraft.gametest.framework.GameTest;
import net.minecraft.gametest.framework.GameTestRegistry;
import net.minecraft.gametest.framework.GlobalTestReporter;
import net.minecraft.gametest.framework.JUnitLikeTestReporter;
import net.neoforged.neoforge.gametest.GameTestHooks;

public final class GameTestReports {
  private GameTestReports() {}

  public static void prepare(Collection<Method> methods) {
    try {
      Path folder = Path.of("reports");
      Files.createDirectories(folder);
      var sources = new LinkedHashMap<String, List<String>>();
      for (var method : methods) {
        var test = method.getAnnotation(GameTest.class);
        if (test == null || test.manualOnly()) {
          continue;
        }
        var owner = method.getDeclaringClass();
        String prefix =
            GameTestHooks.prefixGameTestTemplate(method)
                ? owner.getSimpleName().toLowerCase(Locale.ROOT) + "."
                : "";
        String name = prefix + method.getName().toLowerCase(Locale.ROOT);
        String structure =
            GameTestHooks.getTemplateNamespace(method)
                + ":"
                + (test.template().isEmpty() ? name : prefix + test.template());
        String key = structure + "\t" + name;
        sources
            .computeIfAbsent(key, ignored -> new ArrayList<>())
            .add(owner.getName() + "#" + method.getName());
      }

      var actual = new ArrayList<String>();
      var seen = new LinkedHashMap<String, String>();
      var conflicts = new ArrayList<String>();
      var optional = new ArrayList<String>();
      for (var function : GameTestRegistry.getAllTestFunctions()) {
        if (function.manualOnly()) {
          continue;
        }
        String key = function.structureName() + "\t" + function.testName();
        var origins = sources.getOrDefault(key, List.of());
        String source = String.join(" / ", origins);
        String row = key + "\t" + source + "\t" + function.required();
        actual.add(row);
        String previous = seen.putIfAbsent(key, row);
        if (origins.size() != 1 || previous != null) {
          var issues =
              function.required() || (previous != null && previous.endsWith("\ttrue"))
                  ? conflicts
                  : optional;
          issues.add("注册标识缺少唯一来源 " + row + (previous == null ? "" : " 与 " + previous));
        }
      }
      Files.write(folder.resolve("registered.tsv"), actual);
      Path expected = Path.of("expected.tsv");
      if (Files.isRegularFile(expected)) {
        Map<String, String> planned = new LinkedHashMap<>();
        for (String row : Files.readAllLines(expected)) {
          String[] columns = row.split("\\t", -1);
          if (columns.length != 4) {
            throw new IllegalStateException("用例清单格式错误 " + row);
          }
          String key = columns[0] + "\t" + columns[1];
          String previous = planned.putIfAbsent(key, row);
          String registered = seen.get(key);
          var issues =
              Boolean.parseBoolean(columns[3])
                      || (previous != null && previous.endsWith("\ttrue"))
                      || (registered != null && registered.endsWith("\ttrue"))
                  ? conflicts
                  : optional;
          if (previous != null) {
            issues.add("预期用例重名 " + row + " 与 " + previous);
          }
          if (!row.equals(seen.get(key))) {
            issues.add("预期与注册不符 " + row + " 实际 " + seen.get(key));
          }
        }
        for (var entry : seen.entrySet()) {
          if (!planned.containsKey(entry.getKey())) {
            var issues = entry.getValue().endsWith("\ttrue") ? conflicts : optional;
            issues.add("未列入预期 " + entry.getValue());
          }
        }
      }
      if (!optional.isEmpty()) {
        Files.write(folder.resolve("optional-conflicts.txt"), optional);
      }
      if (!conflicts.isEmpty()) {
        Files.write(folder.resolve("conflicts.txt"), conflicts);
        throw new IllegalStateException(String.join("\n", conflicts));
      }
      GlobalTestReporter.replaceWith(
          new JUnitLikeTestReporter(folder.resolve("cases.xml").toFile()));
    } catch (IOException | ParserConfigurationException error) {
      throw new IllegalStateException("无法准备 GameTest 报告", error);
    }
  }
}
