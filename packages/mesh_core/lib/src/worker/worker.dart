import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../config.dart';
import '../model/capabilities.dart';
import '../protocol/codec.dart';
import '../protocol/message.dart';
import '../coordinator/coordinator.dart';
import '../security/crypto.dart';
import '../security/identity.dart';
import '../transport/peer_connection.dart';
import 'task.dart';

/// Kinds of [WorkerEvent].
enum WorkerEventType {
  connected,
  disconnected,
  taskStarted,
  taskDone,

  /// A started task ended without a result (cancelled, stream stopped or
  /// connection lost), so UIs counting running tasks can decrement.
  taskCancelled,
  rejected,
  failoverStarted,
  promotedToCoordinator,
}

/// One frame produced by a [SensorSource].
class SensorFrame {
  /// Creates a frame; [ts] defaults to the send time.
  const SensorFrame(this.data, {this.params = const {}, this.ts});

  /// Raw bytes (e.g. a JPEG or PCM chunk).
  final Uint8List data;

  /// Small JSON-able metadata.
  final Map<String, dynamic> params;

  /// Capture time (ms since epoch).
  final int? ts;
}

/// A camera/mic implementation supplied by the app.
abstract class SensorSource {
  /// Starts capturing; frames flow until the subscription is cancelled.
  Stream<SensorFrame> start(Map<String, dynamic> params);

  /// Releases the hardware.
  Future<void> stop();
}

/// A mesh member as announced by the coordinator (for failover).
class MemberInfo {
  /// Creates the info.
  const MemberInfo(this.id, this.host, this.port, this.pub, {this.name = ''});

  /// Display name ('' if the coordinator did not send one).
  final String name;

  /// Node id.
  final String id;

  /// Host as seen by the coordinator.
  final String? host;

  /// Standby listener port.
  final int? port;

  /// Public key (base64).
  final String pub;
}

/// Something that happened on the worker (for the worker UI).
class WorkerEvent {
  /// Creates an event.
  const WorkerEvent(this.type, {this.chunkId, this.detail}) : coordinator = null;

  /// This worker became the coordinator after the old one died.
  const WorkerEvent.promotedToCoordinator(MeshCoordinator this.coordinator)
      : type = WorkerEventType.promotedToCoordinator,
        chunkId = null,
        detail = null;

  /// The new coordinator for [WorkerEventType.promotedToCoordinator].
  final MeshCoordinator? coordinator;

  /// Kind.
  final WorkerEventType type;

  /// Chunk involved, if any.
  final String? chunkId;

  /// Extra info (e.g. reject reason).
  final String? detail;
}

/// A node that connects to a coordinator and executes assigned chunks.
class MeshWorker {
  /// Creates a worker.
  MeshWorker(
    this.nodeId,
    this.config, {
    required this.capsProvider,
    Consent consent = const Consent(),
    FrameCodec Function()? codecFactory,
    MeshLogger? logger,
    NodeIdentity? identity,
  })  : _identity = identity,
        _consent = consent,
        _codecFactory = codecFactory ?? (() => const PlainCodec()),
        _log = logger;

  /// This worker's id.
  final String nodeId;

  /// Timings.
  final MeshConfig config;

  /// Supplies fresh capabilities (hello and periodic CAPS).
  final Future<Capabilities> Function() capsProvider;

  final FrameCodec Function() _codecFactory;
  final MeshLogger? _log;
  final _events = StreamController<WorkerEvent>.broadcast();
  final _handlers = <String, TaskHandler>{};
  final _running = <String, int>{};

  final _stats = SecurityStats();
  final _sources = <String, SensorSource>{};
  final _active = <String, _ActiveSensor>{};
  NodeIdentity? _identity;
  PairingInvite? _invite;
  String? _code, _expectedPub, _meshId, _coordinatorId;
  List<MemberInfo>? _members;
  int _epoch = 0;
  DateTime _lastHeard = DateTime.now();
  Timer? _failTimer;
  HttpServer? _standby;
  Completer<bool>? _pairResult;
  bool _failingOver = false, _promoted = false;
  Consent _consent;
  Uri? _uri;
  String? _token;
  PeerConnection? _conn;
  Timer? _capsTimer, _backoffTimer;
  Completer<void>? _backoffWait;
  bool _stopped = true, _hung = false, _reconnecting = false;
  int _taskSeq = 0;

