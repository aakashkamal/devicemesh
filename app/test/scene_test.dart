import 'package:devicemesh/screens/coordinator_shell.dart';
import 'package:devicemesh/screens/scene_screen.dart';
import 'package:devicemesh/screens/sentry_widgets.dart';
import 'package:devicemesh/services/coordinator_controller.dart';
import 'package:devicemesh/services/live_controller.dart';
import 'package:devicemesh/services/models.dart';
import 'package:devicemesh/services/sentry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:devicemesh/ui/ui.dart';
import 'package:mesh_core/mesh_core.dart' hide MeshMetrics;

import 'harness.dart';
import 'new_golden_test.dart' show FakeVision, camNode, coord, fakeFrame, secureState, shot;

class FakeSound extends SoundController {
  FakeSound(this.s);
  final LiveState s;
  @override
  LiveState build() => s;
}

/// Records start/stop instead of opening a stream.
mixin _Calls on LiveController {
  final calls = <String>[];
  @override
  Future<void> start(String nodeId, {Map<String, dynamic> extra = const {}}) async {
    calls.add(['start $nodeId', ...extra.entries.map((e) => '${e.key}=${e.value}')].join(' '));
    state = LiveState(running: true, nodeId: nodeId);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    state = state.copyWith(running: false, stopReason: 'stopped');
  }
}

class RecVision extends VisionController with _Calls {}

class RecSound extends SoundController with _Calls {}

NodeView micOnly(String id, String name) => NodeView(
  id: id,
  name: name,
  caps: Capabilities(cpuCores: 8, benchScore: 30, hasCamera: true, hasMic: true, deviceModel: name),
  consent: const Consent(mic: true),
  status: NodeLive.alive,
);

/// Opens Mesh Scene the way a person does: the tile on the Mesh tab.
Future<void> openScene(WidgetTester t) async {
  // To the end of the list, so the tile sits above the floating dock.
  await t.drag(find.byType(Scrollable).first, const Offset(0, -2000));
  await t.pump(const Duration(milliseconds: 300));
  await t.tap(find.text('Mesh Scene'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 600));
  expect(find.byType(SceneScreen), findsOneWidget);
}

