import 'dart:async';
import 'dart:typed_data';

/// Thrown when a node's consent does not allow the requested sensor.
class ConsentDenied implements Exception {
  /// Creates the exception.
  ConsentDenied(this.nodeId, this.requirement);

  /// Node that refused.
  final String nodeId;

  /// Missing consent ('camera' / 'mic').
  final String requirement;

  @override
  String toString() => 'ConsentDenied($nodeId, $requirement)';
}

/// One processed frame of a live stream.
class LiveResult {
  /// Creates a result.
  const LiveResult({
    required this.streamId,
    required this.seq,
    required this.nodeId,
    required this.latencyMs,
    required this.computeMs,
    this.output = const {},
    this.data,
    this.frame,
    this.sensorTs = 0,
  });

  /// Stream id.
  final String streamId;

  /// Sensor frame sequence number.
  final int seq;

  /// Node that computed it.
  final String nodeId;

  /// now - sensor timestamp (ms) when the result arrived.
  final int latencyMs;

  /// Compute time on the node (ms).
  final int computeMs;

  /// Handler output.
  final Map<String, dynamic> output;

  /// Handler output bytes.
  final Uint8List? data;

  /// The sensor frame this result was computed from (kept on the coordinator,
  /// so workers never need to send frames back).
  final Uint8List? frame;

  /// Sensor timestamp (ms since epoch).
  final int sensorTs;
}

/// Snapshot of stream statistics.
class LiveStats {
  /// Creates stats.
  const LiveStats({
    required this.fpsIn,
    required this.fpsOut,
    required this.framesIn,
    required this.framesOut,
    required this.dropped,
    required this.droppedOnDeath,
    required this.pending,
    required this.maxPendingObserved,
    required this.p50Ms,
    required this.p95Ms,
  });

  /// Frames per second received from the sensor / results per second
  /// (2 s sliding window).
  final double fpsIn, fpsOut;

  /// Totals.
  final int framesIn, framesOut;

  /// Frames dropped because the unassigned backlog was full (oldest first).
  final int dropped;

  /// Frames dropped (not requeued) because their holder died and they were
  /// stale or already retried.
  final int droppedOnDeath;

  /// Currently unassigned frames.
  final int pending;

  /// Highest [pending] observed after trimming.
  final int maxPendingObserved;

  /// Latency percentiles over the last 100 results.
  final int p50Ms, p95Ms;
}

/// A running sensor stream whose frames are processed by the mesh.
class LiveStream {
  /// Created by the coordinator.
  LiveStream(this.streamId, this.sensorNodeId, this.sensor, this.processKind,
      this.maxPendingPerStream, this._stop, this._pendingCount);

  /// Stream id.
  final String streamId;

  /// Node producing frames.
  final String sensorNodeId;

  /// 'camera' or 'mic'.
  final String sensor;

  /// Task kind used to process each frame.
  final String processKind;

  /// Backlog bound.
  final int maxPendingPerStream;

  final Future<void> Function(String reason) _stop;
  final int Function() _pendingCount;
  final _ctrl = StreamController<LiveResult>.broadcast();
  final _closed = Completer<String>();
  final _inTs = <int>[], _outTs = <int>[];
  final _lat = <int>[];
  final _sw = Stopwatch()..start();
  int _framesIn = 0, _framesOut = 0, _maxPending = 0;

  /// Frames dropped by backlog trimming / on node death.
  int dropped = 0, droppedOnDeath = 0;

  /// Results in order of completion.
  Stream<LiveResult> get results => _ctrl.stream;

  /// Completes with the stop reason when the stream ends.
  Future<String> get closed => _closed.future;

  /// Stop reason once stopped.
  String? stopReason;

  /// Stops the stream (idempotent).
  Future<void> stop() => _stop('stopped');

  /// Current statistics.
  LiveStats get stats {
    double rate(List<int> ts) {
      final now = _sw.elapsedMilliseconds;
      ts.removeWhere((t) => now - t > 2000);
      if (ts.isEmpty) return 0;
      final win = now < 2000 ? (now < 250 ? 250 : now) : 2000;
      return ts.length * 1000 / win;
    }

    final sorted = [..._lat]..sort();
    int pct(double p) =>
        sorted.isEmpty ? 0 : sorted[((sorted.length - 1) * p).round()];
    return LiveStats(
      fpsIn: rate(_inTs),
      fpsOut: rate(_outTs),
      framesIn: _framesIn,
      framesOut: _framesOut,
      dropped: dropped,
      droppedOnDeath: droppedOnDeath,
      pending: _pendingCount(),
      maxPendingObserved: _maxPending,
      p50Ms: pct(0.5),
      p95Ms: pct(0.95),
    );
  }

  /// Coordinator hook: a sensor frame arrived.
  void recordIn() {
    _framesIn++;
    _inTs.add(_sw.elapsedMilliseconds);
  }

  /// Coordinator hook: backlog size after trimming.
  void recordPending() {
    final p = _pendingCount();
    if (p > _maxPending) _maxPending = p;
  }

  /// Coordinator hook: a result is ready.
  void recordResult(LiveResult r) {
    _framesOut++;
    _outTs.add(_sw.elapsedMilliseconds);
    _lat.add(r.latencyMs);
    if (_lat.length > 100) _lat.removeAt(0);
    if (!_ctrl.isClosed) _ctrl.add(r);
  }

  /// Coordinator hook: closes the stream.
  void markClosed(String reason) {
    if (_closed.isCompleted) return;
    stopReason = reason;
    _closed.complete(reason);
    _ctrl.close();
  }
}
