import '../model/capabilities.dart';

/// Lifecycle state of a node.
enum NodeStatus { joining, alive, dead, left }

/// Coordinator-side view of one node.
class NodeRecord {
  /// Creates a record.
  NodeRecord({
    required this.id,
    required this.caps,
    required this.consent,
    required this.lastSeen,
    this.status = NodeStatus.joining,
  }) : joinedAt = lastSeen;

  /// Node id.
  final String id;

  /// Latest capabilities.
  Capabilities caps;

  /// Latest consent.
  Consent consent;

  /// Lifecycle state.
  NodeStatus status;

  /// Last time anything was heard from the node.
  DateTime lastSeen;

  /// The coordinator's cumulative own-stall time when [lastSeen] was set.
  /// Silence is judged net of stalls since then (see Coordinator).
  Duration stallMark = Duration.zero;

  /// Smoothed round-trip time in ms (EWMA, alpha 0.3); 0 until measured.
  double rttMs = 0;

  /// Chunk ids currently assigned to this node.
  final Set<String> inflight = {};

  /// Chunks this node has completed.
  int completed = 0;

  /// When the node (last) joined.
  DateTime joinedAt;

  /// True for the coordinator's own in-process worker.
  bool isLocal = false;

  /// Per-node override of the max concurrent chunks (null = config value).
  int? maxInflight;

  /// Remote host as seen by the coordinator (for failover).
  String? host;

  /// Standby listener port reported by the node (for failover).
  int? listenPort;

  /// Pinned public key (base64) when paired securely.
  String? pub;

  bool _hasRtt = false;

  /// Folds a new RTT sample into [rttMs].
  void addRttSample(double ms) {
    rttMs = _hasRtt ? 0.3 * ms + 0.7 * rttMs : ms;
    _hasRtt = true;
  }

  /// Node wall clock minus coordinator wall clock (ms); null until measured.
  /// Phones' clocks differ by hundreds of ms even with network time, so
  /// timestamps the node puts on sensor frames are corrected with this.
  double? clockOffsetMs;

  final _clock = <(double, double)>[]; // (rtt, offset)

  /// Adds an NTP-style sample: [offsetMs] measured over a round trip of
  /// [rtt] ms. Uses the lowest-RTT recent sample (least queuing error).
  void addClockSample(double rtt, double offsetMs) {
    _clock.add((rtt, offsetMs));
    if (_clock.length > 16) _clock.removeAt(0);
    var best = _clock.first;
    for (final s in _clock) {
      if (s.$1 < best.$1) best = s;
    }
    clockOffsetMs = best.$2;
  }

  /// Measured compute time per task kind (EWMA, ms).
  final Map<String, double> computeMs = {};

  /// Folds a measured compute time for [kind] into [computeMs].
  void addComputeSample(String kind, double ms) {
    final old = computeMs[kind];
    computeMs[kind] = old == null ? ms : 0.3 * ms + 0.7 * old;
  }

  /// When the node went dead or left (for pruning).
  DateTime? goneAt;
}

/// Collection of [NodeRecord]s keyed by id.
class NodeRegistry {
  final Map<String, NodeRecord> _nodes = {};

  /// Record for [id], if any.
  NodeRecord? operator [](String id) => _nodes[id];

  /// Stores [r].
  void put(NodeRecord r) => _nodes[r.id] = r;

  /// Forgets [id] (a node that left, or has been dead for a long time).
  void remove(String id) => _nodes.remove(id);

  /// All records.
  List<NodeRecord> get all => List.unmodifiable(_nodes.values);

  /// Records currently alive.
  List<NodeRecord> get alive =>
      _nodes.values.where((n) => n.status == NodeStatus.alive).toList();
}
