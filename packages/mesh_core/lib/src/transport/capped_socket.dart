import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Byte budget for a connection whose peer has not authenticated yet.
///
/// dart:io's WebSocket buffers a whole message before handing it over and
/// has no size limit, so an unpaired peer could send one huge frame and
/// exhaust memory. Counting raw bytes on the socket stops that while the
/// frame is still arriving. [lift] removes the cap once the peer is paired.
class ByteCap {
  /// Creates a cap of [limit] bytes.
  ByteCap(this.limit);

  /// Bytes allowed before authentication.
  final int limit;

  /// Bytes received so far.
  int seen = 0;

  /// True once the peer is authenticated (no more limit).
  bool lifted = false;

  /// True if the connection was cut for exceeding [limit].
  bool tripped = false;

  /// Removes the limit.
  void lift() => lifted = true;
}

/// A [Socket] whose incoming bytes are counted against a [ByteCap]; the
/// socket is destroyed as soon as the cap is exceeded.
class CappedSocket extends StreamView<Uint8List> implements Socket {
  CappedSocket._(this._s, this.cap, Stream<Uint8List> s) : super(s);

  /// Wraps [socket] with [cap].
  factory CappedSocket(Socket socket, ByteCap cap) {
    final s = socket.transform(StreamTransformer<Uint8List, Uint8List>.fromHandlers(
      handleData: (d, sink) {
        if (!cap.lifted) {
          cap.seen += d.length;
          if (cap.seen > cap.limit) {
            cap.tripped = true;
            socket.destroy();
            sink.close();
            return;
          }
        }
        sink.add(d);
      },
    ));
    return CappedSocket._(socket, cap, s);
  }

  final Socket _s;

  /// The byte budget.
  final ByteCap cap;

  @override
  Encoding get encoding => _s.encoding;
  @override
  set encoding(Encoding e) => _s.encoding = e;
  @override
  void add(List<int> data) => _s.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) => _s.addError(error, stackTrace);
  @override
  Future addStream(Stream<List<int>> stream) => _s.addStream(stream);
  @override
  Future close() => _s.close();
  @override
  Future get done => _s.done;
  @override
  Future flush() => _s.flush();
  @override
  void write(Object? object) => _s.write(object);
  @override
  void writeAll(Iterable objects, [String separator = '']) => _s.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _s.writeCharCode(charCode);
  @override
  void writeln([Object? object = '']) => _s.writeln(object);
  @override
  InternetAddress get address => _s.address;
  @override
  InternetAddress get remoteAddress => _s.remoteAddress;
  @override
  int get port => _s.port;
  @override
  int get remotePort => _s.remotePort;
  @override
  bool setOption(SocketOption option, bool enabled) => _s.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) => _s.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _s.setRawOption(option);
  @override
  void destroy() => _s.destroy();
}

/// Completes a server-side WebSocket upgrade over a [CappedSocket].
/// Mirrors what `WebSocketTransformer.upgrade` does (RFC 6455 handshake).
Future<WebSocket> upgradeCapped(HttpRequest req, ByteCap cap) async {
  final key = req.headers.value('sec-websocket-key');
  if (key == null) {
    req.response.statusCode = HttpStatus.badRequest;
    await req.response.close();
    throw const WebSocketException('missing Sec-WebSocket-Key');
  }
  final digest = await Sha1()
      .hash(ascii.encode('${key.trim()}258EAFA5-E914-47DA-95CA-C5AB0DC85B11'));
  final res = req.response
    ..statusCode = HttpStatus.switchingProtocols
    ..headers.set(HttpHeaders.connectionHeader, 'Upgrade')
    ..headers.set(HttpHeaders.upgradeHeader, 'websocket')
    ..headers.set('Sec-WebSocket-Accept', base64.encode(digest.bytes));
  res.headers.contentLength = 0;
  final socket = await res.detachSocket();
  return WebSocket.fromUpgradedSocket(CappedSocket(socket, cap), serverSide: true);
}
