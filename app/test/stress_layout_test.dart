// Layout stress sweep: every screen and sheet with the longest names the app
// allows (24 characters), on a small phone and with large text. Any overflow
// or layout exception fails the test, naming the screen and configuration.
import 'package:devicemesh/screens/coordinator_shell.dart';
import 'package:devicemesh/screens/join_screen.dart';
import 'package:devicemesh/screens/join_sheets.dart';
import 'package:devicemesh/screens/role_screen.dart';
import 'package:devicemesh/screens/sheets.dart';
import 'package:devicemesh/screens/vision_screen.dart' show LiveFrame, NodeTag;
import 'package:devicemesh/screens/worker_screen.dart';
import 'package:devicemesh/services/bench_controller.dart';
import 'package:devicemesh/services/device_profile.dart';
import 'package:devicemesh/services/live_controller.dart';
import 'package:devicemesh/services/models.dart';
import 'package:devicemesh/services/sentry.dart';
import 'package:devicemesh/services/worker_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesh_core/mesh_core.dart' hide MeshMetrics;

import 'harness.dart';
import 'new_golden_test.dart' show FakeVision, camNode, coord, fakeFrame, secureState;
import 'scene_test.dart' show FakeSound, openScene;

// 24 characters: the rename sheet's limit.
const l1 = 'Samsung Galaxy Tab S9 FE';
const l2 = 'OnePlus Nord CE4 Lite 5G';
const l3 = 'Xiaomi Redmi Note 13 Pro';

class FakeSentry extends SentryController {
  FakeSentry(this.s);
  final SentryState s;
  @override
  SentryState build() => s;
}

final longNodes = [
  camNode('a', l1),
  camNode('b', l2),
  nv('c', l3, status: NodeLive.dead, changed: kNow - 200),
];

const longProfile = DeviceProfileState(
    nodeId: 'n1', name: l2, cores: 8, benchScore: 126.4, benchmarking: false, ready: true);

CoordinatorState longCoord() => secureState(nodes: longNodes).copyWith(
      meshName: l2,
      log: [
        LogLine(DateTime(2026, 12, 5, 20, 41, 12), '$l1 joined', LogKind.join),
        LogLine(DateTime(2026, 12, 5, 20, 43, 2),
            '$l3 went offline — 3 chunks moved to $l1', LogKind.dead),
        LogLine(DateTime(2026, 12, 5, 20, 44, 2), '$l1 sharing stopped by owner', LogKind.info),
      ],
      scene: [
        SceneEntry(DateTime(2026, 12, 5, 20, 45), 'x', LogKind.info,
            source: 'move', what: 'Camera moved to $l1', sensorName: '$l2 stopped sharing'),
        SceneEntry(DateTime(2026, 12, 5, 20, 45, 2), 'x', LogKind.info,
            source: 'camera', what: 'person appeared', sensorName: l1, computedName: l2),
        SceneEntry(DateTime(2026, 12, 5, 20, 45, 3), 'x', LogKind.info,
            source: 'mic', what: 'Speech', sensorName: l2, computedName: l2),
        SceneEntry(DateTime(2026, 12, 5, 20, 45, 4), 'x', LogKind.job,
            source: 'sentry',
            what: 'Person + Child speech, kid speaking',
            sensorName: '$l1 camera + $l2 mic',
            computedName: 'computed on $l3 and $l2'),
      ],
      paired: const [PairedNode('a', l1, '9f3a21c4'), PairedNode('b', l2, '1c07be55')],
    );

const configs = [
  (Size(360, 640), 1.0),
  (Size(360, 640), 1.3),
  (Size(412, 915), 1.6),
];

