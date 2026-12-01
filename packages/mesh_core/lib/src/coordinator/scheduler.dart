import 'dart:typed_data';

import '../config.dart';
import 'registry.dart';

/// A unit of work.
class Chunk {
  /// Creates a chunk.
  Chunk({
    required this.id,
    required this.jobId,
    required this.index,
    required this.kind,
    this.params = const {},
    this.data,
    this.requires = const {'compute'},
    this.attempts = 0,
    this.streamId,
    this.sensorTs,
    this.receivedAtMs,
    this.allowedNodes,
  });

  /// Unique chunk id.
  final String id;

  /// Owning job.
  final String jobId;

  /// Position within the job.
  final int index;

  /// Task kind (matched against node models; 'sim' always matches).
  final String kind;

  /// Task parameters.
  final Map<String, dynamic> params;

  /// Optional input bytes.
  final Uint8List? data;

  /// Consent requirements, e.g. {'compute'} or {'compute','camera'}.
  final Set<String> requires;

  /// Live-stream id, or null for batch chunks.
  final String? streamId;

  /// Sensor timestamp (ms) for live chunks.
  final int? sensorTs;

  /// Coordinator receive time (ms) for live chunks.
  final int? receivedAtMs;

  /// When non-null only these node ids may run the chunk.
  final Set<String>? allowedNodes;

  /// True for live-stream chunks.
  bool get isLive => streamId != null;

  /// Number of times this chunk has been requeued.
  int attempts;
}

/// A chunk-to-node decision.
class Assignment {
  /// Creates an assignment.
  const Assignment(this.chunk, this.node);

  /// The chunk.
  final Chunk chunk;

  /// The chosen node.
  final NodeRecord node;
}

/// Pure scheduling policy.
class Scheduler {
  /// Creates a scheduler using [config].maxInflightPerNode.
  const Scheduler(this.config);

  /// Configuration.
  final MeshConfig config;

  /// score = bench x battery / (inflight+1) / max(rtt, 1).
  double scoreFor(NodeRecord n, {int extraInflight = 0}) {
    final c = n.caps;
    final double battery;
    if (c.charging) {
      battery = 1.0;
    } else if (c.batteryPct < 15) {
      battery = 0.05;
    } else {
      battery = (c.batteryPct / 100).clamp(0.2, 1.0);
    }
    final inflight = n.inflight.length + extraInflight;
    return c.benchScore * battery / (inflight + 1) / (n.rttMs < 1 ? 1 : n.rttMs);
  }

  /// Whether [n] may take [c] right now.
  bool isEligible(NodeRecord n, Chunk c, {int extraInflight = 0}) {
    if (n.status != NodeStatus.alive) return false;
    final allow = c.allowedNodes;
    if (allow != null && !allow.contains(n.id)) return false;
    if (n.inflight.length + extraInflight >=
        (n.maxInflight ?? config.maxInflightPerNode)) {
      return false;
    }
    if (!c.requires.every(n.consent.allows)) return false;
    return c.kind == 'sim' || n.caps.models.contains(c.kind);
  }

  /// Best eligible node for [c], or null.
  NodeRecord? pick(Chunk c, Iterable<NodeRecord> nodes,
      {Map<String, int> extra = const {}}) {
    NodeRecord? best;
    var bestScore = -1.0;
    for (final n in nodes) {
      final e = extra[n.id] ?? 0;
      if (!isEligible(n, c, extraInflight: e)) continue;
      final s = scoreFor(n, extraInflight: e);
      if (s > bestScore || (s == bestScore && n.id.compareTo(best!.id) < 0)) {
        best = n;
        bestScore = s;
      }
    }
    return best;
  }

  /// Assigns as many [pending] chunks (in order) as capacity allows.
  List<Assignment> plan(Iterable<Chunk> pending, Iterable<NodeRecord> nodes) {
    final extra = <String, int>{};
    final out = <Assignment>[];
    for (final c in pending) {
      final n = pick(c, nodes, extra: extra);
      if (n == null) continue;
      extra[n.id] = (extra[n.id] ?? 0) + 1;
      out.add(Assignment(c, n));
    }
    return out;
  }
}
