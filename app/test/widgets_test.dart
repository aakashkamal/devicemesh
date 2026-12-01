import 'package:devicemesh/services/bench_controller.dart';
import 'package:devicemesh/screens/coordinator_shell.dart';
import 'package:devicemesh/services/coordinator_controller.dart';
import 'package:devicemesh/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  testWidgets('MeshToggle toggles and calls back', (t) async {
    var v = false;
    await t.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (c, set) => Center(
            child: MeshToggle(value: v, onChanged: (x) => set(() => v = x))),
      ),
    ));
    await t.tap(find.byType(MeshToggle));
    await t.pumpAndSettle();
    expect(v, isTrue);
    await t.tap(find.byType(MeshToggle));
    await t.pumpAndSettle();
    expect(v, isFalse);
  });

  for (final n in [0, 1, 3, 6]) {
    testWidgets('TopologyView lays out $n nodes', (t) async {
      final nodes = [for (var i = 0; i < n; i++) nv('n$i', 'Phone number $i')];
      await pumpScreen(
        t,
        Material(
            child: Center(
                child: SizedBox(
                    width: 320,
                    height: 330,
                    child: TopologyView(nodes: nodes)))),
        size: const Size(360, 780),
      );
      expect(t.takeException(), isNull);
      expect(find.byType(TopologyView), findsOneWidget);
    });
  }

  testWidgets('Bench shows lost = 0', (t) async {
    await pumpScreen(t, const CoordinatorShell(initialTab: 2), overrides: [
      coordinatorProvider.overrideWith(
          () => FakeCoordinator(coordState(nodes: liveNodes.take(2).toList()))),
      benchOv(BenchViewState(
          dataset: fakeDataset, last: fakeRun('r1', 2, 28.5), history: [fakeRun('r1', 2, 28.5)]))
    ]);
    expect(find.text('0'), findsWidgets);
    expect(find.text('Nothing lost'), findsOneWidget);
  });
}
