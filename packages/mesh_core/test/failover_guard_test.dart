import 'dart:async';

import 'package:mesh_core/mesh_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  test('silent link but coordinator still answers: worker reconnects, no takeover',
      () async {
    // The coordinator heartbeats far slower than the worker expects, so the
    // worker sees "silence" while the coordinator is perfectly alive.
    final slow = MeshConfig(
      heartbeatInterval: const Duration(seconds: 30),
      chunkTimeout: fastConfig.chunkTimeout,
      reconnectBackoffMin: fastConfig.reconnectBackoffMin,
      reconnectBackoffMax: fastConfig.reconnectBackoffMax,
      enableFailover: true,
    );
    final r = await bootSecure(config: slow);
    final coord = r.$1;
    final w = MeshWorker('w1', cfg(failover: true), capsProvider: () async => simCaps());
    var promoted = false, failoverStarted = false;
    w.events.listen((e) {
      if (e.type == WorkerEventType.promotedToCoordinator) promoted = true;
      if (e.type == WorkerEventType.failoverStarted) failoverStarted = true;
    });
    await w.connectInvite(r.$2);
    await waitFor(() => w.members.isNotEmpty);
    // Several dead-after windows (3 x 100 ms) pass without a heartbeat.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(promoted, isFalse);
    expect(failoverStarted, isFalse);
    await waitFor(() => w.isConnected);
    await w.leave();
    await coord.stop();
  });

  test('split coordinators agree on exactly one winner', () async {
    final r = await bootSecure();
    final coord = r.$1;
    final d = await MeshDescriptor.fetch(host: '127.0.0.1', port: coord.port!);
    expect(d.nodeId, 'coord');
    expect(d.epoch, 0);
    expect(d.online, 0);
    // Other side has phones: yield.
    expect(coord.shouldYieldTo(otherNodeId: 'zz', otherEpoch: 0, otherOnline: 1), isTrue);
    // Both empty: newer epoch wins, then lower id.
    expect(coord.shouldYieldTo(otherNodeId: 'zz', otherEpoch: 1, otherOnline: 0), isTrue);
    expect(coord.shouldYieldTo(otherNodeId: 'aa', otherEpoch: 0, otherOnline: 0), isTrue);
    expect(coord.shouldYieldTo(otherNodeId: 'zz', otherEpoch: 0, otherOnline: 0), isFalse);
    // Never to itself; never while it has phones of its own.
    expect(coord.shouldYieldTo(otherNodeId: 'coord', otherEpoch: 5, otherOnline: 3), isFalse);
    final w = makeWorker('w1', config: cfg());
    await w.connectInvite(r.$2);
    await waitFor(() => coord.onlineRemoteCount == 1);
    expect(coord.shouldYieldTo(otherNodeId: 'aa', otherEpoch: 9, otherOnline: 4), isFalse);
    await w.leave();
    await coord.stop();
  });

  test('cancelled task emits taskCancelled (worker UI does not stay "working")',
      () async {
    final r = await bootSecure();
    final coord = r.$1;
    final w = makeWorker('w1', config: cfg(), delay: const Duration(milliseconds: 400));
    final cancelled = Completer<void>();
    final started = Completer<void>();
    w.events.listen((e) {
      if (e.type == WorkerEventType.taskStarted && !started.isCompleted) started.complete();
      if (e.type == WorkerEventType.taskCancelled && !cancelled.isCompleted) {
        cancelled.complete();
      }
    });
    await w.connectInvite(r.$2);
    await waitFor(() => aliveCount(coord) == 1);
    unawaited(coord.submitJob('sim', inputs(4)).then((_) {}, onError: (_) {}));
    await started.future.timeout(const Duration(seconds: 3));
    w.setConsent(const Consent(compute: false)); // coordinator cancels in-flight work
    await cancelled.future.timeout(const Duration(seconds: 3));
    await w.leave();
    await coord.stop();
  });
}
