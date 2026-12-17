package io.github.hexlinepusher.newhorizons_core;

public final class DynamicCalculation {
  private DynamicCalculation() {}

  public static void main(String[] args) throws ReflectiveOperationException {
    Class<?> type = Class.forName(args[0]);
    Object result = type.getMethod("abs", int.class).invoke(null, -42);
    System.out.println("PROBE_RESULT=" + result);
  }
}
