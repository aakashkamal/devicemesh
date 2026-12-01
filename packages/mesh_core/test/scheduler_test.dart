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
    expect(s.scoreFor(node('c', battery: 10, charging: false)),
        closeTo(10 * 0.05, 1e-9));
    expect(s.scoreFor(node('d', battery: 50, charging: false)),
        closeTo(5, 1e-9));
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

  test('skips dead/left nodes and unsupported kinds', () {
    final a = node('a', status: NodeStatus.dead);
    final b = node('b', status: NodeStatus.left);
    expect(s.pick(chunk(), [a, b]), isNull);
    expect(s.pick(chunk('detect'), [node('c')]), isNull);
  });
}
