package io.github.hexlinepusher.newhorizons_core;

import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.tngtech.archunit.core.importer.ClassFileImporter;
import java.io.File;
import org.junit.jupiter.api.Test;

final class ArchitectureTest {
  private static final String BASE_PACKAGE = NewHorizonsCore.class.getPackageName();

  @Test
  void isolatesClientAndDedicatedServerCode() {
    String[] mainOutputs = System.getProperty("newhorizons.main").split(File.pathSeparator);
    var classes = new ClassFileImporter().importPaths(mainOutputs);
    assertTrue(classes.contain(NewHorizonsCore.class), "正式编译输出中找不到模组入口");

    noClasses()
        .that()
        .resideOutsideOfPackage("..client..")
        .should()
        .dependOnClassesThat()
        .resideInAnyPackage(
            BASE_PACKAGE + "..client..",
            "net.minecraft.client..",
            "net.neoforged.neoforge.client..")
        .because("通用和专用服务端代码不能依赖客户端专属类型")
        .check(classes);

    noClasses()
        .that()
        .resideOutsideOfPackage("..dedicated..")
        .should()
        .dependOnClassesThat()
        .resideInAnyPackage(BASE_PACKAGE + "..dedicated..", "net.minecraft.server.dedicated..")
        .because("通用和客户端代码不能依赖专用服务端实现")
        .check(classes);
  }
}
