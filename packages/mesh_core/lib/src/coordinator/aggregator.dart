import 'dart:typed_data';

/// A chunk's result as received from a node.
class ChunkResult {
  /// Creates a result.
  const ChunkResult({
    required this.chunkId,
    required this.jobId,
    required this.index,
    required this.nodeId,
    this.output = const {},
    this.data,
    this.computeMs = 0,
  });

  /// Chunk id.
  final String chunkId;

  /// Job id.
  final String jobId;

  /// Chunk index within the job.
  final int index;

  /// Node that produced it.
  final String nodeId;

  /// Output map.
  final Map<String, dynamic> output;

  /// Optional output bytes.
  final Uint8List? data;

  /// Compute time on the node.
  final int computeMs;
}

/// Timing of one completed chunk.
class ChunkTiming {
  /// Creates a timing record.
  const ChunkTiming({
    required this.chunkId,
    required this.index,
    required this.nodeId,
    required this.assignedAt,
    required this.completedAt,
    required this.attempts,
  });

  /// Chunk id.
  final String chunkId;

  /// Chunk index.
  final int index;

  /// Node that delivered the accepted result.
  final String nodeId;

  /// Time of the (last) assignment.
  final DateTime assignedAt;

  /// Time the accepted result arrived.
  final DateTime completedAt;

  /// Number of assignments the chunk needed (1 = no retry).
  final int attempts;

  /// Assignment-to-result latency.
  int get latencyMs => completedAt.difference(assignedAt).inMilliseconds;
}

/// Summary of a finished job.
class JobReport {
  /// Creates a report.
  const JobReport({
    required this.jobId,
    required this.total,
    required this.completed,
    required this.requeued,
    required this.duplicates,
    required this.wallTimeMs,
    required this.p50Ms,
    required this.p95Ms,
    required this.throughputPerSec,
    required this.perNodeCounts,
    required this.timings,
    required this.results,
  });

  /// Job id.
  final String jobId;

  /// Chunk count.
  final int total;

  /// Chunks with a result.
  final int completed;

  /// Chunks never completed (must be 0).
  int get lost => total - completed;

  /// Number of requeue events.
  final int requeued;

  /// Ignored duplicate results.
  final int duplicates;

  /// Submit-to-complete time.
  final int wallTimeMs;

  /// Median chunk latency.
  final int p50Ms;

  /// 95th percentile chunk latency.
  final int p95Ms;

  /// Completed chunks per second.
  final double throughputPerSec;

  /// Accepted results per node id.
  final Map<String, int> perNodeCounts;

  /// Per-chunk timings in index order.
  final List<ChunkTiming> timings;

  /// Results in index order.
  final List<ChunkResult> results;

  /// CSV of [timings].
  String toCsv() {
    final b = StringBuffer(
        'chunk_id,index,node_id,assigned_at_ms,completed_at_ms,latency_ms,attempts\n');
    for (final t in timings) {
      b.writeln('${t.chunkId},${t.index},${t.nodeId},'
          '${t.assignedAt.millisecondsSinceEpoch},'
          '${t.completedAt.millisecondsSinceEpoch},${t.latencyMs},${t.attempts}');
    }
    return b.toString();
  }
}

/// Collects results of one job, idempotently.
class Aggregator {
  /// Creates an aggregator for [total] chunks.
  Aggregator({required this.jobId, required this.total, required this.startedAt});

  /// Job id.
  final String jobId;

  /// Chunk count.
  final int total;

  /// Submit time.
  final DateTime startedAt;

  final Map<String, ChunkResult> _results = {};
  final Map<String, ChunkTiming> _timings = {};
  int _requeued = 0;
  int _duplicates = 0;

  /// Results accepted so far.
  int get completed => _results.length;

  /// All chunks done.
  bool get isComplete => completed >= total;

  /// Whether [chunkId] already has a result.
  bool has(String chunkId) => _results.containsKey(chunkId);

  /// Duplicates seen so far.
  int get duplicates => _duplicates;

  /// Records a requeue.
  void noteRequeue() => _requeued++;

  /// Stores [r]; returns false (and counts a duplicate) if already present.
  bool addResult(
    ChunkResult r, {
    required DateTime assignedAt,
    required DateTime completedAt,
    required int attempts,
  }) {
    if (_results.containsKey(r.chunkId)) {
      _duplicates++;
      return false;
    }
    _results[r.chunkId] = r;
    _timings[r.chunkId] = ChunkTiming(
      chunkId: r.chunkId,
      index: r.index,
      nodeId: r.nodeId,
      assignedAt: assignedAt,
      completedAt: completedAt,
      attempts: attempts,
    );
    return true;
  }

  /// Builds the report as of [now].
  JobReport buildReport(DateTime now) {
    final timings = _timings.values.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final results = _results.values.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final lat = timings.map((t) => t.latencyMs).toList()..sort();
    int pct(double p) =>
        lat.isEmpty ? 0 : lat[((p * lat.length).ceil() - 1).clamp(0, lat.length - 1)];
    final wall = now.difference(startedAt).inMilliseconds;
    final counts = <String, int>{};
    for (final r in results) {
      counts[r.nodeId] = (counts[r.nodeId] ?? 0) + 1;
    }
    return JobReport(
      jobId: jobId,
      total: total,
      completed: completed,
      requeued: _requeued,
      duplicates: _duplicates,
      wallTimeMs: wall,
      p50Ms: pct(0.5),
      p95Ms: pct(0.95),
      throughputPerSec: wall <= 0 ? 0 : completed / (wall / 1000),
      perNodeCounts: counts,
      timings: timings,
      results: results,
    );
  }
}
