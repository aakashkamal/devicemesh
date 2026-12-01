import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../config.dart';
import '../model/capabilities.dart';
import '../protocol/codec.dart';
import '../protocol/message.dart';
import '../transport/peer_connection.dart';
import 'aggregator.dart';
import 'events.dart';
import 'registry.dart';
import 'scheduler.dart';

/// Decides whether a HELLO may join.
abstract class PairingPolicy {
  /// Returns true to accept the node that sent [hello].
  bool allow(Envelope hello);
}

/// Accepts everybody.
class AllowAllPolicy implements PairingPolicy {
  /// Creates the policy.
  const AllowAllPolicy();

  @override
  bool allow(Envelope hello) => true;
}

/// Input for one chunk of a job.
class ChunkInput {
  /// Creates a chunk input.
  const ChunkInput({
    this.params = const {},
    this.data,
    this.requires = const {'compute'},
  });

  /// Task parameters.
  final Map<String, dynamic> params;

  /// Optional input bytes.
  final Uint8List? data;

  /// Consent requirements.
  final Set<String> requires;
}

class _Session {
  _Session(this.conn);
  final PeerConnection conn;
  String? nodeId;
  Timer? helloTimer;
}

class _Job {
  _Job(this.agg, this.chunkIds);
  final Aggregator agg;
  final List<String> chunkIds;
  final done = Completer<JobReport>();
}

/// Runs the WebSocket server, tracks nodes and distributes chunks.
class MeshCoordinator {
  /// Creates a coordinator. [now] and [codecFactory] are injectable.
  MeshCoordinator(
    this.nodeId,
    this.meshId,
    this.config, {
    PairingPolicy? policy,
    DateTime Function()? now,
    FrameCodec Function()? codecFactory,
    MeshLogger? logger,
  })  : _policy = policy ?? const AllowAllPolicy(),
        _now = now ?? DateTime.now,
        _codecFactory = codecFactory ?? (() => const PlainCodec()),
        _log = logger,
        _scheduler = Scheduler(config);

  /// This coordinator's node id.
  final String nodeId;

  /// Mesh id.
  final String meshId;

  /// Timings and limits.
  final MeshConfig config;

  final PairingPolicy _policy;
  final DateTime Function() _now;
  final FrameCodec Function() _codecFactory;
  final MeshLogger? _log;
  final Scheduler _scheduler;

  final _registry = NodeRegistry();
  final _conns = <String, PeerConnection>{};
  final _events = StreamController<MeshEvent>.broadcast();
  final _results = StreamController<ChunkResult>.broadcast();
  final _pending = <Chunk>[];
  final _chunks = <String, Chunk>{};
  final _holder = <String, String>{};
  final _assignedAt = <String, DateTime>{};
  final _jobs = <String, _Job>{};
  final _chunkJob = <String, _Job>{};
  HttpServer? _server;
  Timer? _hbTimer, _monTimer;
  int _jobSeq = 0;
  bool _stopped = false;

  /// Results that arrived for chunks of already-finished jobs.
  int lateResults = 0;

  /// Mesh events.
  Stream<MeshEvent> get events => _events.stream;

  /// Every accepted chunk result as it arrives (for streaming workloads).
  Stream<ChunkResult> get results => _results.stream;

  /// Snapshot of all known nodes.
  List<NodeRecord> get nodes => _registry.all;

  /// Scheduler (exposes `scoreFor` for UIs).
  Scheduler get scheduler => _scheduler;

  /// Hook for running a local worker on the coordinator itself (unused).
  Future<void> Function(Chunk chunk)? localExecutor;