void main() {
  setUpAll(loadFonts);

  for (final (size, golden) in [(const Size(412, 915), true), (const Size(360, 740), false)]) {
    testWidgets('scene live ${size.width.round()}x${size.height.round()}', (t) async {
      final img = (await t.runAsync(fakeFrame))!;
      // Small phone with a larger system font, as on real phones.
      if (!golden) t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final at = DateTime(2026, 12, 5, 18, 42, 7);
      final nodes = [camNode('a', 'Galaxy M13'), camNode('b', 'Nord CE4 Lite')];
      SceneEntry e(int s, String src, String what, String sensor, String by) => SceneEntry(
        at.subtract(Duration(seconds: s)),
        '$what ($by)',
        LogKind.info,
        source: src,
        what: what,
        sensorName: sensor,
        computedName: by,
      );
      await pumpScreen(
        t,
        const CoordinatorShell(),
        size: size,
        overrides: [
          coord(
            secureState(nodes: nodes).copyWith(
              scene: [
                e(0, 'mic', 'Speech', 'Nord CE4 Lite', 'Galaxy M13'),
                e(2, 'camera', 'person appeared', 'Galaxy M13', 'Nord CE4 Lite'),
                e(5, 'camera', 'cup appeared', 'Galaxy M13', 'Galaxy M13'),
                e(9, 'mic', 'Music', 'Nord CE4 Lite', 'Nord CE4 Lite'),
                e(14, 'camera', 'laptop appeared', 'Galaxy M13', 'Nord CE4 Lite'),
              ],
            ),
          ),
          visionProvider.overrideWith(
            () => FakeVision(
              LiveState(
                running: true,
                nodeId: 'a',
                frame: img,
                computedBy: 'b',
                detections: const [
                  Detection('cup', 0.82, [0.28, 0.46, 0.55, 0.72]),
                  Detection('laptop', 0.64, [0.5, 0.62, 0.92, 0.85]),
                ],
                fpsIn: 7.8,
                fpsOut: 7.2,
                p95: 386,
                dropped: 2,
                share: const {'a': 31, 'b': 40},
              ),
            ),
          ),
          soundProvider.overrideWith(
            () => FakeSound(
              const LiveState(
                running: true,
                nodeId: 'b',
                computedBy: 'a',
                labels: [
                  SoundLabel('Speech', 0.71),
                  SoundLabel('Music', 0.18),
                  SoundLabel('Inside, small room', 0.09),
                ],
                fpsIn: 1,
                fpsOut: 1,
                p95: 212,
                share: {'a': 6, 'b': 4},
              ),
            ),
          ),
        ],
      );
      await openScene(t);
      expect(t.takeException(), isNull);
      expect(find.text('Stop scene'), findsOneWidget);
      expect(find.text('person appeared'), findsOneWidget);
      expect(find.text('Galaxy M13 camera → computed on Nord CE4 Lite'), findsWidgets);
      // Small phone: no golden; everything must fit (an overflow throws).
      if (golden) await shot(t, 'scene_live');
    });
  }

  testWidgets('scene empty says how to start', (t) async {
    await pumpScreen(t, const CoordinatorShell(), overrides: [coord(secureState())]);
    await openScene(t);
    expect(t.takeException(), isNull);
    expect(find.text('No phones yet'), findsOneWidget);
  });

  testWidgets('scene asks for camera sharing when no phone shares it', (t) async {
    await pumpScreen(
      t,
      const CoordinatorShell(),
      overrides: [
        coord(secureState(nodes: [micOnly('b', 'Nord CE4 Lite')])),
      ],
    );
    await openScene(t);
    expect(find.text('Turn on Camera sharing on a phone to start.'), findsOneWidget);
  });

  testWidgets('Start starts camera and mic on different phones; Stop stops both', (t) async {
    final v = RecVision(), s = RecSound();
    await pumpScreen(
      t,
      const CoordinatorShell(),
      overrides: [
        coord(secureState(nodes: [camNode('a', 'Galaxy M13'), camNode('b', 'Nord CE4 Lite')])),
        visionProvider.overrideWith(() => v),
        soundProvider.overrideWith(() => s),
      ],
    );
    await openScene(t);
    await t.tap(find.text('Front camera'));
    await t.pump();
    await t.tap(find.text('Start scene'));
    await t.pump();
    expect(v.calls, ['start a lens=front']);
    expect(s.calls, ['start b']);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Stop scene'));
    await t.pump();
    expect(v.calls.last, 'stop');
    expect(s.calls.last, 'stop');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Start scene'), findsOneWidget);
  });

  // ---- Sentry ----

  /// Runs implicit animations (expand, banner slide-in) to their end.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<List<Override>> liveScene(WidgetTester t, {List<SceneEntry> scene = const []}) async {
    final img = (await t.runAsync(fakeFrame))!;
    final nodes = [camNode('a', 'Galaxy Tab A8'), camNode('b', 'Galaxy M13')];
    return [
      coord(secureState(nodes: nodes).copyWith(scene: scene)),
      visionProvider.overrideWith(() => FakeVision(LiveState(
            running: true,
            nodeId: 'a',
            frame: img,
            computedBy: 'b',
            detections: const [Detection('person', 0.9, [0.2, 0.2, 0.8, 0.95])],
            fpsIn: 7.2,
            fpsOut: 7.0,
            p95: 231,
            share: const {'a': 30, 'b': 40},
          ))),
      soundProvider.overrideWith(() => FakeSound(const LiveState(
            running: true,
            nodeId: 'b',
            computedBy: 'b',
            labels: [SoundLabel('Speech', 0.81), SoundLabel('Inside, small room', 0.12)],
            fpsIn: 1,
            fpsOut: 1,
            p95: 140,
          ))),
    ];
  }

  testWidgets('Sentry: arming shows the rule and both halves, unlit', (t) async {
    final sem = t.ensureSemantics();
    await pumpScreen(t, const CoordinatorShell(), overrides: await liveScene(t));
    await openScene(t);
    expect(find.text('Sentry'), findsOneWidget);
    expect(find.text('Loud noise'), findsNothing);
    await t.tap(find.descendant(of: find.byType(SentryCard), matching: find.byType(MeshToggle)));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Loud noise'), findsOneWidget, reason: 'rule picker shown once armed');
    expect(find.bySemanticsLabel(RegExp('^Person not detected')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Voice not detected')), findsOneWidget);
    expect(t.takeException(), isNull);
    sem.dispose();
  });

  for (final (size, scale, golden) in [
    (const Size(412, 915), 1.0, true),
    (const Size(360, 740), 1.3, false),
  ]) {
    testWidgets('Sentry fires: person seen + speech heard (${size.width.round()}, x$scale)',
        (t) async {
      final sem = t.ensureSemantics();
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpScreen(t, const CoordinatorShell(), size: size, overrides: await liveScene(t));
      await openScene(t);
      final c = t.element(find.byType(SceneScreen));
      final container = ProviderScope.containerOf(c);
      final ctl = container.read(sentryProvider.notifier)
        ..clock = (() => DateTime(2026, 12, 6, 10, 42, 7))
        ..arm(true);
      await settle(t);
      ctl.onVision(['person'], 'Galaxy Tab A8', 'OnePlus Nord');
      await t.pump();
      expect(find.bySemanticsLabel(RegExp('^Person detected')), findsOneWidget);
      expect(find.byType(SentryBanner), findsNothing, reason: 'one half is not enough');
      ctl.onSound(['Speech'], 'Galaxy M13', 'Galaxy M13');
      await settle(t);
      expect(find.byType(SentryBanner), findsOneWidget);
      expect(find.text('Person + Speech'), findsWidgets);
      expect(container.read(sentryProvider).alerts.length, 1);
      final entry = container.read(coordinatorProvider).scene.first;
      expect(entry.source, 'sentry');
      expect(entry.sensorName, 'Galaxy Tab A8 camera + Galaxy M13 mic');
      expect(t.takeException(), isNull);
      if (golden) await shot(t, 'scene_sentry');
      // Tap to dismiss.
      await t.tap(find.byType(SentryBanner));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(find.byType(SentryBanner), findsNothing);
      ctl.arm(false);
      await t.pump(const Duration(milliseconds: 400));
      sem.dispose();
    });
  }

  testWidgets('a camera that went offline shows "Not running", not the next phone', (t) async {
    final nodes = [camNode('a', 'Galaxy Tab A8'), camNode('b', 'Galaxy M13')];
    await pumpScreen(t, const CoordinatorShell(), overrides: [
      coord(secureState(nodes: nodes)),
      visionProvider.overrideWith(() => FakeVision(const LiveState(nodeId: 'b', stopReason: 'node_dead'))),
      soundProvider.overrideWith(() => FakeSound(const LiveState(running: true, nodeId: 'a', computedBy: 'a'))),
    ]);
    await openScene(t);
    expect(find.text('Not running'), findsOneWidget);
    expect(find.text('That phone went offline'), findsOneWidget);
  });

  testWidgets('a camera with no phone to move to waits, and says it resumes by itself', (t) async {
    final nodes = [camNode('a', 'Galaxy Tab A8'), camNode('b', 'Galaxy M13')];
    await pumpScreen(t, const CoordinatorShell(), overrides: [
      coord(secureState(nodes: nodes)),
      visionProvider.overrideWith(
          () => FakeVision(const LiveState(nodeId: 'b', stopReason: 'node_dead', waiting: true))),
      soundProvider.overrideWith(() => FakeSound(const LiveState(running: true, nodeId: 'a', computedBy: 'a'))),
    ]);
    await openScene(t);
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.textContaining('resumes by itself'), findsOneWidget);
    expect(find.text('Stop scene'), findsOneWidget, reason: 'the scene is still on');
    expect(t.takeException(), isNull);
  });

  testWidgets('a scene whose only phone dropped out still shows it is waiting', (t) async {
    // The camera and mic phone went offline: no other phone is in the mesh.
    await pumpScreen(t, const CoordinatorShell(), overrides: [
      coord(secureState(nodes: [])),
      visionProvider.overrideWith(
          () => FakeVision(const LiveState(nodeId: 'a', stopReason: 'node_dead', waiting: true))),
      soundProvider.overrideWith(
          () => FakeSound(const LiveState(nodeId: 'a', stopReason: 'node_dead', waiting: true))),
    ]);
    await openScene(t);
    expect(find.text('No phones yet'), findsNothing);
    expect(find.text('Waiting'), findsNWidgets(2));
    expect(find.textContaining('resumes by itself'), findsNWidgets(2));
    expect(find.text('Stop scene'), findsOneWidget, reason: 'the scene is still on');
    expect(t.takeException(), isNull);
  });
}
