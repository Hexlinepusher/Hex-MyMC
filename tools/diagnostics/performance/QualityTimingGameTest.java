package io.github.hexlinepusher.newhorizons_core.gametest;

import io.github.hexlinepusher.newhorizons_core.NewHorizonsCore;
import java.lang.management.ManagementFactory;
import net.minecraft.core.BlockPos;
import net.minecraft.gametest.framework.GameTest;
import net.minecraft.gametest.framework.GameTestHelper;
import net.minecraft.server.level.ServerLevel;
import net.minecraft.world.level.block.Blocks;
import net.neoforged.neoforge.gametest.GameTestHolder;
import net.neoforged.neoforge.gametest.PrefixGameTestTemplate;

@GameTestHolder(NewHorizonsCore.MOD_ID)
@PrefixGameTestTemplate(false)
public final class QualityTimingGameTest {
  private static final int PREPARE = 20;
  private static final int SAMPLES = 100;
  private static final int READS = 1048576;
  private static final boolean EXTRA = Boolean.getBoolean("quality.recheck");

  private static int readBatch(ServerLevel level, BlockPos pos) {
    int total = 0;
    for (int j = 0; j < READS; ++j) {
      if (level.getBlockState(pos).is(Blocks.STONE)) {
        ++total;
      }
    }
    return total;
  }

  private static int recheckPosition(ServerLevel level, BlockPos pos) {
    return readBatch(level, pos) + readBatch(level, pos);
  }

  @jdk.jfr.Name("newhorizons.QualityBatch")
  @jdk.jfr.StackTrace(false)
  public static class QualityBatch extends jdk.jfr.Event {
    public int sample;
    public boolean rechecked;
    public long extraNanos;
    public long lookupNanos;
  }

  @GameTest(template = "core_loading_test", timeoutTicks = 180)
  public static void fixedReadWorkload(GameTestHelper helper) {
    var runtime = ManagementFactory.getRuntimeMXBean();
    long startMs = runtime.getUptime();
    var memory = ManagementFactory.getMemoryMXBean();
    var threads = ManagementFactory.getThreadMXBean();
    helper.assertTrue(
        threads.isCurrentThreadCpuTimeSupported() && threads.isThreadCpuTimeEnabled(),
        "需要采集当前线程 CPU 时间");
    var level = helper.getLevel();
    var origin = helper.absolutePos(BlockPos.ZERO);
    helper.setBlock(BlockPos.ZERO, Blocks.STONE);
    long initialHeap = memory.getHeapMemoryUsage().getUsed();
    System.out.println(
        "NH_START,"
            + runtime.getStartTime()
            + ","
            + startMs
            + ","
            + initialHeap
            + ","
            + Runtime.getRuntime().maxMemory()
            + ","
            + level.getSeed()
            + ","
            + Runtime.getRuntime().availableProcessors()
            + ","
            + ProcessHandle.current().pid());
    System.out.println("NH_SCENARIO,reads=" + READS + ",recheck=" + EXTRA);
    System.out.println("NH_ORIGIN," + origin.toShortString());
    long[] wall = new long[SAMPLES];
    long[] cpu = new long[SAMPLES];
    long[] heap = new long[SAMPLES];
    long[] tick = new long[SAMPLES];
    long[] uptime = new long[SAMPLES];
    for (int offset = 1; offset <= PREPARE + SAMPLES; ++offset) {
      final int index = offset - PREPARE - 1;
      helper.runAfterDelay(
          offset,
          () -> {
            var mark = new QualityBatch();
            mark.sample = index;
            mark.rechecked = EXTRA;
            mark.begin();
            long cpuAtStart = threads.getCurrentThreadCpuTime();
            long begin = System.nanoTime();
            int total = readBatch(level, origin);
            long afterFirst = System.nanoTime();
            if (EXTRA) total += recheckPosition(level, origin);
            long afterLast = System.nanoTime();
            long elapsed = afterLast - begin;
            long threadNs = threads.getCurrentThreadCpuTime() - cpuAtStart;
            mark.lookupNanos = afterFirst - begin;
            mark.extraNanos = EXTRA ? afterLast - afterFirst : 0L;
            mark.end();
            mark.commit();
            helper.assertTrue(total == READS * (EXTRA ? 3 : 1), "同一位置读取结果不一致");
            if (index >= 0) {
              wall[index] = elapsed;
              cpu[index] = threadNs;
              tick[index] = helper.getTick();
              heap[index] = memory.getHeapMemoryUsage().getUsed();
              uptime[index] = runtime.getUptime();
            }
            if (index == SAMPLES - 1) {
              for (int i = 0; i < SAMPLES; i++) {
                System.out.println(
                    "NH_SAMPLE,"
                        + i
                        + ","
                        + tick[i]
                        + ","
                        + uptime[i]
                        + ","
                        + wall[i]
                        + ","
                        + cpu[i]
                        + ","
                        + heap[i]);
              }
              helper.succeed();
            }
          });
    }
  }
}
