import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math' show max;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKey;

import '../config.dart';
import '../model/capabilities.dart';
import '../protocol/codec.dart';
import '../protocol/message.dart';
import '../security/crypto.dart';
import '../security/identity.dart';
import '../transport/capped_socket.dart';
import '../transport/peer_connection.dart';
import '../worker/task.dart';
import 'aggregator.dart';
import 'events.dart';
import 'live_stream.dart';
import 'metrics.dart';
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
  _Session(this.conn, this.remoteHost, this.cap);
  final PeerConnection conn;
  final String? remoteHost;
  final ByteCap? cap;
  String? nodeId;
  Timer? helloTimer;
  bool helloBusy = false;
  void Function()? release;
}

/// Configuration of the coordinator's own in-process worker.
class LocalWorkerConfig {
  /// Creates the config.
  const LocalWorkerConfig({
    required this.capsProvider,
    this.consent = const Consent(),
    this.maxInflight,
  });

  /// Supplies capabilities of this device.
  final Future<Capabilities> Function() capsProvider;

  /// Initial consent.
  final Consent consent;

  /// Concurrent chunk limit (null = `MeshConfig.maxInflightPerNode`).
  final int? maxInflight;
}

class _Auth {
  _Auth(this.code, this.workerPub, this.pubB64, this.nonceW);
  final String code;
  final Uint8List workerPub, nonceW;
  final String pubB64;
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
    bool secure = false,
    CoordinatorSecurity? security,
    this.localWorker,
  })  : _sec = security,
        _wantSecure = secure || security != null,
        _policy = policy ?? const AllowAllPolicy(),
        _now = now ?? DateTime.now,
        _codecFactory = codecFactory ?? (() => const PlainCodec()),
        _log = logger,
        _scheduler = Scheduler(config);

  /// Coordinator-side worker config, if the coordinator also computes.
  final LocalWorkerConfig? localWorker;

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

  CoordinatorSecurity? _sec;
  final bool _wantSecure;
  final _stats = SecurityStats();
  late final MeshMetrics metrics = MeshMetrics(_stats);
  final _streams = <String, LiveStream>{};
  final _localHandlers = <String, TaskHandler>{};
  final _localTokens = <String, int>{};
  int _localSeq = 0, _streamSeq = 0;
  Consent _localConsent = const Consent();
  Timer? _periodicTimer;
  final _registry = NodeRegistry();
  final _conns = <String, PeerConnection>{};
  final _events = StreamController<MeshEvent>.broadcast();
  final _results = StreamController<ChunkResult>.broadcast();
  final _pending = <Chunk>[];
  final _chunks = <String, Chunk>{};
  final _holder = <String, String>{};
  final _assignedAt = <String, DateTime>{};
  final _assignedStall = <String, Duration>{};

  /// Total time this coordinator's own event loop was stalled (monitor ticks
  /// that fired late). A busy coordinator can't read sockets while stalled, so
  /// that time must not count as a node's silence; otherwise a CPU hiccup on
  /// the coordinator marks healthy phones dead.
  Duration _stalled = Duration.zero;
  DateTime? _lastMonitor;
  Duration _monInterval = const Duration(milliseconds: 250);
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

  /// Security counters (rejected peers, bad frames, replays, crypto time).
  SecurityStats get securityStats => _stats;

  /// True when pairing is enforced.
  bool get isSecure => _sec != null;

  /// Current join code (`XXXX-XXXX-XXXX-XXXX`); null when not secure.
  String? get joinCode => _sec?.code;

  /// Coordinator generation (increments with every failover).
  int get epoch => _sec?.epoch ?? 0;

  /// Bound port once started.
  int? get port => _server?.port;

  /// Security state (identity, pins); used when promoting after failover.
  CoordinatorSecurity? get security => _sec;

  /// Active live streams.
  List<LiveStream> get streams => List.unmodifiable(_streams.values);

  /// The registry record of the coordinator's own worker, if any.
  NodeRecord? get localNode => _registry[nodeId];

  /// Current consent of the local worker.
  Consent get localConsent => _localConsent;

  /// Remote nodes currently alive.
  int get onlineRemoteCount =>
      _registry.alive.where((n) => !n.isLocal && _conns.containsKey(n.id)).length;

  /// True if this coordinator should hand over to [other], another
  /// coordinator of the same mesh found after a split. The one with more
  /// online phones wins; then the newer epoch; then the lower node id. Only a
  /// coordinator with no online phones ever yields, so nobody gets dropped.
  bool shouldYieldTo({required String otherNodeId, required int otherEpoch, required int otherOnline}) {
    if (otherNodeId == nodeId || onlineRemoteCount > 0) return false;
    if (otherOnline != 0) return true;
    if (otherEpoch != epoch) return otherEpoch > epoch;
    return otherNodeId.compareTo(nodeId) < 0;
  }

  /// QR payload for [host] (the coordinator's LAN address). Secure only.
  PairingInvite invite({required String host, String name = ''}) {
    final sec = _sec;
    if (sec == null || _server == null) {
      throw StateError('invite needs a started secure coordinator');
    }
    return PairingInvite(
        meshId: meshId,
        host: host,
        port: _server!.port,
        name: name,
        coordinatorPub: sec.identity.publicKeyB64,
        code: sec.code);
  }

  /// Issues a new join code. The old one stops working for NEW joins; already
  /// pinned nodes can still reconnect. Returns the new code.
  String rotateCode() {
    final sec = _sec;
    if (sec == null) throw StateError('coordinator is not secure');
    sec.code = JoinCode.generate();
    _sendMembers();
    return sec.code;
  }

  /// Forgets a paired phone that is not connected: its pin is removed, so it
  /// needs the current code to join again. Returns false if it is online.
  bool forgetPhone(String id) {
    final n = _registry[id];
    if (n != null && n.status == NodeStatus.alive) return false;
    _sec?.pins.remove(id);
    _registry.remove(id);
    _sendMembers();
    return true;
  }

  /// Registers an in-process executor for [kind] (local worker).
  void registerLocalHandler(String kind, TaskHandler handler) =>
      _localHandlers[kind] = handler;

  /// Changes the local worker's consent.
  void setLocalConsent(Consent c) {
    _localConsent = c;
    final n = localNode;
    if (n != null) _onConsent(n, c);
  }

  /// Starts listening; returns the bound port.
  Future<int> start({int port = 0}) async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    await startOnServer(server);
    return server.port;
  }

  /// Starts serving on an already bound [server] (failover standby listener).
  /// With [listen] false the caller already listens on [server] and must pass
  /// every request to [handleRequest].
  Future<void> startOnServer(HttpServer server, {bool listen = true}) async {
    if (_wantSecure && _sec == null) _sec = await CoordinatorSecurity.create();
    final lw = localWorker;
    if (lw != null) {
      _localConsent = lw.consent;
      final caps = await lw.capsProvider();
      final rec = NodeRecord(
          id: nodeId, caps: caps, consent: lw.consent, lastSeen: _now(), status: NodeStatus.alive)
        ..isLocal = true
        ..maxInflight = lw.maxInflight;
      _registry.put(rec);
      metrics.timeline(nodeId)
        ..helloReceivedAt = _ms
        ..pairedAt = _ms;
      _emit(NodeJoined(nodeId, caps));
    }
    _server = server;
    server.idleTimeout = const Duration(seconds: 10);
    if (listen) {
      server.listen(handleRequest, onError: (Object e) => _log?.call('server: $e'));
    }
    _hbTimer = Timer.periodic(config.heartbeatInterval, (_) => _heartbeatTick());
    final monMs = (config.heartbeatInterval.inMilliseconds ~/ 4).clamp(5, 250);
    _monInterval = Duration(milliseconds: monMs);
    _lastMonitor = _now();
    _monTimer = Timer.periodic(Duration(milliseconds: monMs), (_) => _monitorTick());
    _periodicTimer = Timer.periodic(config.capsInterval, (_) => _periodicTick());
  }

  Future<void> _periodicTick() async {
    _sendMembers();
    final lw = localWorker, n = localNode;
    if (lw == null || n == null || _stopped) return;
    try {
      n.caps = await lw.capsProvider();
      metrics.recordBattery(_ms, nodeId, n.caps.batteryPct, n.caps.charging);
      _emit(NodeUpdated(nodeId));
    } catch (e) {
      _log?.call('local caps failed: $e');
    }
  }

  /// Stops the server, closes connections and fails unfinished jobs.
  Future<void> stop() async {
    if (_stopped) return;
    for (final id in _streams.keys.toList()) {
      _stopStream(id, 'coordinator_stopped');
    }
    _stopped = true;
    _hbTimer?.cancel();
    _monTimer?.cancel();
    _periodicTimer?.cancel();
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

  /// Test hook: the connection to [id].
  PeerConnection? debugConnection(String id) => _conns[id];

  // ---- sensor streams ----

  /// Starts [sensor] ('camera' | 'mic') on [sensorNodeId]; every frame is
  /// processed as a live chunk of [processKind] by any eligible node. Throws
  /// [ConsentDenied] if the node's consent does not allow the sensor.
  Future<LiveStream> startSensorStream({
    required String sensorNodeId,
    required String sensor,
    required String processKind,
    Map<String, dynamic> params = const {},
    int maxPendingPerStream = 2,
  }) async {
    if (_stopped) throw StateError('coordinator stopped');
    if (sensor != 'camera' && sensor != 'mic') {
      throw ArgumentError.value(sensor, 'sensor');
    }
    final node = _registry[sensorNodeId];
    if (node == null || node.status != NodeStatus.alive || node.isLocal) {
      throw StateError('sensor node $sensorNodeId is not an alive remote node');
    }
    if (!node.consent.allows(sensor)) throw ConsentDenied(sensorNodeId, sensor);
    final id = '$nodeId-s${++_streamSeq}';
    late final LiveStream st;
    st = LiveStream(id, sensorNodeId, sensor, processKind, maxPendingPerStream,
        (reason) async => _stopStream(id, reason),
        () => _pending.where((c) => c.streamId == id).length);
    _streams[id] = st;
    _conns[sensorNodeId]?.sendMessage(
        MessageType.sensorStart, {'streamId': id, 'sensor': sensor, 'params': params},
        to: sensorNodeId, ts: _ms);
    _emit(StreamStarted(id, sensorNodeId, sensor));
    return st;
  }

  void _stopStream(String id, String reason, {bool notify = true}) {
    final st = _streams.remove(id);
    if (st == null) return;
    if (notify) {
      _conns[st.sensorNodeId]?.sendMessage(
          MessageType.sensorStop, {'streamId': id, 'reason': reason},
          to: st.sensorNodeId, ts: _ms);
    }
    metrics.recordStream(st, reason);
    _pending.removeWhere((c) => c.streamId == id);
    for (final c in _chunks.values.where((c) => c.streamId == id).toList()) {
      final h = _holder.remove(c.id);
      _assignedAt.remove(c.id);
      _assignedStall.remove(c.id);
      final n = h == null ? null : _registry[h];
      if (n != null) {
        n.inflight.remove(c.id);
        _cancelOn(n, c.id);
      }
      _chunks.remove(c.id);
    }
    st.markClosed(reason);
    _emit(StreamStopped(id, st.sensorNodeId, reason));
  }

  void _stopStreamsOf(String node, String reason, {bool notify = true}) {
    for (final st in _streams.values.where((s) => s.sensorNodeId == node).toList()) {
      _stopStream(st.streamId, reason, notify: notify);
    }
  }

  void _onSensorData(NodeRecord node, Envelope env) {
    final p = env.payload;
    final st = _streams[p['streamId']];
    if (st == null || st.sensorNodeId != node.id) return;
    final seq = (p['seq'] as num?)?.toInt() ?? 0;
    final ts = (p['ts'] as num?)?.toInt() ?? env.ts;
    st.recordIn();
    final chunk = Chunk(
      id: '${st.streamId}-$seq',
      jobId: st.streamId,
      index: seq,
      kind: st.processKind,
      params: {
        ..._map(p['params']),
        'sensorTs': ts,
        'seq': seq,
        'streamId': st.streamId,
        'sensor': st.sensor,
      },
      data: env.binary,
      streamId: st.streamId,
      sensorTs: ts,
      receivedAtMs: _ms,
    );
    _chunks[chunk.id] = chunk;
    _pending.add(chunk);
    _schedule();
    _trimLive(st);
  }

  /// Keeps at most `maxPendingPerStream` unassigned frames, dropping oldest.
  void _trimLive(LiveStream st) {
    var cnt = _pending.where((c) => c.streamId == st.streamId).length;
    while (cnt > st.maxPendingPerStream) {
      final i = _pending.indexWhere((c) => c.streamId == st.streamId);
      final c = _pending.removeAt(i);
      _chunks.remove(c.id);
      st.dropped++;
      cnt--;
    }
    st.recordPending();
  }

  void _requeueLive(Chunk chunk, NodeRecord from, String reason) {
    final st = _streams[chunk.streamId];
    if (st == null) {
      _chunks.remove(chunk.id);
      return;
    }
    final age = _ms - chunk.receivedAtMs!;
    if (age > 1000 || chunk.attempts >= 1) {
      _chunks.remove(chunk.id);
      st.droppedOnDeath++;
      _emit(ChunkRequeued(chunk.id, from.id, '$reason-dropped'));
      return;
    }
    chunk.attempts++;
    _pending.insert(0, chunk);
    _emit(ChunkRequeued(chunk.id, from.id, reason));
    _trimLive(st);
  }

  void _onLiveResult(NodeRecord node, Chunk chunk, Map<String, dynamic> p, Envelope env) {
    if (p['error'] != null) {
      if (_holder[chunk.id] == node.id) _requeue(chunk, node, 'error');
      _schedule();
      return;
    }
    final now = _ms;
    final assigned = _assignedAt[chunk.id]?.millisecondsSinceEpoch ?? now;
    _holder.remove(chunk.id);
    _assignedAt.remove(chunk.id);
    _assignedStall.remove(chunk.id);
    node.inflight.remove(chunk.id);
    _chunks.remove(chunk.id);
    final st = _streams[chunk.streamId];
    if (st != null) {
      final cm = (p['computeMs'] as num?)?.toInt() ?? 0;
      node.completed++;
      node.addComputeSample(chunk.kind, cm.toDouble());
      metrics.recordChunk(chunk.id, node.id, assigned, now, cm, true);
      // sensorTs is on the camera phone's clock: convert it to ours. Without
      // an offset yet, measure from when the frame reached the coordinator.
      final off = _registry[st.sensorNodeId]?.clockOffsetMs;
      final captured =
          off == null ? chunk.receivedAtMs! : (chunk.sensorTs! - off).round();
      st.recordResult(LiveResult(
        streamId: st.streamId,
        seq: chunk.index,
        nodeId: node.id,
        latencyMs: max(0, now - captured),
        computeMs: cm,
        output: _map(p['output']),
        data: env.binary,
        frame: chunk.data,
        sensorTs: chunk.sensorTs!,
      ));
      _emit(ChunkCompleted(chunk.id, node.id, now - assigned));
    }
    _schedule();
  }

  /// Submits a job and completes when every chunk has a result. With
  /// [allowedNodes] only those node ids may run its chunks (they wait if none
  /// of them is alive).
  Future<JobReport> submitJob(String kind, List<ChunkInput> inputs,
      {Set<String>? allowedNodes}) {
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
          allowedNodes: allowedNodes,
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

  /// Ids of jobs still running.
  Iterable<String> get activeJobIds => _jobs.keys;

  /// Stops a running job: unfinished chunks are dropped (cancelled on the
  /// phones holding them) and its future completes with what finished, the
  /// rest counted as lost. Returns false if no such job is running.
  bool cancelJob(String jobId) {
    final job = _jobs[jobId];
    if (job == null) return false;
    final ids = job.chunkIds.toSet();
    _pending.removeWhere((c) => ids.contains(c.id));
    for (final id in ids) {
      final h = _holder.remove(id);
      _assignedAt.remove(id);
      _assignedStall.remove(id);
      final n = h == null ? null : _registry[h];
      if (n != null) {
        n.inflight.remove(id);
        _cancelOn(n, id);
      }
    }
    _finishJob(job);
    _schedule();
    return true;
  }

  void _emit(MeshEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  // ---- connection handling ----

  /// Handles one incoming HTTP request (WebSocket upgrade).
  Future<void> handleRequest(HttpRequest req) async {
    if (!WebSocketTransformer.isUpgradeRequest(req)) {
      // Public mesh descriptor for manual (code-only) joins. Exposes only
      // public data; joining still requires the code-keyed proof.
      final sec = _sec;
      if (req.method == 'GET' && req.uri.path == '/mesh' && sec != null) {
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'v': 1,
            'meshId': meshId,
            'pub': sec.identity.publicKeyB64,
            // Lets two coordinators of one mesh (after a split) agree which
            // one yields; see [shouldYieldTo].
            'nodeId': nodeId,
            'epoch': epoch,
            'online': onlineRemoteCount,
          }));
        await req.response.close();
        return;
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    // Unpaired peers get a small byte budget and a bounded number of slots,
    // so nobody without the code can exhaust memory or connections. One host
    // may hold only a few slots, and when all are taken the oldest idle one
    // is dropped, so a flood cannot lock real phones out of joining.
    final ip = req.connectionInfo?.remoteAddress;
    if (ip != null && !ip.isLoopback) {
      final fromHost = _pendingSessions.where((s) => s.remoteHost == ip.address).length;
      if (fromHost >= maxUnauthenticatedPerHost) {
        req.response.statusCode = HttpStatus.serviceUnavailable;
        await req.response.close();
        return;
      }
    }
    if (_unauthed >= maxUnauthenticated) {
      _Session? victim;
      for (final s in _pendingSessions) {
        if (!s.helloBusy) {
          victim = s;
          break;
        }
      }
      if (victim == null) {
        req.response.statusCode = HttpStatus.serviceUnavailable;
        await req.response.close();
        return;
      }
      victim.release?.call();
      unawaited(victim.conn.close(1013)); // try again later
    }
    try {
      final cap = ByteCap(preAuthByteLimit);
      final ws = await upgradeCapped(req, cap);
      _onSocket(ws, req.connectionInfo?.remoteAddress.address, cap);
    } catch (e) {
      _log?.call('upgrade failed: $e');
    }
  }

  /// Bytes an unpaired peer may send before it is disconnected (HELLO with
  /// capabilities and proof is about 1-2 KB).
  static const preAuthByteLimit = 64 * 1024;

  /// Unpaired connections allowed at once; a new one then replaces the
  /// oldest idle one (503 only if all are mid-handshake).
  static const maxUnauthenticated = 16;

  /// Unpaired connections one LAN host may hold at once (loopback exempt).
  static const maxUnauthenticatedPerHost = 4;

  int _unauthed = 0;

  /// Unpaired sessions, oldest first.
  final _pendingSessions = <_Session>[];

  void _onSocket(WebSocket ws, String? remoteHost, [ByteCap? cap]) {
    if (_stopped) {
      ws.close(1001).catchError((_) {});
      return;
    }
    final s = _Session(
        PeerConnection(ws, _codecFactory(), selfId: nodeId, logger: _log, stats: _stats),
        remoteHost,
        cap);
    _unauthed++;
    _pendingSessions.add(s);
    var counted = true;
    void release() {
      if (counted) {
        counted = false;
        _unauthed--;
        _pendingSessions.remove(s);
      }
    }
    s.release = release;
    s.helloTimer = Timer(const Duration(seconds: 5), () {
      if (s.nodeId == null) s.conn.close(1008);
    });
    s.conn.messages.listen((env) => _onMessage(s, env));
    s.conn.done.then((_) {
      release();
      if (cap != null && cap.tripped) _log?.call('unpaired peer exceeded byte cap');
      _onClosed(s);
    });
  }

  void _onMessage(_Session s, Envelope env) {
    final id = s.nodeId;
    if (id == null) {
      if (env.type == MessageType.hello && !s.helloBusy) {
        s.helloBusy = true;
        _onHello(s, env).catchError((Object e) {
          _log?.call('hello failed: $e');
          s.conn.close(1008);
        }).whenComplete(() => s.helloBusy = false);
      }
      return;
    }
    if (_conns[id] != s.conn) return;
    final node = _registry[id];
    if (node == null) return;
    node
      ..lastSeen = _now()
      ..stallMark = _stalled;
    switch (env.type) {
      case MessageType.heartbeatAck:
        final ts = env.payload['ts'];
        if (ts is int) {
          final rtt =
              ((_now().microsecondsSinceEpoch - ts) / 1000).clamp(0, 1e9).toDouble();
          node.addRttSample(rtt);
          // The node's wall clock when it answered, vs ours at the midpoint.
          final wall = env.payload['wall'];
          if (wall is num) {
            node.addClockSample(rtt, wall - (ts / 1000 + rtt / 2));
          }
          _emit(NodeUpdated(id));
        }
      case MessageType.caps:
        node.caps = Capabilities.fromJson(_map(env.payload['caps']));
        metrics.recordBattery(_ms, id, node.caps.batteryPct, node.caps.charging);
        _emit(NodeUpdated(id));
        _schedule();
      case MessageType.consentChanged:
        _onConsent(node, Consent.fromJson(_map(env.payload['consent'])));
      case MessageType.result:
        _onResult(node, env);
      case MessageType.leave:
        _onLeave(node);
      case MessageType.sensorData:
        _onSensorData(node, env);
      case MessageType.sensorStop:
        final sid = env.payload['streamId'];
        final st = sid is String ? _streams[sid] : null;
        if (st != null && st.sensorNodeId == id) {
          _stopStream(st.streamId, env.payload['reason']?.toString() ?? 'stopped',
              notify: false);
        }
      default:
        break;
    }
  }

  Map<String, dynamic> _map(Object? o) =>
      o is Map ? o.cast<String, dynamic>() : const {};

  void _reject(_Session s, String id, String reason) {
    _stats.rejectedPeers++;
    _emit(PairingRejected(id, reason));
    s.conn.sendMessage(MessageType.reject, {'reason': reason}, ts: _ms);
    s.conn.close(1008);
  }

  Future<_Auth?> _verifyHello(Envelope env, CoordinatorSecurity sec) async {
    final p = env.payload;
    final pubS = p['workerPub'], nonceS = p['nonce'], proofS = p['proof'];
    if (pubS is! String || nonceS is! String || proofS is! String) return null;
    if (p['nodeId'] != env.from) return null;
    final Uint8List pub, nonce, proof;
    try {
      pub = unb64(pubS);
      nonce = unb64(nonceS);
      proof = unb64(proofS);
    } on FormatException {
      return null;
    }
    if (pub.length != 32 || nonce.length < 8) return null;
    final pin = sec.pins[env.from];
    if (pin != null && pin.pub != pubS) return null;
    final codes = [sec.code, if (pin != null && pin.code != sec.code) pin.code];
    for (final code in codes) {
      final exp = await MeshCrypto.proof(
          code: code,
          workerPub: pub,
          coordinatorPub: sec.identity.publicKey,
          nodeId: env.from,
          nonce: nonce);
      if (MeshCrypto.constantTimeEquals(exp, proof)) {
        return _Auth(code, pub, pubS, nonce);
      }
    }
    return null;
  }

  Future<void> _onHello(_Session s, Envelope env) async {
    final conn = s.conn;
    final sec = _sec;
    metrics.timeline(env.from).helloReceivedAt = _ms;
    if (!_policy.allow(env)) {
      _reject(s, env.from, 'denied');
      return;
    }
    _Auth? auth;
    Uint8List? nonceC;
    ({SecretKey c2w, SecretKey w2c})? keys;
    Uint8List? confirm;
    var enc = false;
    if (sec != null) {
      auth = await _verifyHello(env, sec);
      if (_stopped) return;
      if (auth == null) {
        _reject(s, env.from, 'unpaired');
        return;
      }
      enc = config.encryption && (env.payload['enc'] as bool? ?? true);
      nonceC = randomBytes(16);
      keys = await MeshCrypto.sessionKeys(
          own: sec.identity.keyPair,
          remotePub: auth.workerPub,
          code: auth.code,
          nonceW: auth.nonceW,
          nonceC: nonceC);
      confirm = await MeshCrypto.confirm(
          code: auth.code,
          workerPub: auth.workerPub,
          coordinatorPub: sec.identity.publicKey,
          nonceW: auth.nonceW,
          nonceC: nonceC,
          enc: enc);
      if (_stopped) return;
      sec.pins[env.from] = PinRecord(auth.pubB64, auth.code);
    }
    s.helloTimer?.cancel();
    final id = env.from;
    s.nodeId = id;
    s.cap?.lift();
    s.release?.call();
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
      node = NodeRecord(id: id, caps: caps, consent: consent, lastSeen: now)
        ..stallMark = _stalled;
      _registry.put(node);
    } else {
      node
        ..caps = caps
        ..consent = consent
        ..lastSeen = now
        ..stallMark = _stalled
        ..joinedAt = now;
    }
    node
      ..host = s.remoteHost
      ..listenPort = (env.payload['listenPort'] as num?)?.toInt()
      ..pub = auth?.pubB64;
    node.status = NodeStatus.alive;
    metrics.timeline(id).pairedAt = _ms;
    metrics.recordBattery(_ms, id, caps.batteryPct, caps.charging);
    conn.sendMessage(
      MessageType.pairOk,
      {
        'meshId': meshId,
        'coordinatorId': nodeId,
        'heartbeatMs': config.heartbeatInterval.inMilliseconds,
        if (sec != null) ...{
          'coordinatorPub': sec.identity.publicKeyB64,
          'coordinatorNonce': b64(nonceC!),
          'enc': enc,
          'epoch': sec.epoch,
          'confirm': b64(confirm!),
        },
      },
      to: id,
      ts: _ms,
    );
    if (sec != null && enc) {
      conn.useCodec(MeshCrypto.codecFor(isCoordinator: true, keys: keys!, stats: _stats));
    }
    _emit(NodeJoined(id, caps));
    _sendMembers();
    _schedule();
  }

  void _sendMembers() {
    final sec = _sec;
    if (sec == null || _stopped || !config.enableFailover) return;
    final members = [
      for (final n in _registry.alive)
        if (!n.isLocal && n.pub != null && _conns.containsKey(n.id))
          {
            'id': n.id,
            'host': n.host,
            if (n.listenPort != null) 'port': n.listenPort,
            'pub': n.pub,
            // Display name, so a worker that follows a takeover can say
            // which phone it is connected to now.
            'name': n.caps.deviceModel,
          }
    ];
    final payload = {
      'epoch': sec.epoch,
      'meshId': meshId,
      'coordinatorId': nodeId,
      'members': members,
      if (config.encryption) 'code': sec.code,
    };
    for (final n in _registry.alive) {
      if (n.isLocal) continue;
      _conns[n.id]?.sendMessage(MessageType.members, payload, to: n.id, ts: _ms);
    }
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
    node
      ..status = NodeStatus.left
      ..goneAt = _now();
    _emit(NodeLeft(node.id));
    _stopStreamsOf(node.id, 'node_left', notify: false);
    _requeueAll(node, 'left');
    // A phone that said goodbye is not "offline": drop it from the list (its
    // pin stays, so it can rejoin without the code).
    _registry.remove(node.id);
    _sendMembers();
    conn?.close(1000);
    _schedule();
  }

  /// Dead nodes stay listed (as offline) this long, then are forgotten.
  static const deadRetention = Duration(minutes: 10);

  void _pruneGone(DateTime now) {
    for (final n in _registry.all) {
      final g = n.goneAt;
      if (n.status == NodeStatus.dead && g != null && now.difference(g) > deadRetention) {
        _registry.remove(n.id);
      }
    }
  }

  void _markDead(NodeRecord node, String reason) {
    node
      ..status = NodeStatus.dead
      ..goneAt = _now();
    _emit(NodeDead(node.id, reason));
    metrics.failovers.add(
        FailoverRecord(node.id, node.lastSeen.millisecondsSinceEpoch, _ms));
    _stopStreamsOf(node.id, 'node_dead', notify: false);
    _requeueAll(node, 'dead');
    _sendMembers();
    _schedule();
  }

  void _onConsent(NodeRecord node, Consent consent) {
    node.consent = consent;
    _emit(NodeUpdated(node.id));
    for (final st in _streams.values.where((s) => s.sensorNodeId == node.id).toList()) {
      if (!consent.allows(st.sensor)) _stopStream(st.streamId, 'consent');
    }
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
      _conns[n.id]?.sendMessage(MessageType.heartbeat, {'ts': ts, if (n.rttMs > 0) 'rtt': n.rttMs}, to: n.id, ts: _ms);
    }
  }

  /// How long [n] has really been silent: wall time since it was last heard,
  /// minus time this coordinator's own loop was stalled meanwhile.
  Duration silenceOf(NodeRecord n, [DateTime? at]) =>
      (at ?? _now()).difference(n.lastSeen) - (_stalled - n.stallMark);

  /// Total coordinator stall time observed so far.
  Duration get stalledTotal => _stalled;

  void _monitorTick() {
    final now = _now();
    final last = _lastMonitor;
    _lastMonitor = now;
    if (last != null) {
      final late = now.difference(last) - _monInterval;
      if (late > Duration.zero) _stalled += late;
    }
    for (final n in _registry.alive) {
      if (n.isLocal) continue;
      if (silenceOf(n, now) > config.deadAfter) {
        _conns.remove(n.id)?.close(1001);
        _markDead(n, 'heartbeat');
      }
    }
    for (final e in _assignedAt.entries.toList()) {
      final stalledSince = _stalled - (_assignedStall[e.key] ?? _stalled);
      if (now.difference(e.value) - stalledSince > config.chunkTimeout) {
        final chunk = _chunks[e.key];
        final node = _holder[e.key] == null ? null : _registry[_holder[e.key]!];
        if (chunk != null && node != null) {
          _cancelOn(node, e.key);
          _requeue(chunk, node, 'timeout');
        }
      }
    }
    _pruneGone(now);
    _schedule();
  }

  // ---- chunk flow ----

  void _cancelOn(NodeRecord node, String chunkId) {
    if (node.isLocal) {
      _localTokens.remove(chunkId);
      return;
    }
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
    _assignedStall.remove(chunk.id);
    if (reason == 'dead') {
      for (final f in metrics.failovers.reversed) {
        if (f.nodeId == from.id) {
          f.requeued.add(chunk.id);
          break;
        }
      }
    }
    if (chunk.isLive) {
      _requeueLive(chunk, from, reason);
      return;
    }
    final job = _chunkJob[chunk.id];
    if (job == null || job.agg.has(chunk.id)) return;
    chunk.attempts++;
    job.agg.noteRequeue();
    _pending.insert(0, chunk);
    _emit(ChunkRequeued(chunk.id, from.id, reason));
  }

  void _schedule() {
    if (_pending.isEmpty || _stopped) return;
    final plan = _scheduler.plan(_pending, _registry.alive.where((n) => n.isLocal || _conns.containsKey(n.id)));
    if (plan.isEmpty) return;
    final assigned = {for (final a in plan) a.chunk.id};
    _pending.removeWhere((c) => assigned.contains(c.id));
    final now = _now();
    for (final a in plan) {
      final c = a.chunk, n = a.node;
      n.inflight.add(c.id);
      _holder[c.id] = n.id;
      _assignedAt[c.id] = now;
      _assignedStall[c.id] = _stalled;
      if (n.isLocal) {
        _dispatchLocal(c, n);
        _emit(ChunkAssigned(c.id, n.id));
        continue;
      }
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

  void _dispatchLocal(Chunk c, NodeRecord n) {
    final token = ++_localSeq;
    _localTokens[c.id] = token;
    unawaited(() async {
      final sw = Stopwatch()..start();
      Map<String, dynamic> out;
      Uint8List? bytes;
      try {
        final h = _localHandlers[c.kind];
        if (h == null) throw StateError('no local handler for ${c.kind}');
        final res = await h(TaskInput(
            chunkId: c.id,
            jobId: c.jobId,
            index: c.index,
            kind: c.kind,
            params: c.params,
            data: c.data));
        out = {'chunkId': c.id, 'output': res.output, 'computeMs': sw.elapsedMilliseconds};
        bytes = res.data;
      } catch (e) {
        _log?.call('local handler ${c.kind} failed: $e');
        out = {'chunkId': c.id, 'error': '$e'};
      }
      if (_localTokens[c.id] != token || _stopped) return;
      _localTokens.remove(c.id);
      _onResult(
          n,
          Envelope(
              type: MessageType.result,
              from: nodeId,
              ts: _ms,
              payload: out,
              binary: bytes));
    }());
  }

  void _onResult(NodeRecord node, Envelope env) {
    final p = env.payload;
    final cid = p['chunkId'];
    final chunk = cid is String ? _chunks[cid] : null;
    final job = chunk == null ? null : _chunkJob[chunk.id];
    if (chunk != null && chunk.isLive) {
      _onLiveResult(node, chunk, p, env);
      return;
    }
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
    _assignedStall.remove(chunk.id);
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
    node.addComputeSample(chunk.kind, result.computeMs.toDouble());
    metrics.recordChunk(chunk.id, node.id, assignedAt.millisecondsSinceEpoch,
        now.millisecondsSinceEpoch, result.computeMs, false);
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