  /// Worker lifecycle and task events.
  Stream<WorkerEvent> get events => _events.stream;

  /// Round-trip time to the coordinator as measured by the coordinator
  /// (reported in its heartbeats); null until known.
  double? coordinatorRttMs;

  /// Current consent.
  Consent get consent => _consent;

  /// True while a connection is open.
  bool get isConnected => _conn?.isOpen ?? false;

  /// Security counters (bad frames, replays, crypto time).
  SecurityStats get securityStats => _stats;

  /// Last member list announced by the coordinator.
  List<MemberInfo> get members => List.unmodifiable(_members ?? const []);

  /// Static identity (generated on first secure connect); persist it with
  /// `NodeIdentity.toJson` so the coordinator's pin survives restarts.
  NodeIdentity? get identity => _identity;

  /// Current invite (code and coordinator key follow failover/rotation).
  PairingInvite? get invite => _invite;

  /// Test hook: the live connection.
  PeerConnection? get debugConnection => _conn;

  /// Registers a camera/mic implementation for SENSOR_START requests.
  void registerSensor(String sensor, SensorSource source) =>
      _sources[sensor] = source;

  /// Registers the executor for [kind].
  void registerHandler(String kind, TaskHandler handler) =>
      _handlers[kind] = handler;

  void _emit(WorkerEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  /// Connects to [coordinator] and sends HELLO. Throws if the first attempt
  /// fails; later drops are retried automatically. With an [invite] the
  /// secure pairing handshake is used (otherwise the legacy open one).
  Future<void> connect(Uri coordinator, {String? token, PairingInvite? invite}) async {
    _uri = coordinator;
    _token = token;
    _invite = invite;
    _stopped = false;
    _hung = false;
    _failingOver = false;
    if (invite != null) {
      _code = invite.code;
      _expectedPub = invite.coordinatorPub;
      _meshId = invite.meshId;
      _identity ??= await NodeIdentity.generate();
      if (config.enableFailover && _standby == null) {
        try {
          _standby = await _bindStandby();
        } catch (e) {
          _log?.call('standby bind failed: $e');
        }
      }
    }
    await _open();
    _capsTimer?.cancel();
    _capsTimer = Timer.periodic(config.capsInterval, (_) => _sendCaps());
    _failTimer?.cancel();
    if (config.enableFailover && invite != null) {
      final ms = (config.heartbeatInterval.inMilliseconds ~/ 2).clamp(20, 500);
      _failTimer = Timer.periodic(Duration(milliseconds: ms), (_) => _failoverTick());
    }
  }

  /// Connects using only an [invite] (e.g. parsed from a QR code).
  Future<void> connectInvite(PairingInvite invite) =>
      connect(invite.wsUri, invite: invite);

  Future<void> _open({Duration connectTimeout = const Duration(seconds: 5)}) async {
    final ws = await WebSocket.connect(_uri.toString()).timeout(connectTimeout);
    final conn = PeerConnection(ws, _codecFactory(),
        selfId: nodeId, logger: _log, stats: _stats);
    _conn = conn;
    _lastHeard = DateTime.now();
    final pair = _pairResult = Completer<bool>();
    final secure = _invite != null;
    final hs = secure ? _Hs(_code!, _expectedPub!, randomBytes(16)) : null;
    _hs = hs;
    conn.inHook = (env) => _inHook(conn, env, hs);
    conn.messages.listen((e) => _onMessage(conn, e));
    conn.done.then((_) {
      if (!pair.isCompleted) pair.complete(false);
      _onDisconnected(conn);
    });
    final caps = await capsProvider();
    final payload = <String, dynamic>{
      'caps': caps.toJson(),
      'consent': _consent.toJson(),
      if (_token != null) 'token': _token,
    };
    if (hs != null) {
      final id = _identity!;
      final proof = await MeshCrypto.proof(
          code: hs.code,
          workerPub: id.publicKey,
          coordinatorPub: unb64(hs.coordPub),
          nodeId: nodeId,
          nonce: hs.nonce);
      payload
        ..['nodeId'] = nodeId
        ..['workerPub'] = id.publicKeyB64
        ..['nonce'] = b64(hs.nonce)
        ..['proof'] = b64(proof)
        ..['enc'] = config.encryption
        ..['v'] = 1;
      final sp = _standby?.port;
      if (sp != null) payload['listenPort'] = sp;
    }
    conn.sendMessage(MessageType.hello, payload);
  }

  Future<bool> _inHook(PeerConnection conn, Envelope env, _Hs? hs) async {
    if (conn != _conn) return true;
    _lastHeard = DateTime.now();
    if (hs == null || hs.done) return true;
    if (env.type == MessageType.reject) return true;
    if (env.type != MessageType.pairOk) return false;
    try {
      final p = env.payload;
      if (p['coordinatorPub'] != hs.coordPub) return _secFail(conn, 'coordinator_mismatch');
      final nonceC = unb64(p['coordinatorNonce'] as String);
      final enc = p['enc'] == true;
      final expect = await MeshCrypto.confirm(
          code: hs.code,
          workerPub: _identity!.publicKey,
          coordinatorPub: unb64(hs.coordPub),
          nonceW: hs.nonce,
          nonceC: nonceC,
          enc: enc);
      if (!MeshCrypto.constantTimeEquals(expect, unb64(p['confirm'] as String))) {
        return _secFail(conn, 'coordinator_unauthenticated');
      }
      if (enc) {
        final keys = await MeshCrypto.sessionKeys(
            own: _identity!.keyPair,
            remotePub: unb64(hs.coordPub),
            code: hs.code,
            nonceW: hs.nonce,
            nonceC: nonceC);
        conn.useCodec(MeshCrypto.codecFor(isCoordinator: false, keys: keys, stats: _stats));
      }
      hs.done = true;
      if (_consentPending) {
        _consentPending = false;
        conn.sendMessage(MessageType.consentChanged, {'consent': _consent.toJson()});
      }
      return true;
    } catch (_) {
      return _secFail(conn, 'coordinator_unauthenticated');
    }
  }

  bool _secFail(PeerConnection conn, String reason) {
    _onRefused(conn, reason);
    return false;
  }

  void _onRefused(PeerConnection conn, String reason) {
    final pr = _pairResult;
    if (pr != null && !pr.isCompleted) pr.complete(false);
    // Drop the link first so isConnected is false by the time anyone reacts
    // to the rejection.
    if (_conn == conn) _conn = null;
    if (!_failingOver) {
      _halt();
      _emit(WorkerEvent(WorkerEventType.rejected, detail: reason));
    }
    conn.close(1000);
  }

  /// True between HELLO and a verified PAIR_OK on a secure link. The
  /// coordinator switches to encryption as soon as it sends PAIR_OK, so
  /// anything we sent in plaintext meanwhile would be rejected as a bad frame.
  bool get _handshaking => _hs != null && !_hs!.done;
  _Hs? _hs;
  bool _consentPending = false;

  Future<void> _sendCaps() async {
    final conn = _conn;
    if (conn == null || _hung || _handshaking) return;
    try {
      final caps = await capsProvider();
      if (!_hung && !_handshaking) {
        conn.sendMessage(MessageType.caps, {'caps': caps.toJson()});
      }
    } catch (e) {
      _log?.call('caps failed: $e');
    }
  }

  /// Updates consent and informs the coordinator immediately.
  void setConsent(Consent c) {
    _consent = c;
    if (_handshaking) {
      _consentPending = true; // sent once the link is encrypted
    } else if (!_hung) {
      _conn?.sendMessage(MessageType.consentChanged, {'consent': c.toJson()});
    }
    for (final a in _active.values.toList()) {
      if (!c.allows(a.sensor)) unawaited(_stopSensor(a.streamId, 'consent'));
    }
  }

  /// Sends LEAVE and closes without reconnecting.
  Future<void> leave() async {
    _halt();
    final conn = _conn;
    conn?.sendMessage(MessageType.leave, {});
    await conn?.close();
  }

  /// Test hook: drops the connection abruptly, no LEAVE, no reconnect.
  void simulateCrash() {
    _halt();
    _running.clear();
    _conn?.close(4000);
  }

  /// Test hook: keeps the socket open but stops answering (airplane mode).
  void simulateHang() => _hung = true;

  /// Ends [simulateHang]; reconnects if the coordinator dropped us meanwhile.
  void resume() {
    _hung = false;
    if (!_stopped && _conn == null) unawaited(_reconnectLoop());
  }

  void _halt() {
    _stopped = true;
    _capsTimer?.cancel();
    _failTimer?.cancel();
    for (final id in _active.keys.toList()) {
      unawaited(_stopSensor(id, 'halt', notify: false));
    }
    final sb = _standby;
    _standby = null;
    sb?.close(force: true);
    _backoffTimer?.cancel();
    final w = _backoffWait;
    if (w != null && !w.isCompleted) w.complete();
  }

  void _onMessage(PeerConnection conn, Envelope env) {
    if (_hung || conn != _conn) return;
    switch (env.type) {
      case MessageType.heartbeat:
        final r = env.payload['rtt'];
        if (r is num) coordinatorRttMs = r.toDouble();
        // 'wall' lets the coordinator estimate this phone's clock offset, so
        // sensor timestamps can be compared across phones.
        conn.sendMessage(MessageType.heartbeatAck,
            {'ts': env.payload['ts'], 'wall': DateTime.now().millisecondsSinceEpoch});
      case MessageType.pairOk:
        _coordinatorId = env.payload['coordinatorId'] as String?;
        _meshId = env.payload['meshId'] as String? ?? _meshId;
        _epoch = (env.payload['epoch'] as num?)?.toInt() ?? _epoch;
        final pr = _pairResult;
        if (pr != null && !pr.isCompleted) pr.complete(true);
        _emit(const WorkerEvent(WorkerEventType.connected));
      case MessageType.reject:
        _onRefused(conn, env.payload['reason']?.toString() ?? 'rejected');
      case MessageType.members:
        _onMembers(env);
      case MessageType.sensorStart:
        _onSensorStart(conn, env);
      case MessageType.sensorStop:
        final sid = env.payload['streamId'];
        if (sid is String) unawaited(_stopSensor(sid, 'stopped', notify: false));
      case MessageType.assign:
        _execute(conn, env);
      case MessageType.cancel:
        _running.remove(env.payload['chunkId']);
      default:
        break;
    }
  }

  Future<void> _execute(PeerConnection conn, Envelope env) async {
    final p = env.payload;
    final chunkId = p['chunkId'] as String;
    final token = ++_taskSeq;
    _running[chunkId] = token;
    _emit(WorkerEvent(WorkerEventType.taskStarted, chunkId: chunkId));
    final sw = Stopwatch()..start();
    Map<String, dynamic> out;
    Uint8List? bytes;
    try {
      final handler = _handlers[p['kind']];
      if (handler == null) throw StateError('no handler for ${p['kind']}');
      final res = await handler(TaskInput(
        chunkId: chunkId,
        jobId: p['jobId'] as String? ?? '',
        index: (p['index'] as num?)?.toInt() ?? 0,
        kind: p['kind'] as String,
        params: (p['params'] as Map?)?.cast<String, dynamic>() ?? const {},
        data: env.binary,
      ));
      out = {
        'chunkId': chunkId,
        'output': res.output,
        'computeMs': sw.elapsedMilliseconds,
      };
      bytes = res.data;
    } catch (e) {
      _log?.call('handler failed: $e');
      out = {'chunkId': chunkId, 'error': '$e'};
    }
    if (_running[chunkId] != token || _hung || conn != _conn) {
      // Cancelled, stream stopped or connection lost: no result to send.
      if (_running[chunkId] == token) _running.remove(chunkId);
      _emit(WorkerEvent(WorkerEventType.taskCancelled, chunkId: chunkId));
      return;
    }
    _running.remove(chunkId);
    conn.sendMessage(MessageType.result, out, binary: bytes);
    _emit(WorkerEvent(WorkerEventType.taskDone, chunkId: chunkId));
  }

  void _onDisconnected(PeerConnection conn) {
    if (conn != _conn) return;
    _conn = null;
    _running.clear();
    for (final id in _active.keys.toList()) {
      unawaited(_stopSensor(id, 'disconnected', notify: false));
    }
    _emit(const WorkerEvent(WorkerEventType.disconnected));
    if (_stopped || _hung || _failingOver) return;
    unawaited(_reconnectLoop());
  }

  // ---- sensors ----

  void _onSensorStart(PeerConnection conn, Envelope env) {
    final sid = env.payload['streamId'];
    final sensor = env.payload['sensor'];
    if (sid is! String || sensor is! String) return;
    final src = _sources[sensor];
    if (!_consent.allows(sensor) || src == null) {
      conn.sendMessage(MessageType.sensorStop, {
        'streamId': sid,
        'reason': src == null && _consent.allows(sensor) ? 'unsupported' : 'consent',
      });
      return;
    }
    unawaited(_stopSensor(sid, 'restart', notify: false));
    final a = _ActiveSensor(sid, sensor, src);
    _active[sid] = a;
    final params = (env.payload['params'] as Map?)?.cast<String, dynamic>() ?? const {};
    a.sub = src.start(params).listen((f) {
      if (_hung || conn != _conn || !_active.containsKey(sid)) return;
      conn.sendMessage(
          MessageType.sensorData,
          {
            'streamId': sid,
            'seq': ++a.seq,
            'ts': f.ts ?? DateTime.now().millisecondsSinceEpoch,
            'params': f.params,
          },
          binary: f.data);
    }, onError: (Object e) {
      _log?.call('sensor error: $e');
      unawaited(_stopSensor(sid, 'error'));
    }, onDone: () => unawaited(_stopSensor(sid, 'ended')));
  }

  Future<void> _stopSensor(String sid, String reason, {bool notify = true}) async {
    final a = _active.remove(sid);
    if (a == null) return;
    if (notify) {
      _conn?.sendMessage(MessageType.sensorStop, {'streamId': sid, 'reason': reason});
    }
    await a.sub?.cancel();
    try {
      await a.source.stop();
    } catch (e) {
      _log?.call('sensor stop failed: $e');
    }
  }

  // ---- membership & failover ----

  void _onMembers(Envelope env) {
    final p = env.payload;
    final list = p['members'];
    if (list is! List) return;
    _members = [
      for (final m in list)
        if (m is Map && m['id'] is String && m['pub'] is String)
          MemberInfo(m['id'] as String, m['host'] as String?,
              (m['port'] as num?)?.toInt(), m['pub'] as String,
              name: m['name'] is String ? m['name'] as String : '')
    ];
    _epoch = (p['epoch'] as num?)?.toInt() ?? _epoch;
    final code = p['code'];
    if (code is String && _invite != null) {
      _code = code;
      _invite = _invite!.copyWith(code: code);
    }
  }

  void _failoverTick() {
    final now = DateTime.now();
    final last = _lastFailTick;
    _lastFailTick = now;
    if (_stopped || _hung || _failingOver || _promoted || _members == null) return;
    // If this worker's own loop was frozen (app backgrounded, OEM freezer, long
    // GC), the silence is ours, not the coordinator's: shift the window by the
    // stall instead of declaring the coordinator dead the moment we thaw.
    if (last != null) {
      final late = now.difference(last) - _failTickInterval;
      if (late > _failTickInterval * 2) {
        _lastHeard = _lastHeard.add(late);
        return;
      }
    }
    if (now.difference(_lastHeard) > config.deadAfter) {
      unawaited(_failover());
    }
  }

  DateTime? _lastFailTick;
  Duration get _failTickInterval => Duration(
      milliseconds: (config.heartbeatInterval.inMilliseconds ~/ 2).clamp(20, 500));

  Future<void> _failover() async {
    _failingOver = true;
    // Only take over when the coordinator is really gone: if this phone is the
    // one off the network, or the coordinator still answers, promoting would
    // split the mesh into two coordinators.
    final verdict = await _probeCoordinator();
    if (_stopped || _promoted) return;
    if (verdict != _Probe.dead) {
      _log?.call(verdict == _Probe.selfOffline
          ? 'coordinator silent but this phone is offline: not taking over'
          : 'coordinator silent but still reachable: reconnecting');
      _failingOver = false;
      _lastHeard = DateTime.now();
      final old = _conn;
      if (old != null) {
        await old.close(4001); // _onDisconnected starts the reconnect loop
      } else {
        unawaited(_reconnectLoop());
      }
      return;
    }
    _emit(const WorkerEvent(WorkerEventType.failoverStarted));
    _log?.call('coordinator silent: starting failover');
    final old = _conn;
    old?.close(4001);
    final oldId = _coordinatorId;
    final cands = [
      for (final m in _members!)
        if (m.id != oldId && m.id != nodeId) m,
      MemberInfo(nodeId, null, _standby?.port, _identity!.publicKeyB64),
    ]..sort((a, b) => a.id.compareTo(b.id));
    for (final c in cands) {
      if (_stopped) return;
      if (c.id == nodeId) {
        await _promote(cands);
        return;
      }
      if (c.host == null || c.port == null) continue;
      if (await _tryJoin(c)) {
        _failingOver = false;
        return;
      }
    }
  }

  Future<bool> _tryJoin(MemberInfo c) async {
    _uri = Uri.parse('ws://${c.host}:${c.port}');
    _expectedPub = c.pub;
    final deadline = DateTime.now().add(config.deadAfter * 2);
    var delay = config.reconnectBackoffMin;
    while (!_stopped && DateTime.now().isBefore(deadline)) {
      try {
        await _open(connectTimeout: config.deadAfter);
        final ok = await _pairResult!.future.timeout(config.deadAfter, onTimeout: () => false);
        if (ok) {
          _coordinatorId = c.id;
          _invite = _invite?.copyWith(
              host: c.host,
              port: c.port,
              coordinatorPub: c.pub,
              name: c.name.isEmpty ? null : c.name);
          _lastHeard = DateTime.now();
          return true;
        }
      } catch (e) {
        _log?.call('failover join ${c.id}: $e');
      }
      final bad = _conn;
      _conn = null;
      await bad?.close();
      await Future<void>.delayed(delay);
      delay = Duration(
          milliseconds: min(delay.inMilliseconds * 2, config.reconnectBackoffMax.inMilliseconds));
    }
    return false;
  }

  /// Checks whether the silent coordinator is really gone before failover.
  Future<_Probe> _probeCoordinator() async {
    final uri = _uri;
    if (uri == null) return _Probe.dead;
    final host = InternetAddress.tryParse(uri.host);
    if (host == null || !host.isLoopback) {
      if (!await hasLanInterface()) return _Probe.selfOffline;
    }
    final client = HttpClient()..connectionTimeout = config.deadAfter;
    try {
      final req = await client
          .getUrl(Uri(scheme: 'http', host: uri.host, port: uri.port, path: '/mesh'))
          .timeout(config.deadAfter);
      final res = await req.close().timeout(config.deadAfter);
      await res.drain<void>();
      // Any HTTP answer means the coordinator's event loop is running.
      return _Probe.alive;
    } on SocketException catch (e) {
      return _offlineErrnos.contains(e.osError?.errorCode)
          ? _Probe.selfOffline
          : _Probe.dead;
    } catch (_) {
      return _Probe.dead;
    } finally {
      client.close(force: true);
    }
  }

  /// errno values meaning "this device cannot send at all" (no route, or the
  /// OS firewalled the app, e.g. Android Battery Saver): Linux/Android
  /// EPERM 1, EACCES 13, ENETUNREACH 101; Darwin ENETUNREACH 51; Windows
  /// WSAEACCES 10013, WSAENETUNREACH 10051.
  static const _offlineErrnos = {1, 13, 51, 101, 10013, 10051};

  /// True if a LAN-capable interface (not cellular/VPN) has an IPv4 address.
  static Future<bool> hasLanInterface() async {
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final cellular = RegExp(r'^(rmnet|ccmni|pdp_ip|tun|utun|ipsec|ppp|dummy|v4-)');
      return ifs.any((i) =>
          !cellular.hasMatch(i.name.toLowerCase()) &&
          i.addresses.any((a) => !a.isLoopback && !a.isLinkLocal));
    } catch (_) {
      return true; // cannot tell: do not block failover
    }
  }

