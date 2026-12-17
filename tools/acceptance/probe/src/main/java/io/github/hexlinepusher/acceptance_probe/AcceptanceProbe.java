package io.github.hexlinepusher.acceptance_probe;

import io.github.hexlinepusher.acceptance.GameTestReports;
import java.io.InputStream;
import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.jar.JarFile;
import net.minecraft.gametest.framework.GameTest;
import net.minecraft.gametest.framework.GameTestHelper;
import net.minecraft.resources.ResourceLocation;
import net.minecraft.world.item.ItemStack;
import net.minecraft.world.item.Items;
import net.minecraft.world.item.crafting.CraftingInput;
import net.minecraft.world.item.crafting.RecipeType;
import net.neoforged.bus.api.IEventBus;
import net.neoforged.fml.ModList;
import net.neoforged.fml.common.Mod;
import net.neoforged.neoforge.common.NeoForge;
import net.neoforged.neoforge.event.RegisterGameTestsEvent;
import net.neoforged.neoforge.event.server.ServerAboutToStartEvent;
import net.neoforged.neoforge.gametest.PrefixGameTestTemplate;

@Mod(AcceptanceProbe.ID)
@PrefixGameTestTemplate(false)
public final class AcceptanceProbe {
  static final String ID = "acceptance_probe";
  private static final String CORE = "newhorizons_core";
  private static final Path CANDIDATE = Path.of("mods/candidate.jar");
  private final List<Method> methods = new ArrayList<>();

  public AcceptanceProbe(IEventBus bus) {
    bus.addListener(this::register);
    NeoForge.EVENT_BUS.addListener(this::prepare);
  }

  private void register(RegisterGameTestsEvent event) {
    try {
      methods.add(AcceptanceProbe.class.getMethod("loadsCandidate", GameTestHelper.class));
      if (Boolean.getBoolean("probe.paper")) {
        methods.add(AcceptanceProbe.class.getMethod("craftsPaper", GameTestHelper.class));
      }
      methods.forEach(event::register);
    } catch (NoSuchMethodException error) {
      throw new IllegalStateException("验收方法缺失", error);
    }
  }

  private void prepare(ServerAboutToStartEvent event) {
    GameTestReports.prepare(methods);
  }

  private static String digest(InputStream stream) throws Exception {
    try (stream) {
      var hash = MessageDigest.getInstance("SHA-256");
      byte[] buffer = new byte[65536];
      for (int read = stream.read(buffer); read >= 0; read = stream.read(buffer)) {
        hash.update(buffer, 0, read);
      }
      return HexFormat.of().withUpperCase().formatHex(hash.digest());
    }
  }

  @GameTest(templateNamespace = ID, template = "probe_room")
  public static void loadsCandidate(GameTestHelper helper) throws Exception {
    var container = ModList.get().getModContainerById(CORE);
    helper.assertTrue(container.isPresent(), "找不到候选模组");
    var info = container.orElseThrow().getModInfo();
    Path actual = info.getOwningFile().getFile().getFilePath().toRealPath();
    System.out.println("PROBE_LOADED=" + actual);
    helper.assertTrue(
        Files.isRegularFile(actual) && Files.isSameFile(actual, CANDIDATE), "没有从指定文件加载核心模组");
    String hash = digest(Files.newInputStream(actual));
    System.out.println("PROBE_SHA256=" + hash);
    System.out.println("PROBE_VERSION=" + info.getVersion());
    helper.assertTrue("新视野：核心".equals(info.getDisplayName()), "模组名不一致");
    helper.assertTrue(hash.equals(System.getProperty("probe.hash")), "候选 JAR 指纹不符");
    helper.assertTrue(
        info.getVersion().toString().equals(System.getProperty("probe.version")), "实际版本不符");
    helper.succeed();
  }

  @GameTest(templateNamespace = ID, template = "probe_room")
  public static void craftsPaper(GameTestHelper helper) throws Exception {
    var level = helper.getLevel();
    var id = ResourceLocation.fromNamespaceAndPath(CORE, "paper_from_feather");
    String path = "recipe/paper_from_feather.json";
    var location = ResourceLocation.fromNamespaceAndPath(CORE, path);
    var resources = level.getServer().getResourceManager();
    var data = resources.getResource(location);
    helper.assertTrue(data.isPresent(), "找不到配方资源 " + location);
    var active = data.orElseThrow();
    String hash = digest(active.open());
    System.out.println("PROBE_RESOURCE_PACK=" + active.sourcePackId());
    System.out.println("PROBE_RESOURCE_SHA256=" + hash);
    helper.assertTrue(
        ("mod/" + CORE).equals(active.sourcePackId()), "生效配方来源错误 " + active.sourcePackId());
    try (var jar = new JarFile(CANDIDATE.toFile())) {
      var entry = jar.getJarEntry("data/" + CORE + "/" + path);
      helper.assertTrue(entry != null, "候选 JAR 中没有配方");
      helper.assertTrue(hash.equals(digest(jar.getInputStream(entry))), "加载内容与包内字节不同");
    }
    var manager = level.getRecipeManager();
    helper.assertTrue(manager.byKey(id).isPresent(), "游戏没有加载指定配方 " + id);
    var input = CraftingInput.of(1, 1, List.of(new ItemStack(Items.FEATHER)));
    var found = manager.getRecipeFor(RecipeType.CRAFTING, input, level);
    helper.assertTrue(found.isPresent() && found.orElseThrow().id().equals(id), "羽毛未匹配指定配方");
    var result = found.orElseThrow().value().assemble(input, level.registryAccess());
    System.out.println("PROBE_CRAFT=" + id + " " + result);
    helper.assertTrue(result.is(Items.PAPER) && result.getCount() == 2, "羽毛制纸的产物或数量不符");
    helper.succeed();
  }
}
