import 'dart:typed_data';

/// All wire message kinds.
enum MessageType {
  hello,
  pairReq,
  pairOk,
  reject,
  caps,
  heartbeat,
  heartbeatAck,
  assign,
  result,
  cancel,
  consentChanged,
  leave,
  sensorStart,
  sensorStop,
  sensorData,
  members,
}

/// One framed protocol message.
class Envelope {
  /// Creates an envelope. [seq] is stamped by the sending connection.
  const Envelope({
    required this.type,
    required this.from,
    required this.ts,
    this.to,
    this.seq = 0,
    this.payload = const {},
    this.binary,
  });

  /// Message kind.
  final MessageType type;

  /// Sender node id.
  final String from;

  /// Optional recipient node id.
  final String? to;

  /// Per-connection strictly increasing sequence number.
  final int seq;

  /// Send time, ms since epoch.
  final int ts;

  /// JSON payload.
  final Map<String, dynamic> payload;

  /// Optional raw bytes carried alongside the JSON header.
  final Uint8List? binary;

  /// Copy with a different [seq].
  Envelope withSeq(int seq) => Envelope(
        type: type,
        from: from,
        to: to,
        seq: seq,
        ts: ts,
        payload: payload,
        binary: binary,
      );

  /// Header (everything except [binary]) as JSON.
  Map<String, dynamic> toHeaderJson() => {
        'type': type.name,
        'from': from,
        if (to != null) 'to': to,
        'seq': seq,
        'ts': ts,
        'payload': payload,
      };

  /// Parses a header produced by [toHeaderJson]; throws [FormatException].
  factory Envelope.fromHeaderJson(Map<String, dynamic> j, {Uint8List? binary}) {
    final typeName = j['type'];
    final type = MessageType.values.where((t) => t.name == typeName);
    if (type.isEmpty || j['from'] is! String || j['seq'] is! int) {
      throw const FormatException('bad envelope');
    }
    final payload = j['payload'];
    return Envelope(
      type: type.first,
      from: j['from'] as String,
      to: j['to'] as String?,
      seq: j['seq'] as int,
      ts: (j['ts'] as num?)?.toInt() ?? 0,
      payload: payload is Map ? payload.cast<String, dynamic>() : const {},
      binary: binary,
    );
  }
}
