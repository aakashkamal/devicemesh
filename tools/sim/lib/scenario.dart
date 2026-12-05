import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mesh_core/mesh_core.dart';

/// Outcome of one simulator run.
class ScenarioResult {
  /// Creates a result.
  ScenarioResult(this.report, {this.detectionMs, this.recoveryMs});

  /// Job report.
  final JobReport report;

  /// Kill to NodeDead (ms), if a node was killed.
  final int? detectionMs;

  /// Kill to first requeued chunk completed (ms).
  final int? recoveryMs;
}

/// Runs a coordinator in-process with [nodes] `node.dart` child processes.
Future<ScenarioResult> runScenario({
  required int nodes,
  required int chunks,
  int killAt = 0,
  String mode = 'crash',
  String? csvPath,
  bool quiet = false,
  bool secure = true,
  bool encryption = true,
}) async {
  void say(String s) {
    if (!quiet) stdout.writeln(s);
  }

  if (mode == 'hang' && Platform.isWindows) {
    // Windows has no SIGSTOP: Process.kill would terminate instead, silently
    // turning the hang scenario into a crash.
    throw UnsupportedError('--mode hang needs SIGSTOP, which Windows lacks');
  }

  final config = MeshConfig(
      heartbeatInterval: const Duration(milliseconds: 250), encryption: encryption);
  final coord = MeshCoordinator('sim-coord', 'sim-mesh', config, secure: secure);
  final port = await coord.start();
  final inviteUri = secure ? coord.invite(host: '127.0.0.1', name: 'sim').toUri().toString() : '';
  final procs = <String, Process>{};
  final nodeScript = Platform.script.resolve('node.dart').toFilePath();
  final t0 = DateTime.now();

  final joined = Completer<void>();
  var joinCount = 0;
  final requeuedFromVictim = <String>{};
  var completedCount = 0;
  DateTime? killTime, deadTime, recoveredTime;
  const victim = 'sim-1';
  var killed = false;

  void kill() {
    killed = true;
    killTime = DateTime.now();
    final p = procs[victim]!;
    p.kill(mode == 'hang' ? ProcessSignal.sigstop : ProcessSignal.sigkill);
    say('  >> ${mode == 'hang' ? 'SIGSTOP' : 'SIGKILL'} $victim '
        'after $completedCount chunks');
  }

  coord.events.listen((e) {
    switch (e) {
      case NodeJoined():
        if (++joinCount == nodes && !joined.isCompleted) joined.complete();
      case NodeDead(:final nodeId) when nodeId == victim && killed:
        deadTime ??= DateTime.now();
      case ChunkRequeued(:final chunkId, :final fromNodeId)
          when fromNodeId == victim && killed:
        requeuedFromVictim.add(chunkId);
      case ChunkCompleted(:final chunkId):
        completedCount++;
        if (killed && recoveredTime == null && requeuedFromVictim.contains(chunkId)) {
          recoveredTime = DateTime.now();
        }
        if (killAt > 0 && !killed && completedCount >= killAt) kill();
      default:
        break;
    }
  });

  Future<void> cleanup() async {
    for (final p in procs.values) {
      p.kill(ProcessSignal.sigcont);
      p.kill(ProcessSignal.sigkill);
    }
    await coord.stop();
  }

  try {
    for (var i = 0; i < nodes; i++) {
      final id = 'sim-$i';
      final p = await Process.start(Platform.resolvedExecutable, [
        nodeScript,
        '--coordinator', 'ws://127.0.0.1:$port',
        '--id', id,
        '--speed', '1.0',
        if (secure) ...['--invite', inviteUri],
        '--encryption', '$encryption',
        '--battery', '80',
        '--charging', 'false',
      ]);
      p.stdout.drain<void>();
      p.stderr.transform(utf8.decoder).listen((s) => stderr.write('[$id] $s'));
      procs[id] = p;
    }
    await joined.future.timeout(const Duration(seconds: 30));
    final joinMs = DateTime.now().difference(t0).inMilliseconds;
    say('== DeviceMesh sim: $nodes nodes, $chunks chunks'
        '${killAt > 0 ? ', $mode at $killAt' : ''}');
    say('  all nodes joined in ${joinMs}ms (incl. process start)');

    final report = await coord
        .submitJob('sim', [for (var i = 0; i < chunks; i++) ChunkInput(params: {'i': i})])
        .timeout(const Duration(minutes: 5));

    final detection = (killTime != null && deadTime != null)
        ? deadTime!.difference(killTime!).inMilliseconds
        : null;
    final recovery = (killTime != null && recoveredTime != null)
        ? recoveredTime!.difference(killTime!).inMilliseconds
        : null;

    say('  completed ${report.completed}/${report.total}  lost=${report.lost}  '
        'requeued=${report.requeued}  duplicates=${report.duplicates}');
    say('  wall ${report.wallTimeMs}ms  throughput '
        '${report.throughputPerSec.toStringAsFixed(1)} chunks/s  '
        'p50 ${report.p50Ms}ms  p95 ${report.p95Ms}ms');
    say('  security: ${secure ? (encryption ? 'paired+AES-GCM' : 'paired, plaintext') : 'off'}'
        '${secure ? '  encrypt ${coord.securityStats.encryptUs}us/${coord.securityStats.encryptBytes}B  decrypt ${coord.securityStats.decryptUs}us/${coord.securityStats.decryptBytes}B' : ''}');
    say('  per-node: ${(report.perNodeCounts.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => '${e.key}=${e.value}').join('  ')}');
    if (killTime != null) {
      say('  detection (kill -> NodeDead): ${detection ?? 'n/a'} ms');
      say('  recovery (kill -> first requeued chunk done): ${recovery ?? 'n/a'} ms');
    }
    if (csvPath != null) {
      await File(csvPath).writeAsString(report.toCsv());
      say('  csv written to $csvPath');
    }
    say(report.lost == 0 ? '  RESULT: OK (lost=0)' : '  RESULT: FAIL (lost=${report.lost})');
    return ScenarioResult(report, detectionMs: detection, recoveryMs: recovery);
  } finally {
    await cleanup();
  }
}
