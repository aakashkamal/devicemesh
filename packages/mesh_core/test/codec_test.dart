import 'dart:typed_data';

import 'package:mesh_core/mesh_core.dart';
import 'package:test/test.dart';

void main() {
  const codec = PlainCodec();
  final base = Envelope(
      type: MessageType.assign,
      from: 'a',
      to: 'b',
      seq: 7,
      ts: 123456,
      payload: {'x': 1, 'y': [1, 2]});

  test('JSON frame roundtrip', () {
    final frame = codec.encode(base);
    expect(frame, isA<String>());
    final d = codec.decode(frame);
    expect(d.type, MessageType.assign);
    expect(d.from, 'a');
    expect(d.to, 'b');
    expect(d.seq, 7);
    expect(d.ts, 123456);
    expect(d.payload, {'x': 1, 'y': [1, 2]});
    expect(d.binary, isNull);
  });

  test('binary frame roundtrip', () {
    final bin = Uint8List.fromList(List.generate(1000, (i) => i % 256));
    final e = Envelope(
        type: MessageType.result,
        from: 'a',
        seq: 1,
        ts: 1,
        payload: {'k': 'é'},
        binary: bin);
    final frame = codec.encode(e);
    expect(frame, isA<Uint8List>());
    final d = codec.decode(frame);
    expect(d.binary, bin);
    expect(d.payload['k'], 'é');
  });

  test('malformed frames throw FormatException', () {
    expect(() => codec.decode('nope'), throwsFormatException);
    expect(() => codec.decode(Uint8List.fromList([0, 0, 1, 0, 1])),
        throwsFormatException);
  });

  test('ReplayGuard rejects replay and out-of-order', () {
    final g = ReplayGuard();
    expect(g.accept('p', 1), isTrue);
    expect(g.accept('p', 2), isTrue);
    expect(g.accept('p', 2), isFalse);
    expect(g.accept('p', 1), isFalse);
    expect(g.accept('p', 5), isTrue);
    expect(g.accept('q', 1), isTrue);
  });
}
