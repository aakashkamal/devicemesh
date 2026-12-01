import 'dart:async';

import 'package:mesh_core/mesh_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late MeshCoordinator coord;
  late PairingInvite invite;
  final workers = <MeshWorker>[];

  Future<MeshWorker> join(String id,
      {Consent consent = const Consent(),
      Duration delay = const Duration(milliseconds: 5)}) async {
    final w = MeshWorker(id, cfg(),
        capsProvider: () async => simCaps(), consent: consent);
    w.registerHandler('sim', (t) async {
      await Future<void>.delayed(delay);
      return TaskOutput({'by': id});
    });
    workers.add(w);
    await w.connectInvite(invite);
    return w;
  }

  setUp(() async {
    final r = await bootSecure();
    coord = r.$1;
    invite = r.$2;
  });

  tearDown(() async {
    for (final w in workers) {
      w.simulateCrash();
    }
    workers.clear();
    await coord.stop();
  });

  const camOnly = Consent(camera: true, compute: false);

  test('slow compute: bounded backlog, drops oldest, results flow', () async {
    final cam = await join('cam', consent: camOnly);
    final src = FakeCamera(30);
    cam.registerSensor('camera', src);
    await join('w1', delay: const Duration(milliseconds: 150));
    await waitFor(() => aliveCount(coord) == 2);
    final s = await coord.startSensorStream(
        sensorNodeId: 'cam', sensor: 'camera', processKind: 'sim');
    final got = <LiveResult>[];
    s.results.listen(got.add);
    var maxSeen = 0;
    final t = Timer.periodic(const Duration(milliseconds: 10), (_) {
      if (s.stats.pending > maxSeen) maxSeen = s.stats.pending;
    });
    await waitFor(() => got.length >= 5, timeout: const Duration(seconds: 8));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    t.cancel();
    final st = s.stats;
    expect(st.dropped, greaterThan(0));
    expect(maxSeen, lessThanOrEqualTo(2));
    expect(st.maxPendingObserved, lessThanOrEqualTo(2));
    expect(got.first.latencyMs, greaterThanOrEqualTo(0));
    expect(got.every((r) => r.nodeId == 'w1'), isTrue);
    await s.stop();
    expect(await s.closed, 'stopped');
    await waitFor(() => src.stopped);
  });

  test('consent denied up front; revoke stops stream with reason', () async {
    final cam = await join('cam', consent: camOnly);
    final src = FakeCamera(30);
    cam.registerSensor('camera', src);
    await join('w1');
    await join('nocam');
    await waitFor(() => aliveCount(coord) == 3);
    expect(
        () => coord.startSensorStream(
            sensorNodeId: 'nocam', sensor: 'camera', processKind: 'sim'),
        throwsA(isA<ConsentDenied>()));
    final s = await coord.startSensorStream(
        sensorNodeId: 'cam', sensor: 'camera', processKind: 'sim');
    final events = <MeshEvent>[];
    coord.events.listen(events.add);
    await s.results.first.timeout(const Duration(seconds: 3));
    cam.setConsent(const Consent(camera: false, compute: false));
    expect(await s.closed.timeout(const Duration(seconds: 3)), 'consent');
    await waitFor(() => src.stopped);
    await waitFor(() => events.any((e) => e is StreamStopped && e.reason == 'consent'));
  });

  test('worker refuses SENSOR_START when its own consent is off', () async {
    final cam = await join('cam', consent: camOnly);
    final src = FakeCamera(30);
    cam.registerSensor('camera', src);
    await waitFor(() => aliveCount(coord) == 1);
    // Local consent off, but the coordinator has not heard yet: send START raw.
    cam.setConsent(const Consent(camera: false, compute: false));
    coord.debugConnection('cam')!.sendMessage(
        MessageType.sensorStart, {'streamId': 'x', 'sensor': 'camera'});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(src.produced, 0);
  });

  test('compute node death mid-stream: stream continues on others', () async {
    final cam = await join('cam', consent: camOnly);
    cam.registerSensor('camera', FakeCamera(20));
    final w1 = await join('w1', delay: const Duration(milliseconds: 20));
    await join('w2', delay: const Duration(milliseconds: 20));
    await waitFor(() => aliveCount(coord) == 3);
    final s = await coord.startSensorStream(
        sensorNodeId: 'cam', sensor: 'camera', processKind: 'sim');
    final got = <LiveResult>[];
    s.results.listen(got.add);
    await waitFor(() => got.length >= 8);
    w1.simulateCrash();
    final before = got.length;
    await waitFor(() => got.length >= before + 10, timeout: const Duration(seconds: 6));
    expect(s.stopReason, isNull);
    expect(got.skip(before + 3).every((r) => r.nodeId == 'w2'), isTrue);
    await s.stop();
  });

  test('sensor node death stops stream', () async {
    final cam = await join('cam', consent: camOnly);
    cam.registerSensor('camera', FakeCamera(20));
    await join('w1');
    await waitFor(() => aliveCount(coord) == 2);
    final s = await coord.startSensorStream(
        sensorNodeId: 'cam', sensor: 'camera', processKind: 'sim');
    await s.results.first;
    cam.simulateCrash();
    expect(await s.closed.timeout(const Duration(seconds: 3)), 'node_dead');
  });

  test('local worker participates in a job and obeys consent', () async {
    await coord.stop();
    final r = await bootSecure(
        local: LocalWorkerConfig(capsProvider: () async => simCaps()));
    coord = r.$1;
    invite = r.$2;
    coord.registerLocalHandler('sim', (t) async => TaskOutput({'by': 'coord'}));
    await join('a');
    await waitFor(() => aliveCount(coord) == 2);
    expect(coord.localNode!.isLocal, isTrue);
    final rep = await coord.submitJob('sim', inputs(100));
    expect(rep.lost, 0);
    expect(rep.perNodeCounts['coord'] ?? 0, greaterThan(0));
    coord.setLocalConsent(const Consent(compute: false));
    final rep2 = await coord.submitJob('sim', inputs(40));
    expect(rep2.lost, 0);
    expect(rep2.perNodeCounts['coord'], isNull);
  });
}
