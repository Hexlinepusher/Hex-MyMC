package io.github.hexlinepusher.newhorizons_core;

import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;
import static com.tngtech.archunit.library.dependencies.SlicesRuleDefinition.slices;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.tngtech.archunit.core.domain.JavaClasses;
import com.tngtech.archunit.core.importer.ClassFileImporter;
import io.github.hexlinepusher.newhorizons_core.fixture.client.Particles;
import io.github.hexlinepusher.newhorizons_core.fixture.materials.Metal;
import io.github.hexlinepusher.newhorizons_core.fixture.plants.Harvest;
import io.github.hexlinepusher.newhorizons_core.fixture.plants.UnsafeHarvest;
import java.io.File;
import org.junit.jupiter.api.Test;

final class ArchitectureTest {
  private static final String BASE = NewHorizonsCore.class.getPackageName();
  private static final String FIXTURE = BASE + ".fixture";

  @Test
  void keepsCommonCodeLoadable() {
    var classes =
        new ClassFileImporter()
            .importPaths(System.getProperty("newhorizons.classes").split(File.pathSeparator));
    assertTrue(classes.contain(NewHorizonsCore.class), "主输出中找不到入口");
    checkSides(classes);
    if (classes.stream().anyMatch(c -> !c.getPackageName().equals(BASE))) {
      String report = cycles(classes, BASE);
      if (!report.isBlank()) {
        System.out.println("请复核包间循环引用\n" + report);
      }
    }
  }

  @Test
  void verifiesDirectionAndReportsCycles() {
    var importer = new ClassFileImporter();
    var valid = importer.importClasses(Metal.class, Harvest.class);
    checkSides(valid);
    forbid(valid, "materials", "plants");
    var missing = assertThrows(AssertionError.class, () -> forbid(valid, "absent", "plants"));
    assertTrue(missing.getMessage().contains("absent"));
    var bad =
        importer.importClasses(Metal.class, UnsafeHarvest.class, Harvest.class, Particles.class);
    var reverse = assertThrows(AssertionError.class, () -> forbid(bad, "plants", "materials"));
    assertTrue(reverse.getMessage().contains("Harvest.java"), reverse::getMessage);
    var client = assertThrows(AssertionError.class, () -> checkSides(bad));
    assertTrue(client.getMessage().contains("UnsafeHarvest.java"), client::getMessage);
    assertTrue(client.getMessage().contains("Minecraft"), client::getMessage);
    assertTrue(client.getMessage().contains("Particles"), client::getMessage);
    var cycle = cycles(bad, FIXTURE);
    assertTrue(cycle.contains("Particles.java") && cycle.contains("UnsafeHarvest.java"), cycle);
    System.out.println(client.getMessage() + "\n" + cycle);
  }

  private static void checkSides(JavaClasses classes) {
    noClasses()
        .that()
        .resideInAPackage(BASE + "..")
        .and()
        .resideOutsideOfPackage("..client..")
        .should()
        .dependOnClassesThat()
        .resideInAnyPackage(
            BASE + "..client..", "net.minecraft.client..", "net.neoforged.neoforge.client..")
        .because("通用和专用服务端代码不能加载客户端专属类型")
        .check(classes);
    noClasses()
        .that()
        .resideInAPackage(BASE + "..")
        .and()
        .resideOutsideOfPackage("..dedicated..")
        .should()
        .dependOnClassesThat()
        .resideInAnyPackage(BASE + "..dedicated..", "net.minecraft.server.dedicated..")
        .because("客户端和通用代码不能依赖专用服务端实现")
        .check(classes);
  }

  private static void forbid(JavaClasses classes, String origin, String target) {
    String from = FIXTURE + "." + origin;
    String to = FIXTURE + "." + target;
    assertTrue(classes.containPackage(from), "未找到包 " + from);
    assertTrue(classes.containPackage(to), "未找到包 " + to);
    noClasses()
        .that()
        .resideInAPackage(from + "..")
        .should()
        .dependOnClassesThat()
        .resideInAPackage(to + "..")
        .check(classes);
  }

  private static String cycles(JavaClasses classes, String base) {
    var result = slices().matching(base + ".(**)").should().beFreeOfCycles().evaluate(classes);
    return result.hasViolation() ? result.getFailureReport().toString() : "";
  }
}
