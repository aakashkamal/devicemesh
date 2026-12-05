import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesh_core/mesh_core.dart' hide MeshMetrics;

import 'package:devicemesh/screens/join_screen.dart';
import 'package:devicemesh/services/bench_controller.dart';
import 'package:devicemesh/services/coordinator_controller.dart';
import 'package:devicemesh/services/device_profile.dart';
import 'package:devicemesh/services/models.dart';
import 'package:devicemesh/services/providers.dart';
import 'package:devicemesh/services/worker_controller.dart';
import 'package:devicemesh/theme/app_theme.dart';

class FakeProfile extends DeviceProfileController {
  FakeProfile(this.s);
  final DeviceProfileState s;
  @override
  DeviceProfileState build() => s;
  @override
  Future<void> init() async {}
  @override
  Future<void> rerunBenchmark() async {}
  @override
  Future<void> rename(String name) async {}
}

class FakeCoordinator extends CoordinatorController {
  FakeCoordinator(this.s);
  final CoordinatorState s;
  @override
  CoordinatorState build() => s;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> runBenchmark(int chunks) async {}
  @override
  Future<String?> exportCsv() async => null;
}

class FakeJoin extends JoinController {
  FakeJoin(this.s);
  final JoinState s;
  @override
  JoinState build() => s;
  @override
  Future<void> begin() async {}
  @override
  Future<void> requestCamera() async {}
  @override
  Future<void> end() async {}
}

class FakeWorker extends WorkerController {
  FakeWorker(this.s);
  final WorkerState s;
  @override
  WorkerState build() => s;
  @override
  Future<void> leave() async {}
}

Future<void> loadFonts() async {
  final lucide = FontLoader('Lucide');
  lucide.addFont(Future.value(
      ByteData.sublistView(File('assets/fonts/lucide.ttf').readAsBytesSync())));
  await lucide.load();
  for (final fam in ['Inter', 'InterTight']) {
    final l = FontLoader(fam);
    for (final w in [400, 500, 600, 800]) {
      final f = File('assets/fonts/$fam-$w.ttf');
      l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await l.load();
  }
}

const kNow = 10000;

NodeView nv(String id, String name,
        {int battery = 80,
        bool charging = false,
        double score = 12.4,
        NodeLive status = NodeLive.alive,
        int completed = 40,
        int changed = -100000,
        bool rejoined = false,
        Consent consent = const Consent(compute: true, camera: true)}) =>
    NodeView(
      id: id,
      name: name,
      caps: Capabilities(
          cpuCores: 8,
          benchScore: 41.2,
          batteryPct: battery,
          charging: charging,
          freeRamMb: 2048,
          deviceModel: name),
      consent: consent,
      status: status,
      rttMs: 24,
      completed: completed,
      score: score,
      changedAtMs: changed,
      rejoined: rejoined,
    );

final liveNodes = [
  nv('a', 'Pixel 7', score: 18.2, completed: 112, battery: 87, charging: true),
  nv('b', 'Galaxy A52', score: 9.4, completed: 64, battery: 54),
  nv('c', 'Moto G', score: 0, status: NodeLive.dead, completed: 31, battery: 22, changed: kNow - 200),
];

JobReport fakeReport({int total = 300, int lost = 0}) => JobReport(
      jobId: 'job1',
      total: total,
      completed: total - lost,
      requeued: 3,
      duplicates: 0,
      wallTimeMs: 2870,
      p50Ms: 42,
      p95Ms: 68,
      throughputPerSec: 104.5,
      perNodeCounts: const {'a': 160, 'b': 140},
      timings: const [],
      results: const [],
    );

CoordinatorState coordState({List<NodeView> nodes = const [], BenchState? bench}) =>
    CoordinatorState(
      phase: CoordPhase.running,
      port: 54012,
      ip: '192.168.1.23',
      meshId: 'a1b2c3d4',
      meshName: 'Pixel 8',
      nodes: nodes,
      metrics: nodes.isEmpty
          ? const MeshMetrics()
          : const MeshMetrics(throughput: 112, p50: 31, p95: 48),
      log: [
        LogLine(DateTime(2026, 12, 1, 20, 41, 12), 'Pixel 7 joined', LogKind.join),
        LogLine(DateTime(2026, 12, 1, 20, 43, 2),
            'Moto G went offline — 3 chunks moved', LogKind.dead),
      ],
      bench: bench ?? const BenchState(),
    );

final profileState = const DeviceProfileState(
    nodeId: 'n1', name: 'Pixel 8', cores: 8, benchScore: 41.2, benchmarking: false, ready: true);

Future<void> pumpScreen(
  WidgetTester tester,
  Widget screen, {
  Size size = const Size(412, 915),
  List<Override> overrides = const [],
  PacketBus? bus,
  bool fixedClock = true,
  double textScale = 1,
  DeviceProfileState? profile,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      deviceProfileProvider.overrideWith(() => FakeProfile(profile ?? profileState)),
      if (fixedClock) topologyClockProvider.overrideWithValue(kNow),
      if (bus != null) packetBusProvider.overrideWithValue(bus),
      viewfinderBuilderProvider.overrideWithValue((onCode) => Container(
          color: const Color(0xFF3A3A37),
          alignment: Alignment.center,
          child: const Icon(Icons.qr_code_2, color: Colors.white24, size: 96))),
      ...overrides,
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
            padding: const EdgeInsets.only(top: 28, bottom: 0)),
        child: child!,
      ),
      home: screen,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

PacketBus liveBus() {
  final b = PacketBus();
  b.add('a', PacketKind.assign, kNow - 230);
  b.add('b', PacketKind.assign, kNow - 90);
  b.add('a', PacketKind.complete, kNow - 300);
  b.add('b', PacketKind.complete, kNow - 400);
  b.add('c', PacketKind.requeue, kNow - 150, force: true);
  return b;
}

class FakeBench extends BenchController {
  FakeBench(this.s);
  final BenchViewState s;
  @override
  BenchViewState build() => s;
}

RunSummary fakeRun(String id, int nodes, double fps, {int lost = 0}) => RunSummary(
      runId: id,
      datasetId: fakeDataset.id,
      nodeIds: ['a', 'b', 'c'].take(nodes).toList(),
      nodeNames: const {'a': 'Pixel 7', 'b': 'Galaxy A52', 'c': 'Moto G'},
      crypto: true,
      wallMs: (300 * 1000 / fps).round(),
      fps: fps,
      p50: 120,
      p95: 210,
      lost: lost,
      requeued: 3,
      objects: 412,
      chunks: 300,
      perNode: const {'a': 160, 'b': 100, 'c': 40},
      batteryStart: const {'a': 87, 'b': 54, 'c': 22},
      batteryEnd: const {'a': 86, 'b': 53, 'c': 21},
      failovers: const [],
      at: 1000,
    );

final fakeDataset = DatasetInfo(
    count: 300,
    w: 640,
    h: 480,
    rotation: 90,
    capturedAt: DateTime(2026, 12, 1, 12, 3).millisecondsSinceEpoch,
    sourceNode: 'b',
    sourceName: 'Galaxy A52',
    dir: '/tmp');

Override benchOv(BenchViewState s) => benchProvider.overrideWith(() => FakeBench(s));
