import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../config.dart';
import '../protocol/codec.dart';
import '../protocol/message.dart';

/// A WebSocket plus codec, sequence numbering and replay protection.
class PeerConnection {
  /// Wraps [socket]; listening starts immediately (incoming messages are
  /// buffered until [messages] gets a listener).
  PeerConnection(
    this._socket,
    this._codec, {
    required this.selfId,
    ReplayGuard? guard,
    MeshLogger? logger,
  })  : _guard = guard ?? ReplayGuard(),
        _log = logger {
    _socket.listen(
      _onFrame,
      onDone: _finish,
      onError: (Object e) {
        _log?.call('socket error: $e');
        _finish();
      },
      cancelOnError: true,
    );
  }

  /// Local node id (used as `from` by [sendMessage]).
  final String selfId;

  final WebSocket _socket;
  final FrameCodec _codec;
  final ReplayGuard _guard;
  final MeshLogger? _log;
  final _controller = StreamController<Envelope>();
  final _done = Completer<void>();
  int _seq = 0;
  bool _closed = false;

  /// Bytes received / sent so far.
  int bytesIn = 0, bytesOut = 0;

  /// Frames dropped because of replay/out-of-order seq.
  int rejected = 0;

  /// Frames dropped because they could not be decoded.
  int malformed = 0;

  /// Decoded, replay-checked incoming messages.
  Stream<Envelope> get messages => _controller.stream;

  /// Completes when the connection has closed.
  Future<void> get done => _done.future;

  /// True while the socket is usable.
  bool get isOpen => !_closed && _socket.readyState == WebSocket.open;

  void _onFrame(dynamic frame) {
    try {
      final env = _codec.decode(frame as Object);
      bytesIn += frame is String ? utf8.encode(frame).length : (frame as List).length;
      if (!_guard.accept(env.from, env.seq)) {
        rejected++;
        return;
      }
      if (!_controller.isClosed) _controller.add(env);
    } on FormatException catch (e) {
      malformed++;
      _log?.call('malformed frame: ${e.message}');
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
    final frame = _codec.encode(e.withSeq(++_seq));
    bytesOut += frame is String ? utf8.encode(frame).length : (frame as Uint8List).length;
    try {
      _socket.add(frame as dynamic);
    } catch (e) {
      _log?.call('send failed: $e');
    }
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

  /// Closes the socket (bounded wait for the close handshake).
  Future<void> close([int code = 1000]) async {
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