  Future<HttpServer> _bindStandby() async {
    HttpServer? server;
    if (config.standbyPort > 0) {
      try {
        server = await HttpServer.bind(InternetAddress.anyIPv4, config.standbyPort);
      } catch (_) {} // in use (e.g. several nodes on one machine)
    }
    server ??= await HttpServer.bind(InternetAddress.anyIPv4, 0);
    server.idleTimeout = const Duration(seconds: 10);
    // Answer at once while on standby (instead of leaving callers hanging);
    // after promotion every request goes to the new coordinator.
    server.listen((req) {
      final c = _promotedCoordinator;
      if (c != null) {
        unawaited(c.handleRequest(req));
        return;
      }
      req.response.statusCode = HttpStatus.serviceUnavailable;
      unawaited(req.response.close().catchError((_) {}));
    }, onError: (Object e) => _log?.call('standby: $e'));
    return server;
  }

  MeshCoordinator? _promotedCoordinator;

  Future<void> _promote(List<MemberInfo> cands) async {
    final sec = CoordinatorSecurity(
      identity: _identity!,
      code: _code!,
      epoch: _epoch + 1,
      pins: {
        for (final m in _members!)
          if (m.id != nodeId && m.id != _coordinatorId) m.id: PinRecord(m.pub, _code!),
      },
    );
    final c = MeshCoordinator(nodeId, _meshId ?? 'mesh', config,
        security: sec,
        localWorker: LocalWorkerConfig(capsProvider: capsProvider, consent: _consent),
        logger: _log);
    _handlers.forEach(c.registerLocalHandler);
    final server = _standby;
    _standby = null;
    _promoted = true;
    _halt();
    if (server != null) {
      await c.startOnServer(server, listen: false);
      _promotedCoordinator = c;
    } else {
      await c.start();
    }
    _emit(WorkerEvent.promotedToCoordinator(c));
  }

  Future<void> _reconnectLoop() async {
    if (_reconnecting) return;
    _reconnecting = true;
    var delay = config.reconnectBackoffMin;
    try {
      while (!_stopped && !_hung && !_failingOver && _conn == null) {
        final wait = _backoffWait = Completer<void>();
        _backoffTimer = Timer(delay, () {
          if (!wait.isCompleted) wait.complete();
        });
        await wait.future;
        if (_stopped || _hung || _conn != null) break;
        try {
          await _open();
        } catch (e) {
          _log?.call('reconnect failed: $e');
          delay = Duration(
              milliseconds: min(delay.inMilliseconds * 2,
                  config.reconnectBackoffMax.inMilliseconds));
        }
      }
    } finally {
      _reconnecting = false;
    }
  }
}

enum _Probe { alive, dead, selfOffline }

class _Hs {
  _Hs(this.code, this.coordPub, this.nonce);
  final String code, coordPub;
  final Uint8List nonce;
  bool done = false;
}

class _ActiveSensor {
  _ActiveSensor(this.streamId, this.sensor, this.source);
  final String streamId, sensor;
  final SensorSource source;
  StreamSubscription<SensorFrame>? sub;
  int seq = 0;
}
