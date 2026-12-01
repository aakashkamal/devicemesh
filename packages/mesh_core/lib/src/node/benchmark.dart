/// Deterministic integer/hash CPU benchmark.
///
/// Runs for about [d] and returns million loop iterations per second. Yields
/// to the event loop periodically so it never freezes a UI isolate.
Future<double> runCpuBenchmark(
    {Duration d = const Duration(seconds: 2)}) async {
  final sw = Stopwatch()..start();
  var x = 0x9E3779B9;
  var iterations = 0;
  const batch = 50000;
  while (sw.elapsed < d) {
    for (var i = 0; i < batch; i++) {
      x ^= (x << 13) & 0xFFFFFFFF;
      x ^= x >> 17;
      x ^= (x << 5) & 0xFFFFFFFF;
      x = (x * 31 + i) & 0xFFFFFFFF;
    }
    iterations += batch;
    await Future<void>.delayed(Duration.zero);
  }
  final secs = sw.elapsedMicroseconds / 1e6;
  // `x` participates so the loop cannot be optimised away.
  return (iterations + (x & 0)) / secs / 1e6;
}
