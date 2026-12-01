import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../config.dart';
import '../protocol/codec.dart';
import '../protocol/message.dart';
import '../security/crypto.dart';

/// A WebSocket plus codec, sequence numbering and replay protection.
///
/// Incoming and outgoing frames each go through a serial async chain, so
/// asynchronous codecs (AES-GCM) never reorder messages.
class PeerConnection {
  /// Wraps [socket]; listening starts immediately (incoming messages are
  /// buffered until [messages] gets a listener).
  PeerConnection(
    this._socket,
    this._codec, {
    required this.selfId,
    ReplayGuard? guard,
    MeshLogger? logger,
    SecurityStats? stats,
  })  : _guard = guard ?? ReplayGuard(),
        stats = stats ?? SecurityStats(),
        _log = logger {
    _socket.listen(
      _onFrame,
      onDone: () => _inChain.whenComplete(_finish),
      onError: (Object e) {
        _log?.call('socket error: $e');
        _inChain.whenComplete(_finish);
      },
      cancelOnError: true,
    );
  }

  /// Local node id (used as `from` by [sendMessage]).
  final String selfId;

  /// Shared security counters.
  final SecurityStats stats;

  final WebSocket _socket;
  FrameCodec _codec;
  final ReplayGuard _guard;
  final MeshLogger? _log;
  final _controller = StreamController<Envelope>();
  final _done = Completer<void>();
  Future<void> _inChain = Future.value();
  Future<void> _outChain = Future.value();
  int _seq = 0;
  bool _closed = false;

  /// Awaited (in order) for every decoded message before it is delivered;
  /// return false to swallow it. Used by the handshake to switch codecs
  /// between two frames.
  FutureOr<bool> Function(Envelope env)? inHook;

  /// Test hook: transforms each outgoing frame (e.g. flips a byte).
  Object Function(Object frame)? debugOutTransform;

  /// Test hook: last frame written to the socket.
  Object? debugLastSent;

  /// Bytes received / sent so far.
  int bytesIn = 0, bytesOut = 0;

  /// Frames dropped because of replay/out-of-order seq.
  int rejected = 0;

  /// Frames dropped because they could not be decoded.
  int malformed = 0;

  /// Frames dropped because authentication failed.
  int badFrames = 0;

  /// Decoded, replay-checked incoming messages.
  Stream<Envelope> get messages => _controller.stream;

  /// Completes when the connection has closed.
  Future<void> get done => _done.future;

  /// True while the socket is usable.
  bool get isOpen => !_closed && _socket.readyState == WebSocket.open;

  /// Switches the codec for all frames encoded/decoded from now on. Frames
  /// already queued for sending keep the codec they were queued with.
  void useCodec(FrameCodec codec) => _codec = codec;

  void _onFrame(dynamic frame) {
    _inChain = _inChain.then((_) => _process(frame as Object));
  }

  Future<void> _process(Object frame) async {
    try {
      final codec = _codec;
      final env = codec is AsyncFrameCodec
          ? await codec.decodeAsync(frame)
          : codec.decode(frame);
      bytesIn += frame is String ? utf8.encode(frame).length : (frame as List).length;
      if (!_guard.accept(env.from, env.seq)) {
        rejected++;
        stats.replays++;
        return;
      }
      final hook = inHook;
      if (hook != null && !await hook(env)) return;
      if (!_controller.isClosed) _controller.add(env);
    } on AuthFailure catch (e) {
      badFrames++;
      stats.badFrames++;
      _log?.call('bad frame: ${e.message}');
    } on FormatException catch (e) {
      malformed++;
      stats.badFrames++;
      _log?.call('malformed frame: ${e.message}');
    } catch (e) {
      malformed++;
      stats.badFrames++;
      _log?.call('frame error: $e');
    }
  }

  void _finish() {
    if (_closed && _done.isCompleted) return;
    _closed = true;
    if (!_controller.isClosed) _controller.close();
    if (!_done.isCompleted) _done.complete();
  }

  /// Sends [e] with the next outgoing sequence number. Dropped silently if
  /// the socket is no longer open.
  void send(Envelope e) {
    if (!isOpen) return;
    final env = e.withSeq(++_seq);
    final codec = _codec;
    _outChain = _outChain.then((_) async {
      try {
        var frame = codec is AsyncFrameCodec
            ? await codec.encodeAsync(env)
            : codec.encode(env);
        if (!isOpen) return;
        debugLastSent = frame;
        final t = debugOutTransform;
        if (t != null) frame = t(frame);
        _write(frame);
      } catch (err) {
        _log?.call('send failed: $err');
      }
    });
  }

  void _write(Object frame) {
    bytesOut += frame is String ? utf8.encode(frame).length : (frame as Uint8List).length;
    _socket.add(frame as dynamic);
  }

  /// Test hook: writes the last sent frame again, byte for byte.
  void debugResendLast() {
    final f = debugLastSent;
    if (f != null && isOpen) _outChain = _outChain.then((_) => _write(f));
  }

  /// Convenience builder around [send].
  void sendMessage(
    MessageType type,
    Map<String, dynamic> payload, {
    Uint8List? binary,
    String? to,
    int? ts,
  }) =>
      send(Envelope(
        type: type,
        from: selfId,
        to: to,
        ts: ts ?? DateTime.now().millisecondsSinceEpoch,
        payload: payload,
        binary: binary,
      ));

  /// Closes the socket after queued frames were written (bounded wait).
  Future<void> close([int code = 1000]) async {
    try {
      await _outChain.timeout(const Duration(seconds: 1));
    } catch (_) {}
    if (_socket.readyState == WebSocket.open ||
        _socket.readyState == WebSocket.connecting) {
      try {
        await _socket
            .close(code)
            .timeout(const Duration(seconds: 1), onTimeout: () {});
      } catch (_) {}
    }
    _finish();
  }
}
