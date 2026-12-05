// Joins N simulated workers (correct code) to a real coordinator and keeps them
// connected for D seconds. Each claims the 'detect' and 'sound' models and answers
// with an empty result after a short delay, so the coordinator schedules real work on them.
// Usage: dart run bin/stress.dart <inviteFile> <n> <seconds> [delayMs]
import 'dart:async';
import 'dart:io';

import 'package:mesh_core/mesh_core.dart';

Future<void> main(List<String> args) async {
  final inv = PairingInvite.fromUri(Uri.parse(File(args[0]).readAsStringSync().trim()));
  final n = int.parse(args[1]);
  final secs = int.parse(args[2]);
  final delay = Duration(milliseconds: int.tryParse(args.elementAtOrNull(3) ?? '') ?? 50);
  final workers = <MeshWorker>[];
  var tasks = 0, rejected = 0, disconnects = 0;
  final sw = Stopwatch()..start();
  await Future.wait([
    for (var i = 0; i < n; i++)
      () async {
        final id = 'zz-stress-${i.toString().padLeft(3, '0')}';
        final w = MeshWorker(id, const MeshConfig(),
            capsProvider: () async => Capabilities(
                cpuCores: 8,
                benchScore: 50,
                batteryPct: 100,
                charging: true,
                models: const ['sim', 'detect', 'sound'],
                deviceModel: 'STRESS-$i'));
        Future<TaskOutput> h(TaskInput t) async {
          await Future<void>.delayed(delay);
          tasks++;
          return const TaskOutput({'objects': [], 'labels': []});
        }
        for (final k in ['sim', 'detect', 'sound']) {
          w.registerHandler(k, h);
        }
        w.events.listen((e) {
          if (e.type == WorkerEventType.rejected) rejected++;
          if (e.type == WorkerEventType.disconnected) disconnects++;
        });
        try {
          await w.connectInvite(inv);
          workers.add(w);
        } catch (e) {
          stdout.writeln('join $id failed: $e');
        }
      }()
  ]);
  stdout.writeln('joined=${workers.length}/$n in ${sw.elapsedMilliseconds}ms rejected=$rejected');
  for (var t = 0; t < secs; t += 5) {
    await Future<void>.delayed(const Duration(seconds: 5));
    final up = workers.where((w) => w.isConnected).length;
    final rtts = workers.map((w) => w.coordinatorRttMs ?? 0).toList()..sort();
    stdout.writeln('t=${t + 5}s connected=$up tasks=$tasks disconnects=$disconnects '
        'rtt p50=${rtts.isEmpty ? 0 : rtts[rtts.length ~/ 2].round()} max=${rtts.isEmpty ? 0 : rtts.last.round()}');
  }
  for (final w in workers) {
    await w.leave();
  }
  stdout.writeln('left all');
  exit(0);
}
