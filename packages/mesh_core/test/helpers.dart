import 'dart:async';
import 'dart:typed_data';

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

Capabilities simCaps(
        {double bench = 10, int battery = 100, int cores = 4, String model = 'test'}) =>
    Capabilities(
      cpuCores: cores,
      benchScore: bench,
      freeRamMb: 1024,
      batteryPct: battery,
      charging: true,
      models: const ['sim'],
      deviceModel: model,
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

MeshConfig cfg({bool encryption = true, bool failover = false}) => MeshConfig(
      heartbeatInterval: fastConfig.heartbeatInterval,
      missedBeatsForDead: fastConfig.missedBeatsForDead,
      capsInterval: fastConfig.capsInterval,
      chunkTimeout: fastConfig.chunkTimeout,
      maxInflightPerNode: fastConfig.maxInflightPerNode,
      reconnectBackoffMin: fastConfig.reconnectBackoffMin,
      reconnectBackoffMax: fastConfig.reconnectBackoffMax,
      encryption: encryption,
      enableFailover: failover,
    );

/// A secure coordinator plus its invite for 127.0.0.1.
Future<(MeshCoordinator, PairingInvite)> bootSecure(
    {MeshConfig? config, LocalWorkerConfig? local}) async {
  final c = MeshCoordinator('coord', 'mesh', config ?? cfg(),
      secure: true, localWorker: local);
  await c.start();
  return (c, c.invite(host: '127.0.0.1', name: 'test'));
}

/// Fake camera producing [fps] frames per second.
class FakeCamera implements SensorSource {
  FakeCamera(this.fps);
  final int fps;
  bool stopped = false;
  int produced = 0;
  Timer? _t;
  StreamController<SensorFrame>? _c;

  @override
  Stream<SensorFrame> start(Map<String, dynamic> params) {
    stopped = false;
    final c = _c = StreamController<SensorFrame>();
    _t = Timer.periodic(Duration(microseconds: 1000000 ~/ fps), (_) {
      if (!c.isClosed) c.add(SensorFrame(Uint8List(64), params: {'n': produced++}));
    });
    return c.stream;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    _t?.cancel();
    await _c?.close();
  }
}
