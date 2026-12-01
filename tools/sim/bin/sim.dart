import 'dart:async';
import 'dart:io';

import 'package:devicemesh_sim/cli_args.dart';
import 'package:devicemesh_sim/extra_scenarios.dart';
import 'package:devicemesh_sim/scenario.dart';

Future<void> main(List<String> argv) async {
  final a = CliArgs(argv);
  final nodes = a.integer('nodes', 3);
  final chunks = a.integer('chunks', 300);
  final killAt = a.integer('kill-at', 0);
  final mode = a.str('mode', 'crash');
  final csv = a.str('csv', '');
  if (mode != 'crash' && mode != 'hang') {
    stderr.writeln('--mode must be crash or hang');
    exit(64);
  }

  final secure = a.str('secure', 'on') != 'off';
  if (a.flag('crypto-compare', false)) {
    exit(await runCryptoCompare(nodes, chunks) ? 0 : 1);
  }
  if (a.flag('failover', false)) exit(await runFailover() ? 0 : 1);
  if (a.flag('stream', false)) exit(await runStream() ? 0 : 1);

  if (a.flag('scale', false)) {
    final times = <int, ScenarioResult>{};
    for (final n in [1, 2, 3]) {
      times[n] = await runScenario(nodes: n, chunks: chunks, quiet: true, secure: secure);
    }
    final base = times[1]!.report.wallTimeMs;
    stdout.writeln('nodes  wall(ms)  chunks/s  speed-up  lost');
    for (final e in times.entries) {
      final r = e.value.report;
      stdout.writeln('${e.key.toString().padLeft(5)}  '
          '${r.wallTimeMs.toString().padLeft(8)}  '
          '${r.throughputPerSec.toStringAsFixed(1).padLeft(8)}  '
          '${(base / r.wallTimeMs).toStringAsFixed(2).padLeft(7)}x  ${r.lost}');
    }
    exit(times.values.every((r) => r.report.lost == 0) ? 0 : 1);
  }

  final res = await runScenario(
    nodes: nodes,
    chunks: chunks,
    killAt: nodes >= 2 ? killAt : 0,
    mode: mode,
    csvPath: csv.isEmpty ? null : csv,
    secure: secure,
  );
  exit(res.report.lost == 0 && res.report.completed == chunks ? 0 : 1);
}