void main() {
  setUpAll(loadFonts);

  for (final (size, scale) in configs) {
    final tag = '${size.width.toInt()}x${size.height.toInt()} @$scale';

    Future<void> pump(WidgetTester t, Widget w, List<Override> o) =>
        pumpScreen(t, w, size: size, textScale: scale, profile: longProfile, overrides: o);

    testWidgets('role $tag', (t) async {
      await pump(t, const RoleScreen(), []);
    });

    testWidgets('join nearby + code sheet $tag', (t) async {
      const target = MeshTarget(meshId: 'a', host: '192.168.100.123', port: 47800, name: l1);
      await pump(t, const JoinScreen(), [
        joinProvider.overrideWith(() => FakeJoin(const JoinState(
            camera: CameraPerm.granted,
            searching: false,
            meshes: [target, MeshTarget(meshId: 'b', host: '10.0.0.2', port: 1, name: l2)])))
      ]);
      showCodeSheet(t.element(find.byType(JoinScreen)), target, (_) {});
      await t.pumpAndSettle();
    });

    testWidgets('coordinator home + sheets $tag', (t) async {
      await pump(t, const CoordinatorShell(), [coord(longCoord())]);
      final ctx = t.element(find.byType(CoordinatorShell));
      for (final open in <void Function()>[
        () => showNodesSheet(ctx, longNodes),
        () => showNodeSheet(ctx, longNodes[0]),
        () => showNodeSheet(ctx, longNodes[2]),
        () => showSecuritySheet(ctx),
        () => showInviteSheet(ctx),
        () => showEventLogSheet(ctx),
        () => showEventLogSheet(ctx, scene: true),
      ]) {
        open();
        await t.pumpAndSettle();
        Navigator.of(t.element(find.byType(CoordinatorShell))).pop();
        await t.pumpAndSettle();
      }
    });

    testWidgets('vision live $tag', (t) async {
      final img = (await t.runAsync(fakeFrame))!;
      await pump(t, const CoordinatorShell(initialTab: 1), [
        coord(longCoord()),
        visionProvider.overrideWith(() => FakeVision(LiveState(
            running: true,
            nodeId: 'a',
            frame: img,
            computedBy: 'b',
            detections: const [Detection('cell phone', 0.82, [0.1, 0.1, 0.5, 0.5])],
            fpsIn: 7.8,
            fpsOut: 7.4,
            p95: 1420,
            dropped: 1234,
            share: const {'a': 38, 'b': 31, 'c': 4}))),
      ]);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await t.pump(const Duration(milliseconds: 300));
    });

    testWidgets('vision stopped with reason $tag', (t) async {
      await pump(t, const CoordinatorShell(initialTab: 1), [
        coord(longCoord()),
        visionProvider.overrideWith(() => FakeVision(const LiveState(
            nodeId: 'a', stopReason: 'error', error: 'Could not start. SocketException: x'))),
      ]);
    });

    testWidgets('bench done + kill hint $tag', (t) async {
      await pump(t, const CoordinatorShell(initialTab: 2), [
        coord(longCoord()),
        benchOv(BenchViewState(
            dataset: fakeDataset,
            killTest: true,
            captureError: 'Capture stopped after 71 of 300 frames: camera sharing was turned off. '
                'Kept the previous dataset.',
            last: fakeRun('r2', 3, 21.8),
            history: [fakeRun('r2', 3, 21.8), fakeRun('r1', 1, 12.7)])),
      ]);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -1200));
      await t.pump(const Duration(milliseconds: 300));
      await t.drag(find.byType(Scrollable).first, const Offset(0, -1200));
      await t.pump(const Duration(milliseconds: 300));
    });

    testWidgets('bench running $tag', (t) async {
      await pump(t, const CoordinatorShell(initialTab: 2), [
        coord(longCoord()),
        benchOv(BenchViewState(
            dataset: fakeDataset,
            running: true,
            total: 300,
            done: 214,
            perNode: const {'a': 128, 'b': 86})),
      ]);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -1200));
      await t.pump(const Duration(milliseconds: 300));
    });

    testWidgets('settings $tag', (t) async {
      await pump(t, const CoordinatorShell(initialTab: 3), [coord(longCoord())]);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -1500));
      await t.pump(const Duration(milliseconds: 300));
    });

    for (final st in [
      WorkerStatus.working,
      WorkerStatus.rejected,
      WorkerStatus.coordinatorLost,
      WorkerStatus.disconnected,
    ]) {
      testWidgets('worker ${st.name} $tag', (t) async {
        await pump(t, const WorkerScreen(), [
          previewBuilderProvider.overrideWithValue(() => const ColoredBox(color: Colors.grey)),
          workerProvider.overrideWith(() => FakeWorker(WorkerState(
              status: st,
              chunksDone: 12345,
              lastTaskMs: 1234,
              rttMs: 999,
              coordinatorName: l1,
              consent: const Consent(camera: true, mic: true, compute: true),
              sharing: Sharing.camera,
              fps: 8,
              battery: 100,
              charging: true,
              score: 126.4,
              cores: 8,
              message: 'This phone is offline: not taking over $l1')))
        ]);
      });
    }

    testWidgets('scene + sentry + banner $tag', (t) async {
      final img = (await t.runAsync(fakeFrame))!;
      final seen = SentryHit(DateTime(2026, 12, 5, 20, 45), 'person', l1, l2);
      final heard = SentryHit(DateTime(2026, 12, 5, 20, 45), 'Child speech, kid speaking', l2, l3);
      final alert = SentryAlert(DateTime(2026, 12, 5, 20, 45), seen, heard, snapshot: img);
      await pump(t, const CoordinatorShell(), [
        coord(longCoord()),
        visionProvider.overrideWith(() => FakeVision(LiveState(
            running: true, nodeId: 'a', frame: img, computedBy: 'b', fpsIn: 7, p95: 231))),
        soundProvider.overrideWith(() => FakeSound(const LiveState(
            running: true,
            nodeId: 'b',
            computedBy: 'c',
            labels: [
              SoundLabel('Child speech, kid speaking', 0.81),
              SoundLabel('Inside, small room', 0.12),
              SoundLabel('Narration, monologue', 0.05),
            ]))),
        sentryProvider.overrideWith(() => FakeSentry(SentryState(
            armed: true,
            preset: SentryPreset.noise,
            seen: seen,
            heard: heard,
            alerts: [alert],
            banner: alert))),
      ]);
      await openScene(t);
      for (var i = 0; i < 4; i++) {
        await t.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await t.pump(const Duration(milliseconds: 200));
      }
    });

    // A default device name is often one long word (an emulator's is
    // "sdk_gphone64_arm64"). It can't wrap at a space, and a tag past the
    // frame's edge is clipped without any layout error, so check the geometry.
    testWidgets('scene with one-word names stays inside its cards $tag', (t) async {
      const w1 = 'sdk_gphone64_arm64_abcde', w2 = 'sdk_gphone64_arm64_vwxyz';
      final img = (await t.runAsync(fakeFrame))!;
      await pump(t, const CoordinatorShell(), [
        coord(secureState(nodes: [camNode('a', w1), camNode('b', w2)])),
        visionProvider.overrideWith(() => FakeVision(
            LiveState(running: true, nodeId: 'a', frame: img, computedBy: 'a', fpsIn: 7))),
        soundProvider.overrideWith(() => FakeSound(const LiveState(
            running: true,
            nodeId: 'b',
            computedBy: 'b',
            labels: [SoundLabel('Silence', 0.8)]))),
      ]);
      await openScene(t);
      final frame = t.getRect(find.byType(LiveFrame));
      final nodeTag = t.getRect(find.byType(NodeTag));
      expect(frame.left <= nodeTag.left && nodeTag.right <= frame.right, isTrue,
          reason: 'name tag $nodeTag runs outside the camera frame $frame');
      // "Computed on" under the sound stays one line, so the card does not
      // change height each time the work moves to another phone.
      final by = t.renderObject<RenderParagraph>(find.text(w2).last);
      final fontSize = by.text.style!.fontSize!;
      expect(by.size.height, lessThan(fontSize * scale * 1.9),
          reason: '"$w2" wrapped onto more than one line');
    });

    testWidgets('sound screen $tag', (t) async {
      await pump(t, const CoordinatorShell(), [
        coord(longCoord()),
        soundProvider.overrideWith(() => FakeSound(const LiveState(
            running: true,
            nodeId: 'b',
            computedBy: 'c',
            labels: [
              SoundLabel('Child speech, kid speaking', 0.81),
              SoundLabel('Inside, small room', 0.12),
            ]))),
      ]);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Sound'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await t.pump(const Duration(milliseconds: 300));
    });
  }
}
