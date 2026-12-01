import 'dart:convert';
import 'dart:typed_data';

import 'message.dart';

/// Turns envelopes into WebSocket frames and back.
///
/// A secure codec (X25519 + AES-GCM) can implement this interface, wrapping a
/// [PlainCodec] for the header/binary layout, and be supplied through the
/// `codecFactory` parameters of coordinator and worker without other changes.
abstract class FrameCodec {
  /// Encodes to a `String` (JSON) or `Uint8List` (binary) frame.
  Object encode(Envelope e);

  /// Decodes a received frame; throws [FormatException] when malformed.
  Envelope decode(Object frame);
}

/// A codec whose transform is asynchronous (e.g. AES-GCM). The sync methods
/// of [FrameCodec] are unsupported; `PeerConnection` uses the async ones and
/// preserves message order.
abstract class AsyncFrameCodec implements FrameCodec {
  /// Async encode.
  Future<Object> encodeAsync(Envelope e);

  /// Async decode; throws [FormatException] (or [AuthFailure]).
  Future<Envelope> decodeAsync(Object frame);

  @override
  Object encode(Envelope e) => throw UnsupportedError('use encodeAsync');

  @override
  Envelope decode(Object frame) => throw UnsupportedError('use decodeAsync');
}

/// A frame failed authentication (tampered, wrong key or wrong direction).
class AuthFailure extends FormatException {
  /// Creates the failure.
  const AuthFailure([super.message = 'authentication failed']);
}

/// Unencrypted codec.
///
/// Text frame: JSON envelope. Binary frame (when `binary != null`):
/// `[4-byte big-endian header length][UTF-8 JSON header][raw binary]`.
class PlainCodec implements FrameCodec {
  /// Creates a plain codec.
  const PlainCodec();

  @override
  Object encode(Envelope e) {
    final header = jsonEncode(e.toHeaderJson());
    final bin = e.binary;
    if (bin == null) return header;
    final h = utf8.encode(header);
    final out = Uint8List(4 + h.length + bin.length);
    ByteData.sublistView(out).setUint32(0, h.length);
    out.setRange(4, 4 + h.length, h);
    out.setRange(4 + h.length, out.length, bin);
    return out;
  }

  @override
  Envelope decode(Object frame) {
    try {
      if (frame is String) {
        return Envelope.fromHeaderJson(
            jsonDecode(frame) as Map<String, dynamic>);
      }
      if (frame is List<int>) {
        final bytes = frame is Uint8List ? frame : Uint8List.fromList(frame);
        final len = ByteData.sublistView(bytes).getUint32(0);
        if (4 + len > bytes.length) throw const FormatException('short frame');
        final header = jsonDecode(utf8.decode(bytes.sublist(4, 4 + len)))
            as Map<String, dynamic>;
        return Envelope.fromHeaderJson(header,
            binary: Uint8List.fromList(bytes.sublist(4 + len)));
      }
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('bad frame: $e');
    }
    throw const FormatException('unsupported frame type');
  }
}

/// Rejects replayed or out-of-order messages: per peer, `seq` must be
/// strictly greater than the last accepted one.
class ReplayGuard {
  final Map<String, int> _last = {};

  /// Returns true (and records [seq]) if it is newer than anything seen from
  /// [peer]; false otherwise.
  bool accept(String peer, int seq) {
    final last = _last[peer];
    if (last != null && seq <= last) return false;
    _last[peer] = seq;
    return true;
  }

  /// Forgets [peer] (e.g. after a fresh handshake).
  void reset(String peer) => _last.remove(peer);
}
