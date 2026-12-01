import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:devicemesh_sim/cli_args.dart';
import 'package:mesh_core/mesh_core.dart';

/// Simulated worker process.
Future<void> main(List<String> argv) async {
  final a = CliArgs(argv);
  final id = a.str('id', 'sim-node');
  final speed = a.number('speed', 1.0);
  final battery = a.integer('battery', 80);
  final charging = a.flag('charging', false);
  final rnd = Random(id.hashCode);

  const config = MeshConfig(capsInterval: Duration(seconds: 5));
  final worker = MeshWorker(
    id,
    MeshConfig(
      heartbeatInterval: config.heartbeatInterval,
      capsInterval: config.capsInterval,
    ),
    capsProvider: () async => Capabilities(
      cpuCores: 4,
      benchScore: 10 * speed,
      freeRamMb: 2048,
      batteryPct: battery,
      charging: charging,
      models: const ['sim', 'detect'],
      deviceModel: 'sim-device',
    ),
  );

  Future<TaskOutput> handler(TaskInput t) async {
    final ms = 40 / speed * (0.8 + 0.4 * rnd.nextDouble());
    await Future<void>.delayed(Duration(microseconds: (ms * 1000).round()));
    return TaskOutput({
      'detections': [
        {
          'label': 'person',
          'conf': 0.5 + 0.5 * rnd.nextDouble(),
          'box': [rnd.nextInt(300), rnd.nextInt(300), 64, 128],
        },
      ],
    });
  }

  worker.registerHandler('sim', handler);
  worker.registerHandler('detect', handler);

  Timer? orphanTimer;
  final done = Completer<void>();
  worker.events.listen((e) {
    switch (e.type) {
      case WorkerEventType.disconnected:
        // Do not outlive a vanished coordinator.
        orphanTimer ??= Timer(const Duration(seconds: 15), () {
          if (!done.isCompleted) done.complete();
        });
      case WorkerEventType.connected:
        orphanTimer?.cancel();
        orphanTimer = null;
      case WorkerEventType.rejected:
        if (!done.isCompleted) done.complete();
      default:
        break;
    }
  });
  for (final sig in [ProcessSignal.sigint, ProcessSignal.sigterm]) {
    sig.watch().listen((_) {
      if (!done.isCompleted) done.complete();
    });
  }

  try {
    await worker.connect(Uri.parse(a.str('coordinator', 'ws://127.0.0.1:8080')));
  } catch (e) {
    stderr.writeln('$id: cannot connect: $e');
    exit(2);
  }
  await done.future;
  await worker.leave();
  exit(0);
}
