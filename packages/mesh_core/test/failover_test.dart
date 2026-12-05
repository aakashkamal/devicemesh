import 'dart:async';

import 'package:mesh_core/mesh_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('coordinator killed: lowest id promotes, others rejoin, new job completes',
      () async {
    final config = cfg(failover: true);
    final r = await bootSecure(config: config);
    final coord = r.$1;
    final invite = r.$2;
    final workers = <MeshWorker>[];
    final promoted = Completer<MeshCoordinator>();
    for (final id in ['w3', 'w1', 'w2']) {
      final w = MeshWorker(id, config, capsProvider: () async => simCaps(model: 'phone-$id'));
      w.registerHandler('sim', (t) async => TaskOutput({'by': id}));
      w.events.listen((e) {
        if (e.type == WorkerEventType.promotedToCoordinator) {
          expect(id, 'w1');
          promoted.complete(e.coordinator);
        }
      });
      workers.add(w);
      await w.connectInvite(invite);
    }
    await waitFor(() => aliveCount(coord) == 3);
    await waitFor(() => workers.every((w) => w.members.length == 3));
    await coord.stop();
    final nc = await promoted.future.timeout(const Duration(seconds: 6));
    expect(nc.epoch, 1);
    await waitFor(
        () => nc.nodes.where((n) => !n.isLocal && n.status == NodeStatus.alive).length == 2,
        timeout: const Duration(seconds: 6));
    // Workers that followed the takeover name the new coordinator (Rejoin
    // and the worker header use the invite).
    for (final w in workers.where((w) => w.nodeId != 'w1')) {
      await waitFor(() => w.invite?.name == 'phone-w1');
    }
    final rep = await nc.submitJob('sim', inputs(60));
    expect(rep.lost, 0);
    expect(rep.completed, 60);
    for (final w in workers) {
      w.simulateCrash();
    }
    await nc.stop();
  });
}
