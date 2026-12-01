import '../model/capabilities.dart';
import 'aggregator.dart';

/// Something that happened in the mesh.
sealed class MeshEvent {
  const MeshEvent();
}

/// A node joined (or rejoined).
class NodeJoined extends MeshEvent {
  /// Creates the event.
  const NodeJoined(this.nodeId, this.caps);

  /// Node id.
  final String nodeId;

  /// Capabilities at join time.
  final Capabilities caps;
}

/// Caps, consent or RTT of a node changed.
class NodeUpdated extends MeshEvent {
  /// Creates the event.
  const NodeUpdated(this.nodeId);

  /// Node id.
  final String nodeId;
}

/// A node was declared dead.
class NodeDead extends MeshEvent {
  /// Creates the event.
  const NodeDead(this.nodeId, this.reason);

  /// Node id.
  final String nodeId;

  /// 'heartbeat' or 'disconnected'.
  final String reason;
}

/// A node left gracefully.
class NodeLeft extends MeshEvent {
  /// Creates the event.
  const NodeLeft(this.nodeId);

  /// Node id.
  final String nodeId;
}

/// A chunk was sent to a node.
class ChunkAssigned extends MeshEvent {
  /// Creates the event.
  const ChunkAssigned(this.chunkId, this.nodeId);

  /// Chunk id.
  final String chunkId;

  /// Target node.
  final String nodeId;
}

/// A chunk's result was accepted.
class ChunkCompleted extends MeshEvent {
  /// Creates the event.
  const ChunkCompleted(this.chunkId, this.nodeId, this.latencyMs);

  /// Chunk id.
  final String chunkId;

  /// Producing node.
  final String nodeId;

  /// Assignment-to-result latency.
  final int latencyMs;
}

/// A chunk went back to the pending queue.
class ChunkRequeued extends MeshEvent {
  /// Creates the event.
  const ChunkRequeued(this.chunkId, this.fromNodeId, this.reason);

  /// Chunk id.
  final String chunkId;

  /// Node it was taken from.
  final String fromNodeId;

  /// dead, left, timeout, consent, error or replaced.
  final String reason;
}

/// Job progress.
class JobProgress extends MeshEvent {
  /// Creates the event.
  const JobProgress(this.jobId, this.completed, this.total);

  /// Job id.
  final String jobId;

  /// Chunks done.
  final int completed;

  /// Chunks total.
  final int total;
}

/// A job finished.
class JobCompleted extends MeshEvent {
  /// Creates the event.
  const JobCompleted(this.report);

  /// Final report.
  final JobReport report;
}

/// A live sensor stream started.
class StreamStarted extends MeshEvent {
  /// Creates the event.
  const StreamStarted(this.streamId, this.nodeId, this.sensor);

  /// Stream id.
  final String streamId;

  /// Sensor node.
  final String nodeId;

  /// 'camera' or 'mic'.
  final String sensor;
}

/// A live sensor stream stopped.
class StreamStopped extends MeshEvent {
  /// Creates the event.
  const StreamStopped(this.streamId, this.nodeId, this.reason);

  /// Stream id.
  final String streamId;

  /// Sensor node.
  final String nodeId;

  /// 'stopped', 'consent', 'node_dead', 'node_left', 'coordinator_stopped'.
  final String reason;
}

/// A join attempt was refused.
class PairingRejected extends MeshEvent {
  /// Creates the event.
  const PairingRejected(this.nodeId, this.reason);

  /// Claimed node id.
  final String nodeId;

  /// Reason, e.g. 'unpaired'.
  final String reason;
}
