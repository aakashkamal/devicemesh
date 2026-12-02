import 'dart:async';
import 'dart:io';

import 'package:mesh_core/mesh_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

class DenyAll implements PairingPolicy {
  @override
  bool allow(Envelope hello) => false;
}

void main() {
  late MeshCoordinator coord;
  late Uri uri;
  final workers = <MeshWorker>[];

  Future<void> boot({MeshConfig config = fastConfig, PairingPolicy? policy}) async {
    coord = MeshCoordinator('coord', 'mesh', config, policy: policy);
    final port = await coord.start();
    uri = Uri.parse('ws://127.0.0.1:$port');
  }

  Future<MeshWorker> join(String id,
      {Capabilities Function()? caps,
      Duration delay = const Duration(milliseconds: 5),
      Consent consent = const Consent()}) async {
    final w = makeWorker(id, caps: caps, delay: delay, consent: consent);
    workers.add(w);
    await w.connect(uri);
    return w;
  }

  tearDown(() async {
    for (final w in workers) {
      w.simulateCrash();
    }
    workers.clear();
    await coord.stop();
  });

  test('3 workers join with correct caps; caps update after re-send', () async {
    await boot();
    var bench = 7.0;
    await join('a', caps: () => simCaps(bench: bench));
    await join('b', caps: () => simCaps(bench: 20));
    await join('c', caps: () => simCaps(bench: 30, battery: 55));
    await waitFor(() => aliveCount(coord) == 3);
    final a = coord.nodes.firstWhere((n) => n.id == 'a');
    expect(a.caps.benchScore, 7.0);
    expect(a.caps.models, ['sim']);
    expect(coord.nodes.firstWhere((n) => n.id == 'c').caps.batteryPct, 55);
    bench = 9.5;
    await waitFor(() => a.caps.benchScore == 9.5);
  });

  test('120-chunk job across 3 workers returns ordered results, lost 0', () async {
    await boot();
    for (final id in ['a', 'b', 'c']) {
      await join(id);
    }
    await waitFor(() => aliveCount(coord) == 3);
    final r = await coord.submitJob('sim', inputs(120));
    expect(r.completed, 120);
    expect(r.lost, 0);
    expect([for (final x in r.results) x.index], List.generate(120, (i) => i));
    expect([for (final x in r.results) x.output['i']], List.generate(120, (i) => i));
    expect(r.perNodeCounts.length, 3);
    expect(r.toCsv().split('\n').length, 122);
  });

  test('crash mid-job: dead quickly, chunks requeued, lost 0', () async {
    await boot();
    final a = await join('a', delay: const Duration(milliseconds: 20));
    await join('b', delay: const Duration(milliseconds: 20));
    await join('c', delay: const Duration(milliseconds: 20));
    await waitFor(() => aliveCount(coord) == 3);
    final events = <MeshEvent>[];
    coord.events.listen(events.add);
    final job = coord.submitJob('sim', inputs(120));
    await waitFor(() => events.whereType<ChunkCompleted>().length >= 20);
    final killedAt = DateTime.now();
    a.simulateCrash();
    await waitFor(() => events.whereType<NodeDead>().isNotEmpty);
    expect(DateTime.now().difference(killedAt),
        lessThanOrEqualTo(fastConfig.heartbeatInterval * 4));
    final r = await job;
    expect(r.lost, 0);
    expect(r.completed, 120);
    expect(events.whereType<ChunkRequeued>(), isNotEmpty);
    expect(r.requeued, greaterThan(0));
  });

  test('hang is detected by heartbeat; resume rejoins', () async {
    await boot();
    final a = await join('a', delay: const Duration(milliseconds: 20));
    await join('b', delay: const Duration(milliseconds: 20));
    await waitFor(() => aliveCount(coord) == 2);
    final events = <MeshEvent>[];
    coord.events.listen(events.add);
    final job = coord.submitJob('sim', inputs(100));
    await waitFor(() => events.whereType<ChunkCompleted>().length >= 10);
    final hungAt = DateTime.now();
    a.simulateHang();
    await waitFor(() => events.whereType<NodeDead>().isNotEmpty);
    expect(DateTime.now().difference(hungAt),
        lessThanOrEqualTo(fastConfig.heartbeatInterval * 5));
    final dead = events.whereType<NodeDead>().first;
    expect(dead.nodeId, 'a');
    expect(dead.reason, 'heartbeat');
    final r = await job;
    expect(r.lost, 0);
    a.resume();
    await waitFor(() => aliveCount(coord) == 2);
    expect(coord.nodes.firstWhere((n) => n.id == 'a').status, NodeStatus.alive);
  });

  test('coordinator stall does not mark healthy workers dead', () async {
    await boot();
    await join('a');
    await join('b');
    await waitFor(() => aliveCount(coord) == 2);
    final dead = <NodeDead>[];
    coord.events.listen((e) {
      if (e is NodeDead) dead.add(e);
    });
    // Freeze this isolate (coordinator included) for twice the death
    // threshold, like a phone CPU spike. No socket can be read meanwhile.
    final stall = fastConfig.deadAfter * 2;
    final until = DateTime.now().add(stall);
    while (DateTime.now().isBefore(until)) {}
    // Give timers and queued heartbeats several rounds to run.
    await Future<void>.delayed(fastConfig.heartbeatInterval * 5);
    expect(dead, isEmpty);
    expect(aliveCount(coord), 2);
    expect(coord.stalledTotal, greaterThan(stall ~/ 2));
  });

  test('consent.compute=false gets no assignments', () async {
    await boot();
    await join('a', consent: const Consent(compute: false));
    await join('b');
    await waitFor(() => aliveCount(coord) == 2);
    final assigned = <String>[];
    coord.events.listen((e) {
      if (e is ChunkAssigned) assigned.add(e.nodeId);
    });
    final r = await coord.submitJob('sim', inputs(30));
    expect(r.lost, 0);
    expect(assigned.toSet(), {'b'});
    expect(r.perNodeCounts.containsKey('a'), isFalse);
  });

  test('toggling consent mid-job cancels and requeues', () async {
    await boot();
    final a = await join('a', delay: const Duration(milliseconds: 30));
    await join('b', delay: const Duration(milliseconds: 30));
    await waitFor(() => aliveCount(coord) == 2);
    final events = <MeshEvent>[];
    coord.events.listen(events.add);
    final job = coord.submitJob('sim', inputs(80));
    await waitFor(() => events.whereType<ChunkCompleted>().length >= 8);
    a.setConsent(const Consent(compute: false));
    await waitFor(() => events
        .whereType<ChunkRequeued>()
        .any((e) => e.reason == 'consent' && e.fromNodeId == 'a'));
    final idx = events.length;
    final r = await job;
    expect(r.lost, 0);
    expect(events.skip(idx).whereType<ChunkAssigned>().where((e) => e.nodeId == 'a'),
        isEmpty);
  });

  test('duplicate RESULT for the same chunk is ignored and counted', () async {
    await boot();
    final raw = await WebSocket.connect(uri.toString());
    final conn = PeerConnection(raw, const PlainCodec(), selfId: 'fake');
    conn.sendMessage(MessageType.hello,
        {'caps': simCaps().toJson(), 'consent': const Consent().toJson()});
    final assigns = <Envelope>[];
    final got = Completer<void>();
    conn.messages.listen((e) {
      if (e.type == MessageType.assign) {
        assigns.add(e);
        if (assigns.length == 2 && !got.isCompleted) got.complete();
      }
    });
    final job = coord.submitJob('sim', inputs(2));
    await got.future;
    void res(Envelope a) => conn.sendMessage(MessageType.result,
        {'chunkId': a.payload['chunkId'], 'output': {'v': 1}, 'computeMs': 1});
    res(assigns[0]);
    res(assigns[0]);
    res(assigns[1]);
    final r = await job.timeout(const Duration(seconds: 5));
    expect(r.completed, 2);
    expect(r.duplicates, 1);
    await conn.close();
  });

  test('policy deny rejects worker and does not register it', () async {
    await boot(policy: DenyAll());
    final w = makeWorker('x');
    workers.add(w);
    final rejected = w.events.firstWhere((e) => e.type == WorkerEventType.rejected);
    await w.connect(uri);
    await rejected.timeout(const Duration(seconds: 5));
    expect(coord.nodes, isEmpty);
  });

  test('chunk timeout requeues', () async {
    const cfg = MeshConfig(
      heartbeatInterval: Duration(milliseconds: 100),
      chunkTimeout: Duration(milliseconds: 300),
      reconnectBackoffMin: Duration(milliseconds: 50),
    );
    await boot(config: cfg);
    final w = MeshWorker('slow', cfg, capsProvider: () async => simCaps());
    var calls = 0;
    w.registerHandler('sim', (t) async {
      if (++calls == 1) await Future<void>.delayed(const Duration(seconds: 2));
      return TaskOutput({'i': t.params['i']});
    });
    workers.add(w);
    await w.connect(uri);
    await waitFor(() => aliveCount(coord) == 1);
    final r = await coord.submitJob('sim', inputs(1));
    expect(r.lost, 0);
    expect(r.requeued, greaterThanOrEqualTo(1));
    expect(r.timings.single.attempts, greaterThanOrEqualTo(2));
  });
}
