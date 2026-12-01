import 'package:devicemesh/services/bench_controller.dart';
import 'package:devicemesh/screens/coordinator_shell.dart';
import 'package:devicemesh/screens/join_screen.dart';
import 'package:devicemesh/screens/role_screen.dart';
import 'package:devicemesh/screens/sheets.dart';
import 'package:devicemesh/screens/worker_screen.dart';
import 'package:devicemesh/services/coordinator_controller.dart';
import 'package:devicemesh/services/models.dart';
import 'package:devicemesh/services/worker_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesh_core/mesh_core.dart';

import 'harness.dart';

Future<void> shot(WidgetTester t, String name) => expectLater(
    find.byType(MaterialApp), matchesGoldenFile('../../docs/screens/$name.png'));

Override coord(CoordinatorState s) =>
    coordinatorProvider.overrideWith(() => FakeCoordinator(s));

void main() {
  setUpAll(loadFonts);

  testWidgets('role', (t) async {
    await pumpScreen(t, const RoleScreen());
    await shot(t, 'role');
  });

  testWidgets('join nearby', (t) async {
    await pumpScreen(t, const JoinScreen(), overrides: [
      joinProvider.overrideWith(() => FakeJoin(const JoinState(
            camera: CameraPerm.granted,
            searching: false,
            meshes: [
              MeshTarget(meshId: 'a', host: '192.168.1.23', port: 54012, name: 'Pixel 8'),
              MeshTarget(meshId: 'b', host: '192.168.1.41', port: 49822, name: 'Living room tablet'),
            ],
          )))
    ]);
    await shot(t, 'join_nearby');
  });

  testWidgets('join empty', (t) async {
    await pumpScreen(t, const JoinScreen(), overrides: [
      joinProvider.overrideWith(() => FakeJoin(const JoinState(
          camera: CameraPerm.denied, searching: false, timedOut: true)))
    ]);
    await shot(t, 'join_empty');
  });

  testWidgets('coordinator empty', (t) async {
    await pumpScreen(t, const CoordinatorShell(),
        overrides: [coord(coordState())]);
    await shot(t, 'coordinator_empty');
  });

  for (final small in [false, true]) {
    testWidgets('coordinator live ${small ? 'small' : ''}', (t) async {
      await pumpScreen(t, const CoordinatorShell(),
          size: small ? const Size(360, 780) : const Size(412, 915),
          bus: liveBus(),
          overrides: [coord(coordState(nodes: liveNodes))]);
      expect(t.takeException(), isNull);
      await shot(t, small ? 'coordinator_live_small' : 'coordinator_live');
    });
  }

  testWidgets('node sheet', (t) async {
    await pumpScreen(t, const CoordinatorShell(),
        bus: liveBus(), overrides: [coord(coordState(nodes: liveNodes))]);
    showNodeSheet(t.element(find.byType(CoordinatorShell)), liveNodes[0]);
    await t.pumpAndSettle();
    await shot(t, 'node_sheet');
  });

  testWidgets('bench running', (t) async {
    await pumpScreen(t, const CoordinatorShell(initialTab: 2), overrides: [
      coord(coordState(nodes: liveNodes.take(2).toList())),
      benchOv(BenchViewState(
          dataset: fakeDataset,
          running: true,
          total: 300,
          done: 214,
          perNode: const {'a': 128, 'b': 86}))
    ]);
    await shot(t, 'bench_running');
  });

  testWidgets('bench done', (t) async {
    await pumpScreen(t, const CoordinatorShell(initialTab: 2), overrides: [
      coord(coordState(nodes: liveNodes.take(2).toList())),
      benchOv(BenchViewState(
          dataset: fakeDataset,
          last: fakeRun('r2', 2, 28.5),
          history: [fakeRun('r2', 2, 28.5), fakeRun('r1', 1, 16.2)],
          csvPath: '/data/user/0/com.devicemesh.devicemesh/app_flutter/exports/devicemesh_1.csv'))
    ]);
    await shot(t, 'bench_done');
  });

  for (final small in [false, true]) {
    testWidgets('worker working ${small ? 'small' : ''}', (t) async {
      await pumpScreen(t, const WorkerScreen(),
          size: small ? const Size(360, 780) : const Size(412, 915),
          overrides: [
            workerProvider.overrideWith(() => FakeWorker(const WorkerState(
                status: WorkerStatus.working,
                chunksDone: 128,
                lastTaskMs: 38,
                rttMs: 24,
                coordinatorName: 'Pixel 8',
                consent: Consent(camera: false, mic: false, compute: true),
                battery: 76,
                score: 41.2,
                cores: 8)))
          ]);
      expect(t.takeException(), isNull);
      await shot(t, small ? 'worker_small' : 'worker_working');
    });
  }

  testWidgets('worker disconnected', (t) async {
    await pumpScreen(t, const WorkerScreen(), overrides: [
      workerProvider.overrideWith(() => FakeWorker(const WorkerState(
          status: WorkerStatus.disconnected,
          chunksDone: 128,
          coordinatorName: 'Pixel 8',
          battery: 76,
          score: 41.2,
          cores: 8)))
    ]);
    await shot(t, 'worker_disconnected');
  });

  testWidgets('settings', (t) async {
    await pumpScreen(t, const CoordinatorShell(initialTab: 3),
        overrides: [coord(coordState(nodes: liveNodes))]);
    await shot(t, 'settings');
  });
}