  /// Starts listening; returns the bound port.
  Future<int> start({int port = 0}) async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server = server;
    server.listen(_onRequest, onError: (Object e) => _log?.call('server: $e'));
    _hbTimer = Timer.periodic(config.heartbeatInterval, (_) => _heartbeatTick());
    final monMs = (config.heartbeatInterval.inMilliseconds ~/ 4).clamp(5, 250);
    _monTimer = Timer.periodic(Duration(milliseconds: monMs), (_) => _monitorTick());
    return server.port;
  }

  /// Stops the server, closes connections and fails unfinished jobs.
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _hbTimer?.cancel();
    _monTimer?.cancel();
    final conns = _conns.values.toList();
    _conns.clear();
    await Future.wait(conns.map((c) => c.close(1001)));
    await _server?.close(force: true);
    for (final j in _jobs.values.toList()) {
      if (!j.done.isCompleted) j.done.completeError(StateError('coordinator stopped'));
    }
    _jobs.clear();
    await _events.close();
    await _results.close();
  }

  /// Submits a job and completes when every chunk has a result.
  Future<JobReport> submitJob(String kind, List<ChunkInput> inputs) {
    if (_stopped) return Future.error(StateError('coordinator stopped'));
    final jobId = '$nodeId-j${++_jobSeq}';
    final chunks = [
      for (var i = 0; i < inputs.length; i++)
        Chunk(
          id: '$jobId-$i',
          jobId: jobId,
          index: i,
          kind: kind,
          params: inputs[i].params,
          data: inputs[i].data,
          requires: inputs[i].requires,
        ),
    ];
    final job = _Job(
      Aggregator(jobId: jobId, total: chunks.length, startedAt: _now()),
      [for (final c in chunks) c.id],
    );
    _jobs[jobId] = job;
    for (final c in chunks) {
      _chunks[c.id] = c;
      _chunkJob[c.id] = job;
    }
    _pending.addAll(chunks);
    if (chunks.isEmpty) {
      _finishJob(job);
    } else {
      _schedule();
    }
    return job.done.future;
  }

  void _emit(MeshEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  // ---- connection handling ----

  Future<void> _onRequest(HttpRequest req) async {
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    try {
      final ws = await WebSocketTransformer.upgrade(req);
      _onSocket(ws);
    } catch (e) {
      _log?.call('upgrade failed: $e');
    }
  }

  void _onSocket(WebSocket ws) {
    if (_stopped) {
      ws.close(1001).catchError((_) {});
      return;
    }
    final s = _Session(PeerConnection(ws, _codecFactory(), selfId: nodeId, logger: _log));
    s.helloTimer = Timer(const Duration(seconds: 5), () {
      if (s.nodeId == null) s.conn.close(1008);
    });
    s.conn.messages.listen((env) => _onMessage(s, env));
    s.conn.done.then((_) => _onClosed(s));
  }

  void _onMessage(_Session s, Envelope env) {
    final id = s.nodeId;
    if (id == null) {
      if (env.type == MessageType.hello) _onHello(s, env);
      return;
    }
    if (_conns[id] != s.conn) return;
    final node = _registry[id];
    if (node == null) return;
    node.lastSeen = _now();
    switch (env.type) {
      case MessageType.heartbeatAck:
        final ts = env.payload['ts'];
        if (ts is int) {
          node.addRttSample(
              ((_now().microsecondsSinceEpoch - ts) / 1000).clamp(0, 1e9).toDouble());
          _emit(NodeUpdated(id));
        }
      case MessageType.caps:
        node.caps = Capabilities.fromJson(_map(env.payload['caps']));
        _emit(NodeUpdated(id));
        _schedule();
      case MessageType.consentChanged:
        _onConsent(node, Consent.fromJson(_map(env.payload['consent'])));
      case MessageType.result:
        _onResult(node, env);
      case MessageType.leave:
        _onLeave(node);
      default:
        break;
    }
  }

  Map<String, dynamic> _map(Object? o) =>
      o is Map ? o.cast<String, dynamic>() : const {};

  void _onHello(_Session s, Envelope env) {
    final conn = s.conn;
    if (!_policy.allow(env)) {
      conn.sendMessage(MessageType.reject, {'reason': 'denied'}, ts: _ms);
      conn.close(1008);
      return;
    }
    s.helloTimer?.cancel();
    final id = env.from;
    s.nodeId = id;
    final caps = Capabilities.fromJson(_map(env.payload['caps']));
    final consent = Consent.fromJson(_map(env.payload['consent']));
    final now = _now();
    final old = _conns[id];
    _conns[id] = conn;
    var node = _registry[id];
    if (old != null && old != conn) {
      if (node != null) _requeueAll(node, 'replaced');
      old.close(1000);
    }
    if (node == null) {
      node = NodeRecord(id: id, caps: caps, consent: consent, lastSeen: now);
      _registry.put(node);
    } else {
      node
        ..caps = caps
        ..consent = consent
        ..lastSeen = now
        ..joinedAt = now;
    }
    node.status = NodeStatus.alive;
    conn.sendMessage(
      MessageType.pairOk,
      {
        'meshId': meshId,
        'coordinatorId': nodeId,
        'heartbeatMs': config.heartbeatInterval.inMilliseconds,
      },
      to: id,
      ts: _ms,
    );
    _emit(NodeJoined(id, caps));
    _schedule();
  }

  int get _ms => _now().millisecondsSinceEpoch;

  void _onClosed(_Session s) {
    s.helloTimer?.cancel();
    final id = s.nodeId;
    if (id == null || _conns[id] != s.conn) return;
    _conns.remove(id);
    final node = _registry[id];
    if (node != null && node.status == NodeStatus.alive) {
      _markDead(node, 'disconnected');
    }
  }

  void _onLeave(NodeRecord node) {
    final conn = _conns.remove(node.id);
    node.status = NodeStatus.left;
    _emit(NodeLeft(node.id));
    _requeueAll(node, 'left');
    conn?.close(1000);
    _schedule();
  }

  void _markDead(NodeRecord node, String reason) {
    node.status = NodeStatus.dead;
    _emit(NodeDead(node.id, reason));
    _requeueAll(node, 'dead');
    _schedule();
  }

  void _onConsent(NodeRecord node, Consent consent) {
    node.consent = consent;
    _emit(NodeUpdated(node.id));
    for (final cid in node.inflight.toList()) {
      final chunk = _chunks[cid];
      if (chunk != null && !chunk.requires.every(consent.allows)) {
        _cancelOn(node, cid);
        _requeue(chunk, node, 'consent');
      }
    }
    _schedule();
  }

  // ---- timers ----

  void _heartbeatTick() {
    final ts = _now().microsecondsSinceEpoch;
    for (final n in _registry.alive) {
      _conns[n.id]?.sendMessage(MessageType.heartbeat, {'ts': ts}, to: n.id, ts: _ms);
    }
  }

  void _monitorTick() {
    final now = _now();
    for (final n in _registry.alive) {
      if (now.difference(n.lastSeen) > config.deadAfter) {
        _conns.remove(n.id)?.close(1001);
        _markDead(n, 'heartbeat');
      }
    }
    for (final e in _assignedAt.entries.toList()) {
      if (now.difference(e.value) > config.chunkTimeout) {
        final chunk = _chunks[e.key];
        final node = _holder[e.key] == null ? null : _registry[_holder[e.key]!];
        if (chunk != null && node != null) {
          _cancelOn(node, e.key);
          _requeue(chunk, node, 'timeout');
        }
      }
    }
    _schedule();
  }

  // ---- chunk flow ----

  void _cancelOn(NodeRecord node, String chunkId) {
    _conns[node.id]
        ?.sendMessage(MessageType.cancel, {'chunkId': chunkId}, to: node.id, ts: _ms);
  }

  void _requeueAll(NodeRecord node, String reason) {
    for (final cid in node.inflight.toList()) {
      final chunk = _chunks[cid];
      if (chunk != null) {
        _requeue(chunk, node, reason);
      } else {
        node.inflight.remove(cid);
      }
    }
  }

  void _requeue(Chunk chunk, NodeRecord from, String reason) {
    from.inflight.remove(chunk.id);
    _holder.remove(chunk.id);
    _assignedAt.remove(chunk.id);
    final job = _chunkJob[chunk.id];
    if (job == null || job.agg.has(chunk.id)) return;
    chunk.attempts++;
    job.agg.noteRequeue();
    _pending.insert(0, chunk);
    _emit(ChunkRequeued(chunk.id, from.id, reason));
  }

  void _schedule() {
    if (_pending.isEmpty || _stopped) return;
    final plan = _scheduler.plan(_pending, _registry.alive.where((n) => _conns.containsKey(n.id)));
    if (plan.isEmpty) return;
    final assigned = {for (final a in plan) a.chunk.id};
    _pending.removeWhere((c) => assigned.contains(c.id));
    final now = _now();
    for (final a in plan) {
      final c = a.chunk, n = a.node;
      n.inflight.add(c.id);
      _holder[c.id] = n.id;
      _assignedAt[c.id] = now;
      _conns[n.id]?.sendMessage(
        MessageType.assign,
        {
          'chunkId': c.id,
          'jobId': c.jobId,
          'index': c.index,
          'kind': c.kind,
          'params': c.params,
          'attempt': c.attempts,
        },
        binary: c.data,
        to: n.id,
        ts: _ms,
      );
      _emit(ChunkAssigned(c.id, n.id));
    }
  }

  void _onResult(NodeRecord node, Envelope env) {
    final p = env.payload;
    final cid = p['chunkId'];
    final chunk = cid is String ? _chunks[cid] : null;
    final job = chunk == null ? null : _chunkJob[chunk.id];
    if (chunk == null || job == null) {
      lateResults++;
      return;
    }
    if (p['error'] != null) {
      if (_holder[cid] == node.id) _requeue(chunk, node, 'error');
      _schedule();
      return;
    }
    final now = _now();
    final assignedAt = _assignedAt[chunk.id] ?? now;
    final result = ChunkResult(
      chunkId: chunk.id,
      jobId: chunk.jobId,
      index: chunk.index,
      nodeId: node.id,
      output: _map(p['output']),
      data: env.binary,
      computeMs: (p['computeMs'] as num?)?.toInt() ?? 0,
    );
    final accepted = job.agg.addResult(result,
        assignedAt: assignedAt, completedAt: now, attempts: chunk.attempts + 1);
    if (!accepted) return;
    // Release the chunk wherever it currently lives.
    final holder = _holder.remove(chunk.id);
    _assignedAt.remove(chunk.id);
    node.inflight.remove(chunk.id);
    if (holder != null && holder != node.id) {
      final other = _registry[holder];
      if (other != null) {
        _cancelOn(other, chunk.id);
        other.inflight.remove(chunk.id);
      }
    }
    _pending.removeWhere((c) => c.id == chunk.id);
    node.completed++;
    _emit(ChunkCompleted(chunk.id, node.id, now.difference(assignedAt).inMilliseconds));
    if (!_results.isClosed) _results.add(result);
    _emit(JobProgress(job.agg.jobId, job.agg.completed, job.agg.total));
    if (job.agg.isComplete) _finishJob(job);
    _schedule();
  }

  void _finishJob(_Job job) {
    final report = job.agg.buildReport(_now());
    _jobs.remove(job.agg.jobId);
    for (final id in job.chunkIds) {
      _chunks.remove(id);
      _chunkJob.remove(id);
    }
    _emit(JobCompleted(report));
    if (!job.done.isCompleted) job.done.complete(report);
  }
}
