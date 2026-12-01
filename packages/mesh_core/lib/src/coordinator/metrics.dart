import '../security/crypto.dart';
import 'live_stream.dart';

/// Per-node pairing timeline.
class NodeTimeline {
  /// Times are ms since epoch; null until they happened.
  int? helloReceivedAt, pairedAt, firstChunkAt;
}

/// One node-death failover.
class FailoverRecord {
  /// Creates a record.
  FailoverRecord(this.nodeId, this.lastSeen, this.deadDetectedAt);

  /// Dead node.
  final String nodeId;

  /// Last time it was heard (ms).
  final int lastSeen;

  /// When it was declared dead (ms).
  final int deadDetectedAt;

  /// Chunks requeued from it.
  final Set<String> requeued = {};

  /// First requeued chunk completed (ms), if any.
  int? recoveredAt;

  /// deadDetectedAt - lastSeen.
  int get killDetectedMs => deadDetectedAt - lastSeen;

  /// First requeued chunk done - deadDetectedAt, or null.
  int? get recoveryMs => recoveredAt == null ? null : recoveredAt! - deadDetectedAt;
}

/// Collects measurements on the coordinator and renders them as CSV.
class MeshMetrics {
  /// Creates metrics reading crypto totals from [stats].
  MeshMetrics(this.stats);

  /// Security counters (crypto time/bytes).
  final SecurityStats stats;

  /// Pairing timelines by node id.
  final Map<String, NodeTimeline> timelines = {};

  /// Node-death failovers.
  final List<FailoverRecord> failovers = [];

  /// Chunks completed per node.
  final Map<String, int> chunkCounts = {};

  final _chunkRows = <List<Object?>>[];
  final _battery = <List<Object?>>[];
  final _streams = <List<Object?>>[];

  /// Timeline of [id] (created on demand).
  NodeTimeline timeline(String id) => timelines.putIfAbsent(id, NodeTimeline.new);

  /// A chunk finished.
  void recordChunk(String chunkId, String nodeId, int assignedAt, int doneAt,
      int computeMs, bool live) {
    chunkCounts[nodeId] = (chunkCounts[nodeId] ?? 0) + 1;
    final t = timeline(nodeId);
    t.firstChunkAt ??= doneAt;
    _chunkRows.add([chunkId, nodeId, live ? 'live' : 'batch', assignedAt, doneAt,
        doneAt - assignedAt, computeMs]);
    for (final f in failovers) {
      if (f.recoveredAt == null && f.requeued.contains(chunkId)) {
        f.recoveredAt = doneAt;
      }
    }
  }

  /// A CAPS update arrived.
  void recordBattery(int ts, String nodeId, int pct, bool charging) =>
      _battery.add([ts, nodeId, pct, charging]);

  /// A stream ended.
  void recordStream(LiveStream s, String reason) {
    final st = s.stats;
    _streams.add([s.streamId, s.sensorNodeId, s.sensor, s.processKind,
        st.framesIn, st.framesOut, st.dropped, st.droppedOnDeath,
        st.p50Ms, st.p95Ms, reason]);
  }

  /// Samples recorded so far (battery).
  int get batterySamples => _battery.length;

  String _section(String name, List<String> head, Iterable<List<Object?>> rows) =>
      '# $name\n${head.join(',')}\n${rows.map((r) => r.map((c) => c ?? '').join(',')).join('\n')}${rows.isEmpty ? '' : '\n'}';

  /// CSV with sections chunks, nodes, failovers, battery, crypto, streams.
  String toCsv() {
    final b = StringBuffer();
    b.writeln(_section('chunks',
        ['chunkId', 'nodeId', 'kind', 'assignedAt', 'completedAt', 'latencyMs', 'computeMs'],
        _chunkRows));
    b.writeln(_section('nodes',
        ['nodeId', 'helloReceivedAt', 'pairedAt', 'firstChunkAt', 'pairMs', 'chunks'],
        [
          for (final e in timelines.entries)
            [
              e.key,
              e.value.helloReceivedAt,
              e.value.pairedAt,
              e.value.firstChunkAt,
              if (e.value.helloReceivedAt != null && e.value.pairedAt != null)
                e.value.pairedAt! - e.value.helloReceivedAt!
              else
                null,
              chunkCounts[e.key] ?? 0,
            ]
        ]));
    b.writeln(_section('failovers',
        ['nodeId', 'lastSeen', 'deadDetectedAt', 'killDetectedMs', 'requeued', 'recoveryMs'],
        [
          for (final f in failovers)
            [f.nodeId, f.lastSeen, f.deadDetectedAt, f.killDetectedMs,
              f.requeued.length, f.recoveryMs]
        ]));
    b.writeln(_section('battery', ['ts', 'nodeId', 'batteryPct', 'charging'], _battery));
    b.writeln(_section('crypto', ['metric', 'value'],
        [for (final e in stats.toMap().entries) [e.key, e.value]]));
    b.write(_section('streams',
        ['streamId', 'node', 'sensor', 'kind', 'framesIn', 'framesOut', 'dropped',
          'droppedOnDeath', 'p50Ms', 'p95Ms', 'reason'],
        _streams));
    return b.toString();
  }
}
