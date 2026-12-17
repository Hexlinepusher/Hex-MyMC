package io.github.hexlinepusher.newhorizons_core.gametest;

import io.github.hexlinepusher.newhorizons_core.NewHorizonsCore;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import net.minecraft.commands.CommandSource;
import net.minecraft.gametest.framework.GameTest;
import net.minecraft.gametest.framework.GameTestHelper;
import net.minecraft.network.chat.Component;
import net.neoforged.neoforge.gametest.GameTestHolder;
import net.neoforged.neoforge.gametest.PrefixGameTestTemplate;

@GameTestHolder(NewHorizonsCore.MOD_ID)
@PrefixGameTestTemplate(false)
public final class StandaloneCommands implements CommandSource {
  private final List<String> messages = new ArrayList<>();

  @Override
  public void sendSystemMessage(Component message) {
    messages.add(message.getString());
  }

  @Override
  public boolean acceptsSuccess() {
    return true;
  }

  @Override
  public boolean acceptsFailure() {
    return true;
  }

  @Override
  public boolean shouldInformAdmins() {
    return false;
  }

  @GameTest(template = "core_loading_test")
  public static void verifiesChestCommands(GameTestHelper helper) throws IOException {
    var level = helper.getLevel();
    for (int x = -1; x <= 0; x++) {
      for (int z = -1; z <= 0; z++) {
        level.getChunk(x, z);
      }
    }
    var server = level.getServer();
    var output = new StandaloneCommands();
    var source = server.createCommandSourceStack().withSource(output);
    for (var command : Files.readAllLines(Path.of("commands.txt"))) {
      var parsed = server.getCommands().getDispatcher().parse(command, source);
      helper.assertTrue(!parsed.getReader().canRead(), "命令无法完整解析 " + command);
      if (!command.startsWith("give ")) {
        server.getCommands().performPrefixedCommand(source, command);
      }
    }
    Files.write(Path.of("chest.txt"), output.messages);
    helper.assertTrue(
        output.messages.stream().anyMatch(line -> line.contains("nh_round")), "缺少箱子标记");
    helper.succeed();
  }
}
