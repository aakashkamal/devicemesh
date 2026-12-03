import 'package:mesh_core/mesh_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late MeshCoordinator coord;
  late Uri uri;
  final workers = <MeshWorker>[];

  Future<MeshWorker> join(String id, {Duration? delay}) async {
    final w = makeWorker(id, delay: delay ?? const Duration(milliseconds: 5));
    workers.add(w);
    await w.connect(uri);
    return w;
  }

  setUp(() async {
    coord = MeshCoordinator('coord', 'mesh', fastConfig);
    uri = Uri.parse('ws://127.0.0.1:${await coord.start()}');
  });

  tearDown(() async {
    for (final w in workers) {
      w.simulateCrash();
    }
    workers.clear();
    await coord.stop();
  });

  test('job restricted to 2 of 3 workers gives the third nothing', () async {
    await join('a');
    await join('b');
    await join('c');
    await waitFor(() => aliveCount(coord) == 3);
    final r = await coord.submitJob('sim', inputs(60), allowedNodes: {'a', 'b'});
    expect(r.lost, 0);
    expect(r.perNodeCounts['c'] ?? 0, 0);
    expect((r.perNodeCounts['a'] ?? 0) + (r.perNodeCounts['b'] ?? 0), 60);
  });

  test('restricted node killed mid-job: no loss, chunks stay on allowed', () async {
    await join('a', delay: const Duration(milliseconds: 20));
    final b = await join('b', delay: const Duration(milliseconds: 20));
    await join('c');
    await waitFor(() => aliveCount(coord) == 3);
    final f = coord.submitJob('sim', inputs(60), allowedNodes: {'a', 'b'});
    await Future<void>.delayed(const Duration(milliseconds: 150));
    b.simulateCrash();
    final r = await f.timeout(const Duration(seconds: 20));
    expect(r.lost, 0);
    expect(r.perNodeCounts['c'] ?? 0, 0);
  });

  test('only allowed node dies and never returns: cancelJob ends the run', () async {
    final a = await join('a', delay: const Duration(milliseconds: 30));
    await join('b');
    await waitFor(() => aliveCount(coord) == 2);
    final f = coord.submitJob('sim', inputs(40), allowedNodes: {'a'});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    a.simulateCrash();
    await waitFor(() => aliveCount(coord) == 1);
    expect(coord.activeJobIds, hasLength(1));
    expect(coord.cancelJob(coord.activeJobIds.single), isTrue);
    final r = await f.timeout(const Duration(seconds: 2));
    expect(r.completed, lessThan(40));
    expect(r.lost, 40 - r.completed);
    expect(r.perNodeCounts['b'] ?? 0, 0);
    expect(coord.activeJobIds, isEmpty);
    expect(coord.cancelJob('nope'), isFalse);
    // The mesh still runs new work afterwards.
    final r2 = await coord.submitJob('sim', inputs(10));
    expect(r2.lost, 0);
  });
}
