import 'dart:async';
import 'dart:typed_data';

import 'package:mesh_core/mesh_core.dart';
import 'package:record/record.dart';

/// PCM16 mono 16 kHz, windows of 15600 samples every ~1 s.
class MicSource implements SensorSource {
  static const window = 15600, hop = 16000;
  AudioRecorder? _rec;
  StreamSubscription<Uint8List>? _sub;
  StreamController<SensorFrame>? _out;

  /// 0..1 recent input level for the worker UI.
  static final level = StreamController<double>.broadcast();

  @override
  Stream<SensorFrame> start(Map<String, dynamic> params) {
    final out = _out = StreamController<SensorFrame>();
    () async {
      try {
        final rec = _rec = AudioRecorder();
        if (!await rec.hasPermission()) throw StateError('permission');
        final s = await rec.startStream(const RecordConfig(
            encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1));
        final buf = BytesBuilder(copy: false);
        var sinceEmit = 0;
        _sub = s.listen((chunk) {
          buf.add(chunk);
          sinceEmit += chunk.length ~/ 2;
          final cd = ByteData.sublistView(chunk);
          var peak = 0;
          for (var i = 0; i + 1 < chunk.length; i += 2) {
            final v = cd.getInt16(i, Endian.little).abs();
            if (v > peak) peak = v;
          }
          level.add((peak / 32768).clamp(0.0, 1.0));
          if (sinceEmit >= hop && buf.length >= window * 2) {
            final all = buf.takeBytes();
            final tail = Uint8List.sublistView(all, all.length - window * 2);
            buf.add(tail);
            sinceEmit = 0;
            out.add(SensorFrame(Uint8List.fromList(tail),
                ts: DateTime.now().millisecondsSinceEpoch, params: {'sr': 16000}));
          }
        }, onError: out.addError);
      } catch (e) {
        if (!out.isClosed) out.addError(e);
      }
    }();
    return out.stream;
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    try {
      await _rec?.stop();
      await _rec?.dispose();
    } catch (_) {}
    _rec = null;
    await _out?.close();
  }
}
