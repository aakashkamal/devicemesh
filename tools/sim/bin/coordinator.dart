import 'dart:async';
import 'dart:io';

import 'package:devicemesh_sim/cli_args.dart';
import 'package:mesh_core/mesh_core.dart';

/// Standalone secure coordinator; prints `INVITE <uri>` and runs until killed.
Future<void> main(List<String> argv) async {
  final a = CliArgs(argv);
  final c = MeshCoordinator(
    'sim-coord',
    'sim-mesh',
    MeshConfig(
        heartbeatInterval: const Duration(milliseconds: 250),
        capsInterval: const Duration(seconds: 1),
        enableFailover: a.flag('failover', false)),
    secure: true,
  );
  await c.start();
  stdout.writeln('INVITE ${c.invite(host: '127.0.0.1', name: 'sim').toUri()}');
  await Completer<void>().future;
}
