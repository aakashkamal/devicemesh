import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mesh_core/mesh_core.dart';

import 'scenario.dart';

/// Runs the same job with plaintext and AES-GCM and prints the overhead.
Future<bool> runCryptoCompare(int nodes, int chunks) async {
  final off = await runScenario(nodes: nodes, chunks: chunks, quiet: true, encryption: false);
  final on = await runScenario(nodes: nodes, chunks: chunks, quiet: true, encryption: true);
  stdout.writeln('mode        wall(ms)  chunks/s  p50  p95  lost');
  for (final e in {'plaintext': off, 'aes-gcm': on}.entries) {
    final r = e.value.report;
    stdout.writeln('${e.key.padRight(10)}  ${r.wallTimeMs.toString().padLeft(8)}  '
        '${r.throughputPerSec.toStringAsFixed(1).padLeft(8)}  '
        '${r.p50Ms.toString().padLeft(3)}  ${r.p95Ms.toString().padLeft(3)}  ${r.lost}');
  }
  final ov = (on.report.wallTimeMs - off.report.wallTimeMs) / off.report.wallTimeMs * 100;
  stdout.writeln('overhead: ${ov.toStringAsFixed(1)}% wall time');
  return on.report.lost == 0 && off.report.lost == 0;
}

Future<Process> _spawn(String script, List<String> args) => Process.start(
    Platform.resolvedExecutable, [Platform.script.resolve(script).toFilePath(), ...args]);

/// Fake camera node at 15 fps, 3 compute nodes, one killed mid-stream.
Future<bool> runStream() async {
  final coord = MeshCoordinator('sim-coord', 'sim-mesh',
      const MeshConfig(heartbeatInterval: Duration(milliseconds: 250)),
      secure: true);
  final port = await coord.start();
  final invite = coord.invite(host: '127.0.0.1').toUri().toString();
  final procs = <String, Process>{};
  Future<void> spawn(String id, List<String> extra) async {
    final p = await _spawn('node.dart', ['--id', id, '--invite', invite, ...extra]);
    p.stdout.drain<void>();
    p.stderr.transform(utf8.decoder).listen((s) => stderr.write('[$id] $s'));
    procs[id] = p;
  }

  try {
    await spawn('cam', ['--camera', '15']);
    for (var i = 0; i < 3; i++) {
      await spawn('sim-$i', ['--speed', '0.5']);
    }
    final end = DateTime.now().add(const Duration(seconds: 30));
    while (coord.nodes.where((n) => n.status == NodeStatus.alive).length < 4) {
      if (DateTime.now().isAfter(end)) throw TimeoutException('nodes did not join');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final s = await coord.startSensorStream(
        sensorNodeId: 'cam', sensor: 'camera', processKind: 'detect');
    stdout.writeln('== stream: cam@15fps -> 3 compute nodes (port $port)');
    await Future<void>.delayed(const Duration(seconds: 4));
    final before = s.stats.framesOut;
    procs['sim-1']!.kill(ProcessSignal.sigkill);
    stdout.writeln('  >> SIGKILL sim-1 (framesOut so far $before)');
    await Future<void>.delayed(const Duration(seconds: 6));
    final st = s.stats;
    await s.stop();
    stdout.writeln('  fps in ${st.fpsIn.toStringAsFixed(1)}  fps out ${st.fpsOut.toStringAsFixed(1)}  '
        'framesIn ${st.framesIn}  framesOut ${st.framesOut}  dropped ${st.dropped}  '
        'droppedOnDeath ${st.droppedOnDeath}  p50 ${st.p50Ms}ms  p95 ${st.p95Ms}ms');
    final ok = st.framesOut > before;
    stdout.writeln(ok ? '  RESULT: OK (stream survived node death)' : '  RESULT: FAIL');
    return ok;
  } finally {
    for (final p in procs.values) {
      p.kill(ProcessSignal.sigkill);
    }
    await coord.stop();
  }
}

/// Coordinator process killed; lowest-id worker promotes; new job completes.
Future<bool> runFailover() async {
  final coordP = await _spawn('coordinator.dart', ['--failover']);
  final invCompleter = Completer<String>();
  coordP.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
    if (l.startsWith('INVITE ') && !invCompleter.isCompleted) {
      invCompleter.complete(l.substring(7));
    }
  });
  coordP.stderr.drain<void>();
  final invite = await invCompleter.future.timeout(const Duration(seconds: 30));
  final procs = <Process>[];
  final lines = <String>[];
  final jobDone = Completer<String>();
  for (final id in ['node-b', 'node-a', 'node-c']) {
    final p = await _spawn('node.dart', ['--id', id, '--invite', invite, '--failover', 'true', '--speed', '2']);
    procs.add(p);
    p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      lines.add(l);
      stdout.writeln('  [$id] $l');
      if (l.startsWith('JOB') && !jobDone.isCompleted) jobDone.complete(l);
    });
    p.stderr.drain<void>();
  }
  try {
    while (lines.where((l) => l.endsWith('connected')).length < 3) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    stdout.writeln('== failover: SIGKILL coordinator process');
    final t0 = DateTime.now();
    coordP.kill(ProcessSignal.sigkill);
    final job = await jobDone.future.timeout(const Duration(seconds: 40));
    stdout.writeln('  new job finished ${DateTime.now().difference(t0).inMilliseconds}ms after kill: $job');
    final ok = job.contains('lost=0') && job.contains('completed=60');
    stdout.writeln(ok ? '  RESULT: OK' : '  RESULT: FAIL');
    return ok;
  } finally {
    for (final p in procs) {
      p.kill(ProcessSignal.sigkill);
    }
    coordP.kill(ProcessSignal.sigkill);
  }
}
