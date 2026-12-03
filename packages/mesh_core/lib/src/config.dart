/// Optional sink for diagnostic messages (mesh_core never prints).
typedef MeshLogger = void Function(String message);

/// Tunable timings and limits shared by coordinator and worker.
class MeshConfig {
  /// Creates a config; every value may be overridden (tests use short ones).
  const MeshConfig({
    this.heartbeatInterval = const Duration(seconds: 1),
    this.missedBeatsForDead = 3,
    this.capsInterval = const Duration(seconds: 10),
    this.chunkTimeout = const Duration(seconds: 15),
    this.maxInflightPerNode = 2,
    this.reconnectBackoffMin = const Duration(milliseconds: 100),
    this.reconnectBackoffMax = const Duration(seconds: 5),
    this.encryption = true,
    this.enableFailover = false,
    this.standbyPort = 0,
  });

  /// How often the coordinator pings every node.
  final Duration heartbeatInterval;

  /// A node is dead after `heartbeatInterval * missedBeatsForDead` of silence.
  final int missedBeatsForDead;

  /// How often workers re-send their capabilities.
  final Duration capsInterval;

  /// An assigned chunk is requeued if no result arrives within this time.
  final Duration chunkTimeout;

  /// Maximum concurrent chunks per node.
  final int maxInflightPerNode;

  /// First reconnect delay (doubles up to [reconnectBackoffMax]).
  final Duration reconnectBackoffMin;

  /// Upper bound of the reconnect delay.
  final Duration reconnectBackoffMax;

  /// Encrypt frames with AES-GCM after pairing (default true). When false the
  /// pairing proof is still enforced but frames are plaintext; intended ONLY
  /// for measuring crypto overhead. The coordinator's value decides.
  final bool encryption;

  /// Enables coordinator failover (workers keep a standby listener and
  /// promote the lowest-id member when the coordinator dies). Needs secure
  /// pairing. Default false.
  final bool enableFailover;

  /// Port a worker's standby listener tries first (it becomes the port of the
  /// promoted coordinator). Falls back to any free port if taken; 0 means any.
  final int standbyPort;

  /// Silence after which a node is declared dead.
  Duration get deadAfter => heartbeatInterval * missedBeatsForDead;
}
