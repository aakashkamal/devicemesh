import 'dart:async';

import 'package:mesh_core/mesh_core.dart';

/// Short timings so tests run fast.
const fastConfig = MeshConfig(
  heartbeatInterval: Duration(milliseconds: 100),
  missedBeatsForDead: 3,
  capsInterval: Duration(milliseconds: 200),
  chunkTimeout: Duration(seconds: 15),
  maxInflightPerNode: 2,
  reconnectBackoffMin: Duration(milliseconds: 50),
  reconnectBackoffMax: Duration(milliseconds: 200),
);

Capabilities simCaps({double bench = 10, int battery = 100, int cores = 4}) =>
    Capabilities(
      cpuCores: cores,
      benchScore: bench,
      freeRamMb: 1024,
      batteryPct: battery,
      charging: true,
      models: const ['sim'],
      deviceModel: 'test',
    );

/// Creates a worker with a `sim` handler sleeping [delay].
MeshWorker makeWorker(
  String id, {
  MeshConfig config = fastConfig,
  Capabilities Function()? caps,
  Duration delay = const Duration(milliseconds: 5),
  Consent consent = const Consent(),
}) {
  final w = MeshWorker(id, config,
      capsProvider: () async => (caps ?? simCaps)(), consent: consent);
  w.registerHandler('sim', (t) async {
    await Future<void>.delayed(delay);
    return TaskOutput({'i': t.params['i'], 'by': id});
  });
  return w;
}

Future<void> waitFor(bool Function() cond,
    {Duration timeout = const Duration(seconds: 5)}) async {
  final end = DateTime.now().add(timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('waitFor timed out');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

int aliveCount(MeshCoordinator c) =>
    c.nodes.where((n) => n.status == NodeStatus.alive).length;

List<ChunkInput> inputs(int n) =>
    [for (var i = 0; i < n; i++) ChunkInput(params: {'i': i})];
