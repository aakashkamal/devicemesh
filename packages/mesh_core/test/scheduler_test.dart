import 'package:mesh_core/mesh_core.dart';
import 'package:test/test.dart';

NodeRecord node(String id,
    {double bench = 10,
    int battery = 100,
    bool charging = true,
    Consent consent = const Consent(),
    NodeStatus status = NodeStatus.alive,
    double rtt = 1}) {
  final n = NodeRecord(
    id: id,
    caps: Capabilities(
        benchScore: bench,
        batteryPct: battery,
        charging: charging,
        models: const ['sim']),
    consent: consent,
    lastSeen: DateTime(2026),
    status: status,
  )..rttMs = rtt;
  return n;
}

Chunk chunk([String kind = 'sim', Set<String> requires = const {'compute'}]) =>
    Chunk(id: 'c', jobId: 'j', index: 0, kind: kind, requires: requires);

void main() {
  const s = Scheduler(MeshConfig());

  test('picks the faster node', () {
    final a = node('a', bench: 5), b = node('b', bench: 20);
    expect(s.pick(chunk(), [a, b])!.id, 'b');
  });

  test('penalises low battery', () {
    final a = node('a', bench: 10, battery: 30, charging: false);
    final b = node('b', bench: 5);
    expect(s.pick(chunk(), [a, b])!.id, 'b');
    final full = s.scoreFor(node('x'));
    expect(s.scoreFor(node('c', battery: 10, charging: false)),
        closeTo(full * 0.05, 1e-9));
    expect(s.scoreFor(node('d', battery: 50, charging: false)),
        closeTo(full * 0.5, 1e-9));
  });

  test('measured compute time beats the CPU benchmark', () {
    // 'a' benchmarks higher but is measured slower at this kind.
    final a = node('a', bench: 150)..computeMs['sim'] = 270;
    final b = node('b', bench: 70)..computeMs['sim'] = 100;
    expect(s.pick(chunk(), [a, b])!.id, 'b');
  });

  test('the coordinator\'s own node does not win just for having no RTT', () {
    final local = node('local', rtt: 0)
      ..isLocal = true
      ..computeMs['sim'] = 300;
    final remote = node('remote', rtt: 60)..computeMs['sim'] = 100;
    expect(s.pick(chunk(), [local, remote])!.id, 'remote');
    // A loaded remote loses to an idle local of similar speed.
    final busy = node('busy', rtt: 60)
      ..computeMs['sim'] = 100
      ..inflight.add('x');
    final idle = node('idle', rtt: 0)
      ..isLocal = true
      ..computeMs['sim'] = 120;
    expect(s.pick(chunk(), [busy, idle])!.id, 'idle');
  });

  test('an unmeasured node is tried at the speed of the fastest known one', () {
    final known = node('known', rtt: 5)..computeMs['sim'] = 100;
    final fresh = node('fresh', rtt: 5, bench: 1); // tiny bench, no samples
    final plan = s.plan([
      for (var i = 0; i < 2; i++) Chunk(id: 'c$i', jobId: 'j', index: i, kind: 'sim')
    ], [known, fresh]);
    expect(plan.map((p) => p.node.id).toSet(), {'known', 'fresh'});
  });

  test('respects consent', () {
    final a = node('a', consent: const Consent(compute: false));
    final b = node('b', bench: 1);
    expect(s.pick(chunk(), [a, b])!.id, 'b');
    expect(s.pick(chunk(), [a]), isNull);
    expect(s.pick(chunk('sim', {'compute', 'camera'}), [b]), isNull);
  });

  test('respects maxInflight and plan spreads load', () {
    final a = node('a')..inflight.addAll({'x', 'y'});
    expect(s.pick(chunk(), [a]), isNull);
    final b = node('b'), c = node('c');
    final chunks = [
      for (var i = 0; i < 6; i++)
        Chunk(id: 'c$i', jobId: 'j', index: i, kind: 'sim')
    ];
    final plan = s.plan(chunks, [b, c]);
    expect(plan.length, 4);
    expect(plan.where((p) => p.node.id == 'b').length, 2);
  });

  test('clock offset comes from the lowest-RTT sample', () {
    final n = node('n');
    expect(n.clockOffsetMs, isNull);
    n.addClockSample(200, 480); // queued sample: offset error up to rtt/2
    n.addClockSample(10, 400);
    n.addClockSample(150, 330);
    expect(n.clockOffsetMs, 400);
  });

  test('skips dead/left nodes and unsupported kinds', () {
    final a = node('a', status: NodeStatus.dead);
    final b = node('b', status: NodeStatus.left);
    expect(s.pick(chunk(), [a, b]), isNull);
    expect(s.pick(chunk('detect'), [node('c')]), isNull);
  });
}
