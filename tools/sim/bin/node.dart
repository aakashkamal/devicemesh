import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:devicemesh_sim/cli_args.dart';
import 'package:devicemesh_sim/kernel.dart';
import 'package:mesh_core/mesh_core.dart';

class _Cam implements SensorSource {
  _Cam(this.fps);
  final int fps;
  Timer? _t;
  StreamController<SensorFrame>? _c;
  @override
  Stream<SensorFrame> start(Map<String, dynamic> params) {
    final c = _c = StreamController<SensorFrame>();
    _t = Timer.periodic(Duration(microseconds: 1000000 ~/ fps),
        (_) => c.add(SensorFrame(Uint8List(4096))));
    return c.stream;
  }

  @override
  Future<void> stop() async {
    _t?.cancel();
    await _c?.close();
  }
}

/// Simulated worker process.
Future<void> main(List<String> argv) async {
  final a = CliArgs(argv);
  final id = a.str('id', 'sim-node');
  final speed = a.number('speed', 1.0);
  final battery = a.integer('battery', 80);
  final charging = a.flag('charging', false);
  final invite = a.str('invite', '');
  final camFps = a.integer('camera', 0);
  final secure = a.flag('secure', true) && invite.isNotEmpty;
  final failover = a.flag('failover', false);
  final encryption = a.flag('encryption', true);

  final config = MeshConfig(
      heartbeatInterval: Duration(milliseconds: failover ? 250 : 1000),
      capsInterval: const Duration(seconds: 5),
      encryption: encryption,
      enableFailover: failover);
  final worker = MeshWorker(
    id,
    config,
    consent: camFps > 0 ? const Consent(camera: true, compute: false) : const Consent(),
    capsProvider: () async => Capabilities(
      cpuCores: 4,
      benchScore: 10 * speed,
      freeRamMb: 2048,
      batteryPct: battery,
      charging: charging,
      hasCamera: camFps > 0,
      models: const ['sim', 'detect'],
      deviceModel: 'sim-device',
    ),
  );

  final kernel = ConvKernel();
  final iters = iterationsFor(speed);
  Future<TaskOutput> handler(TaskInput t) async {
    final sum = kernel.run(iters);
    return TaskOutput({'checksum': sum, 'node': id});
  }

  worker.registerHandler('sim', handler);
  worker.registerHandler('detect', handler);
  if (camFps > 0) worker.registerSensor('camera', _Cam(camFps));

  Timer? orphanTimer;
  final done = Completer<void>();
  worker.events.listen((e) async {
    switch (e.type) {
      case WorkerEventType.disconnected:
        orphanTimer ??= Timer(Duration(seconds: failover ? 40 : 15), () {
          if (!done.isCompleted) done.complete();
        });
      case WorkerEventType.connected:
        orphanTimer?.cancel();
        orphanTimer = null;
        if (failover) stdout.writeln('EVENT $id connected');
      case WorkerEventType.rejected:
        if (!done.isCompleted) done.complete();
      case WorkerEventType.failoverStarted:
        stdout.writeln('EVENT $id failover-started');
      case WorkerEventType.promotedToCoordinator:
        final c = e.coordinator!;
        stdout.writeln('EVENT $id PROMOTED epoch=${c.epoch}');
        final end = DateTime.now().add(const Duration(seconds: 15));
        while (c.nodes.where((n) => !n.isLocal && n.status == NodeStatus.alive).length < 2 &&
            DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        stdout.writeln('EVENT $id rejoined=${c.nodes.where((n) => !n.isLocal && n.status == NodeStatus.alive).length}');
        final r = await c.submitJob('sim', [for (var i = 0; i < 60; i++) ChunkInput(params: {'i': i})]);
        stdout.writeln('JOB completed=${r.completed} lost=${r.lost} perNode=${r.perNodeCounts}');
      default:
        break;
    }
  });
  // Windows only supports watching SIGINT (watching SIGTERM throws).
  for (final sig in [ProcessSignal.sigint, if (!Platform.isWindows) ProcessSignal.sigterm]) {
    sig.watch().listen((_) {
      if (!done.isCompleted) done.complete();
    });
  }

  try {
    final uri = a.str('coordinator', 'ws://127.0.0.1:8080');
    if (secure) {
      await worker.connectInvite(PairingInvite.fromUri(Uri.parse(invite)));
    } else {
      await worker.connect(Uri.parse(uri));
    }
  } catch (e) {
    stderr.writeln('$id: cannot connect: $e');
    exit(2);
  }
  await done.future;
  await worker.leave();
  exit(0);
}
