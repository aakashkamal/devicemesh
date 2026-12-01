import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:devicemesh/screens/coordinator_shell.dart';
import 'package:devicemesh/screens/join_screen.dart';
import 'package:devicemesh/screens/join_sheets.dart';
import 'package:devicemesh/screens/sheets.dart';
import 'package:devicemesh/screens/worker_screen.dart';
import 'package:devicemesh/services/coordinator_controller.dart';
import 'package:devicemesh/services/live_controller.dart';
import 'package:devicemesh/services/models.dart';
import 'package:devicemesh/services/worker_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesh_core/mesh_core.dart' hide MeshMetrics;

import 'harness.dart';
import 'package:devicemesh/services/bench_controller.dart';

Future<void> shot(WidgetTester t, String name) => expectLater(
    find.byType(MaterialApp), matchesGoldenFile('../../docs/screens/$name.png'));

Override coord(CoordinatorState s) =>
    coordinatorProvider.overrideWith(() => FakeCoordinator(s));

class FakeVision extends VisionController {
  FakeVision(this.s);
  final LiveState s;
  @override
  LiveState build() => s;
}

NodeView camNode(String id, String name, {bool shared = true}) => NodeView(
      id: id,
      name: name,
      caps: Capabilities(
          cpuCores: 8, benchScore: 30, hasCamera: true, hasMic: true, deviceModel: name),
      consent: Consent(camera: shared, mic: shared),
      status: NodeLive.alive,
      completed: 20,
      score: 14,
    );

Future<ui.Image> fakeFrame() {
  const w = 240, h = 320;
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      final inCup = x > 70 && x < 130 && y > 150 && y < 230;
      final inLap = x > 120 && x < 220 && y > 200 && y < 270;
      px[i] = inCup ? 220 : (inLap ? 90 : 150 - y ~/ 5);
      px[i + 1] = inCup ? 215 : (inLap ? 95 : 140 - y ~/ 6);
      px[i + 2] = inCup ? 205 : (inLap ? 105 : 125);
      px[i + 3] = 255;
    }
  }
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

CoordinatorState secureState({List<NodeView> nodes = const []}) =>
    coordState(nodes: nodes).copyWith(
      secure: true,
      joinCode: 'K7QM-3X9P-4TRD-82HW',
      coordinatorPub: 'm3vA8m1T0m0mQb1t8w1m3vA8m1T0m0mQb1t8w1xxxx0=',
      inviteUri: const PairingInvite(
              meshId: 'a1b2c3d4',
              host: '192.168.1.23',
              port: 47800,
              name: 'Pixel 8',
              coordinatorPub: 'm3vA8m1T0m0mQb1t8w1m3vA8m1T0m0mQb1t8w1xxxx0=',
              code: 'K7QM-3X9P-4TRD-82HW')
          .toUri()
          .toString(),
      port: 47800,
      rejected: 2,
      badFrames: 1,
      paired: const [
        PairedNode('a', 'Pixel 7', '9f3a21c4'),
        PairedNode('b', 'Galaxy A52', '1c07be55')
      ],
    );

void main() {
  setUpAll(loadFonts);

  testWidgets('vision live', (t) async {
    final img = (await t.runAsync(fakeFrame))!;
    final nodes = [camNode('a', 'Pixel 7'), camNode('b', 'Galaxy A52')];
    await pumpScreen(t, const CoordinatorShell(initialTab: 1), overrides: [
      coord(secureState(nodes: nodes)),
      visionProvider.overrideWith(() => FakeVision(LiveState(
            running: true,
            nodeId: 'a',
            frame: img,
            computedBy: 'b',
            detections: const [
              Detection('cup', 0.82, [0.28, 0.46, 0.55, 0.72]),
              Detection('laptop', 0.64, [0.5, 0.62, 0.92, 0.85]),
            ],
            fpsIn: 7.8,
            fpsOut: 7.4,
            p95: 142,
            dropped: 3,
            share: const {'a': 38, 'b': 31},
          )))
    ]);
    expect(t.takeException(), isNull);
    await shot(t, 'vision_live');
  });

  testWidgets('vision empty', (t) async {
    await pumpScreen(t, const CoordinatorShell(initialTab: 1),
        overrides: [coord(secureState())]);
    await shot(t, 'vision_empty');
  });

  testWidgets('invite sheet', (t) async {
    await pumpScreen(t, const CoordinatorShell(), overrides: [coord(secureState())]);
    showInviteSheet(t.element(find.byType(CoordinatorShell)));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await shot(t, 'invite_sheet');
  });

  testWidgets('security sheet', (t) async {
    await pumpScreen(t, const CoordinatorShell(),
        overrides: [coord(secureState(nodes: liveNodes))]);
    showSecuritySheet(t.element(find.byType(CoordinatorShell)));
    await t.pumpAndSettle();
    await shot(t, 'security_sheet');
  });

  testWidgets('worker camera', (t) async {
    await pumpScreen(t, const WorkerScreen(), overrides: [
      previewBuilderProvider.overrideWithValue(() => Container(
          color: const Color(0xFF8A8478),
          alignment: Alignment.center,
          child: const Icon(Icons.coffee, color: Colors.white54, size: 28))),
      workerProvider.overrideWith(() => FakeWorker(const WorkerState(
          status: WorkerStatus.working,
          chunksDone: 52,
          lastTaskMs: 61,
          coordinatorName: 'Pixel 8',
          consent: Consent(camera: true, mic: false, compute: true),
          sharing: Sharing.camera,
          fps: 8,
          battery: 76,
          score: 41.2,
          cores: 8)))
    ]);
    expect(t.takeException(), isNull);
    await shot(t, 'worker_camera');
  });

  testWidgets('join manual', (t) async {
    await pumpScreen(t, const JoinScreen(), overrides: [
      joinProvider.overrideWith(() => FakeJoin(const JoinState(
          camera: CameraPerm.granted, searching: false, timedOut: true)))
    ]);
    showManualSheet(t.element(find.byType(JoinScreen)), const [], (_) {});
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await shot(t, 'join_manual');
  });

  testWidgets('bench dataset', (t) async {
    final im = (await t.runAsync(fakeFrame))!;
    await pumpScreen(t, const CoordinatorShell(initialTab: 2), overrides: [
      coord(coordState(nodes: [camNode('b', 'Galaxy A52'), ...liveNodes.take(2)])),
      benchOv(BenchViewState(dataset: fakeDataset, thumbs: List.filled(9, im)))
    ]);
    await shot(t, 'bench_dataset');
  });

  testWidgets('bench scaling', (t) async {
    final runs = [fakeRun('r3', 3, 41.0), fakeRun('r2', 2, 28.5), fakeRun('r1', 1, 15.2)];
    await pumpScreen(t, const CoordinatorShell(initialTab: 2), overrides: [
      coord(coordState(nodes: liveNodes)),
      benchOv(BenchViewState(dataset: fakeDataset, last: runs.first, history: runs))
    ]);
    await t.drag(find.byType(ListView).first, const Offset(0, -2400));
    await t.pump(const Duration(milliseconds: 300));
    await shot(t, 'bench_scaling');
  });

  testWidgets('settings security', (t) async {
    await pumpScreen(t, const CoordinatorShell(initialTab: 3), overrides: [
      coord(coordState(nodes: liveNodes).copyWith(encryption: false, secure: true))
    ]);
    await shot(t, 'settings_security');
  });
}
