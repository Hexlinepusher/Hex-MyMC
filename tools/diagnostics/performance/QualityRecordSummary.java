import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.TreeMap;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import jdk.jfr.consumer.RecordedEvent;
import jdk.jfr.consumer.RecordingFile;

final class QualityRecordSummary {
  static void check(boolean condition, String message) {
    if (!condition) throw new IllegalStateException(message);
  }

  static double median(long[] data) {
    long[] sorted = data.clone();
    Arrays.sort(sorted);
    return (sorted[49] + sorted[50]) / 2.0;
  }

  static long p95(long[] data) {
    long[] sorted = data.clone();
    Arrays.sort(sorted);
    return sorted[94];
  }

  static final Set<Long> pids = new HashSet<>();
  static final List<String> summary = new ArrayList<>();
  static final List<String> trace = new ArrayList<>();

  private static long cores;

  static void examine(Path dir, String id) throws Exception {
    String log = Files.readString(dir.resolve(id + ".log"));
    Matcher m = Pattern.compile("NH_START,([0-9,]+)").matcher(log);
    check(m.find() && log.contains("BUILD SUCCESSFUL"), id);
    long[] h = Arrays.stream(m.group(1).split(",")).mapToLong(Long::parseLong).toArray();
    long pid = h[6];
    if (cores == 0) cores = h[5];
    check(h[3] == 2147483648L && h[4] == 0 && h[5] == cores && pids.add(pid), "运行条件有变化 " + id);
    List<String> rows = Files.readAllLines(dir.resolve(id + ".csv"));
    check(rows.size() == 101, "sample count");
    long[] elapsed = new long[100], cpu = new long[100], heap = new long[100], up = new long[100];
    for (int i = 0; i < 100; ++i) {
      var row = rows.get(i + 1);
      check(log.contains(row), "missing in log");
      String[] fields = row.split(",");
      check(
          Integer.parseInt(fields[1]) == i && Integer.parseInt(fields[2]) == i + 21, "index " + id);
      up[i] = Long.parseLong(fields[3]);
      elapsed[i] = Long.parseLong(fields[4]);
      cpu[i] = Long.parseLong(fields[5]);
      heap[i] = Long.parseLong(fields[6]);
      check(up[i] >= (i == 0 ? h[1] : up[i - 1]) && elapsed[i] > 0 && heap[i] > 0, "sample " + id);
    }
    long[] first = new long[100], extra = new long[100];
    boolean rerun = id.startsWith("b");
    int marks = 0, gc = 0;
    TreeMap<Integer, RecordedEvent> batches = new TreeMap<>();
    List<RecordedEvent> exec = new ArrayList<>();
    List<RecordedEvent> gcs = new ArrayList<>();
    try (RecordingFile recording = new RecordingFile(dir.resolve(id + ".jfr"))) {
      while (recording.hasMoreEvents()) {
        var event = recording.readEvent();
        switch (event.getEventType().getName()) {
          case "newhorizons.QualityBatch" -> {
            int i = event.getInt("sample");
            check(i >= -20 && i < 100 && batches.put(i, event) == null, "marker " + id);
            check(event.getBoolean("rechecked") == rerun, "variant " + id);
            check(event.getThread().getJavaName().equals("Server thread"), "thread " + id);
            ++marks;
            if (i < 0) continue;
            first[i] = event.getLong("lookupNanos");
            extra[i] = event.getLong("extraNanos");
            check(first[i] > 0 && ((extra[i] > 0) == rerun), "cost");
            long residual = elapsed[i] - first[i] - extra[i];
            check(rerun ? residual == 0 : residual >= 0, "time " + id);
          }
          case "jdk.ExecutionSample" -> exec.add(event);
          case "jdk.GarbageCollection" -> gcs.add(event);
        }
      }
    }
    check(marks == 120, "缺少预热或实测标记 " + id);
    Instant start = batches.get(0).getStartTime();
    Instant end = batches.get(99).getEndTime();
    check(log.contains("NH_SCENARIO,reads=1048576,recheck=" + rerun), "工作量不符 " + id);
    for (var e : gcs) if (!e.getEndTime().isBefore(start) && !e.getStartTime().isAfter(end)) gc++;
    int hits = 0, server = 0, read = 0, recheck = 0;
    var examples = new LinkedHashMap<String, String>();
    for (var e : exec) {
      if (e.getStartTime().isBefore(start) || e.getStartTime().isAfter(end)) continue;
      ++hits;
      if (!e.getThread("sampledThread").getJavaName().equals("Server thread")) continue;
      ++server;
      if (e.getStackTrace() == null) continue;
      String stack =
          e.getStackTrace().getFrames().stream()
              .map(
                  f ->
                      f.getMethod().getType().getName()
                          + "."
                          + f.getMethod().getName()
                          + ":"
                          + f.getLineNumber())
              .collect(Collectors.joining(" <- "));
      boolean second = stack.contains("QualityTimingGameTest.recheckPosition:");
      if (second) ++recheck;
      if (stack.contains("QualityTimingGameTest.readBatch:")) {
        ++read;
        examples.putIfAbsent(second ? "extra" : "first", e.getStartTime() + " " + stack);
      }
    }
    if (read == 0 || (rerun && recheck == 0)) {
      trace.add(id + " 采样不足，请延长用例或重新采集。");
    }
    String line =
        String.format(
            Locale.ROOT,
            "%s,%d,%d,%d,%.3f,%.3f,%.3f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%d,%.3f,%d,%d,%d,%d,%d,%d,%d,%d",
            id,
            pid,
            1048576,
            rerun ? 3 : 1,
            h[1] / 1000.0,
            h[2] / 1048576.0,
            Arrays.stream(heap).max().orElseThrow() / 1048576.0,
            median(elapsed) / 1e6,
            p95(elapsed) / 1e6,
            median(first) / 1e6,
            median(extra) / 1e6,
            Arrays.stream(elapsed).sum() / 1e6,
            Arrays.stream(extra).sum() / 1e6,
            Arrays.stream(cpu).filter(v -> v == 0).count(),
            Duration.between(start, end).toNanos() / 1e6,
            exec.size(),
            hits,
            server,
            read,
            recheck,
            gcs.size(),
            gc,
            marks);
    summary.add(line);
    trace.add(id + " " + start + " .. " + end + " JFR");
    examples.forEach((name, stack) -> trace.add(name + " " + stack));
    System.out.println(line);
  }

  public static void main(String[] args) throws Exception {
    Path base = Path.of(args[0]);
    summary.add(
        "id,pid,reads_per_pass,passes,entry_s,entry_heap_MiB,max_sampled_heap_MiB,median_ms,p95_ms,median_first_ms,median_extra_ms,sum_ms,sum_extra_ms,cpu_zero_n,window_ms,all_samples,window_samples,server_samples,read_stacks,recheck_stacks,all_gc,window_gc,jfr_marks");
    for (String id : List.of("longwarm", "a1", "b1", "a2", "b2", "a3", "b3", "a4"))
      examine(base, id);
    Files.write(base.resolve("series.csv"), summary);
    Files.write(base.resolve("sample-stacks.txt"), trace);
  }
}
