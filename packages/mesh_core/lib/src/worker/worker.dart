import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../config.dart';
import '../model/capabilities.dart';
import '../protocol/codec.dart';
import '../protocol/message.dart';
import '../transport/peer_connection.dart';
import 'task.dart';

/// Kinds of [WorkerEvent].
enum WorkerEventType { connected, disconnected, taskStarted, taskDone, rejected }

/// Something that happened on the worker (for the worker UI).
class WorkerEvent {
  /// Creates an event.
  const WorkerEvent(this.type, {this.chunkId, this.detail});

  /// Kind.
  final WorkerEventType type;

  /// Chunk involved, if any.
  final String? chunkId;

  /// Extra info (e.g. reject reason).
  final String? detail;
}

/// Handler for one task kind.
typedef TaskHandler = Future<TaskOutput> Function(TaskInput input);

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
  })  : _consent = consent,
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

  /// Current consent.
  Consent get consent => _consent;

  /// True while a connection is open.
  bool get isConnected => _conn?.isOpen ?? false;

  /// Registers the executor for [kind].
  void registerHandler(String kind, TaskHandler handler) =>
      _handlers[kind] = handler;

  void _emit(WorkerEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  /// Connects to [coordinator] and sends HELLO. Throws if the first attempt
  /// fails; later drops are retried automatically.
  Future<void> connect(Uri coordinator, {String? token}) async {
    _uri = coordinator;
    _token = token;
    _stopped = false;
    _hung = false;
    await _open();
    _capsTimer?.cancel();
    _capsTimer = Timer.periodic(config.capsInterval, (_) => _sendCaps());
  }

  Future<void> _open() async {
    final ws = await WebSocket.connect(_uri.toString())
        .timeout(const Duration(seconds: 5));
    final conn = PeerConnection(ws, _codecFactory(), selfId: nodeId, logger: _log);
    _conn = conn;
    conn.messages.listen((e) => _onMessage(conn, e));
    conn.done.then((_) => _onDisconnected(conn));
    final caps = await capsProvider();
    conn.sendMessage(MessageType.hello, {
      'caps': caps.toJson(),
      'consent': _consent.toJson(),
      if (_token != null) 'token': _token,
    });
  }

  Future<void> _sendCaps() async {
    final conn = _conn;
    if (conn == null || _hung) return;
    try {
      final caps = await capsProvider();
      if (!_hung) conn.sendMessage(MessageType.caps, {'caps': caps.toJson()});
    } catch (e) {
      _log?.call('caps failed: $e');
    }
  }

  /// Updates consent and informs the coordinator immediately.
  void setConsent(Consent c) {
    _consent = c;
    if (!_hung) {
      _conn?.sendMessage(MessageType.consentChanged, {'consent': c.toJson()});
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
    _backoffTimer?.cancel();
    final w = _backoffWait;
    if (w != null && !w.isCompleted) w.complete();
  }

  void _onMessage(PeerConnection conn, Envelope env) {
    if (_hung || conn != _conn) return;
    switch (env.type) {
      case MessageType.heartbeat:
        conn.sendMessage(MessageType.heartbeatAck, {'ts': env.payload['ts']});
      case MessageType.pairOk:
        _emit(const WorkerEvent(WorkerEventType.connected));
      case MessageType.reject:
        _stopped = true;
        _halt();
        _emit(WorkerEvent(WorkerEventType.rejected,
            detail: env.payload['reason']?.toString()));
        conn.close(1000);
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
      out = {'chunkId': chunkId, 'error': '$e'};
    }
    if (_running[chunkId] != token) return; // cancelled or connection lost
    _running.remove(chunkId);
    if (_hung || conn != _conn) return;
    conn.sendMessage(MessageType.result, out, binary: bytes);
    _emit(WorkerEvent(WorkerEventType.taskDone, chunkId: chunkId));
  }

  void _onDisconnected(PeerConnection conn) {
    if (conn != _conn) return;
    _conn = null;
    _running.clear();
    _emit(const WorkerEvent(WorkerEventType.disconnected));
    if (_stopped || _hung) return;
    unawaited(_reconnectLoop());
  }

  Future<void> _reconnectLoop() async {
    if (_reconnecting) return;
    _reconnecting = true;
    var delay = config.reconnectBackoffMin;
    try {
      while (!_stopped && !_hung && _conn == null) {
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
