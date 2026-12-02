package dev.elastictriage.application;

/**
 * Deterministic CPU work added to each request, for autoscaling experiments only. Disabled when
 * {@code iterations} is 0.
 */
public record CpuCost(int iterations) {

  private static final long SEED = 0x9E3779B97F4A7C15L;

  public CpuCost {
    if (iterations < 0) {
      throw new IllegalArgumentException("iterations must not be negative");
    }
  }

  /** Runs a xorshift chain. Returning the state keeps the JIT from discarding the loop. */
  long spend() {
    long state = SEED;
    for (int i = 0; i < iterations; i++) {
      state ^= state << 13;
      state ^= state >>> 7;
      state ^= state << 17;
    }
    return state;
  }
}
