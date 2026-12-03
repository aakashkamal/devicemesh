import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:mesh_core/mesh_core.dart';
import 'package:permission_handler/permission_handler.dart';

import '../ml/image_utils.dart';

/// Back camera frames as NV21 (iOS NV12 is converted), throttled to params['fps'].
class CameraSource implements SensorSource {
  CameraController? controller;
  StreamController<SensorFrame>? _out;

  /// Preview consumers (worker screen) listen to this.
  static final active = _Notifier();

  @override
  Stream<SensorFrame> start(Map<String, dynamic> params) {
    final fps = ((params['fps'] as num?)?.toInt() ?? 8).clamp(1, 30);
    final out = _out = StreamController<SensorFrame>();
    () async {
      try {
        if (!await Permission.camera.isGranted) {
          throw StateError('permission');
        }
        final cams = await availableCameras();
        final cam = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back,
            orElse: () => cams.first);
        final c = controller = CameraController(cam, ResolutionPreset.low,
            enableAudio: false,
            // Android can deliver NV21 directly; iOS only offers NV12 / BGRA.
            imageFormatGroup:
                Platform.isIOS ? ImageFormatGroup.yuv420 : ImageFormatGroup.nv21);
        await c.initialize();
        active.value = c;
        var last = 0;
        final gap = 1000 ~/ fps;
        await c.startImageStream((img) {
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - last < gap || out.isClosed) return;
          last = now;
          final w = img.width, h = img.height;
          final Uint8List bytes;
          if (Platform.isIOS && img.planes.length == 2) {
            final p0 = img.planes[0], p1 = img.planes[1];
            bytes = nv12ToNv21(
                p0.bytes, p0.bytesPerRow, p1.bytes, p1.bytesPerRow, w, h);
          } else {
            bytes = img.planes.length == 1
                ? Uint8List.fromList(img.planes[0].bytes)
                : _pack(img);
          }
          out.add(SensorFrame(bytes, ts: now, params: {
            'w': w,
            'h': h,
            'rotation': cam.sensorOrientation,
            'format': 'nv21',
          }));
        });
      } catch (e) {
        if (!out.isClosed) out.addError(e);
      }
    }();
    return out.stream;
  }

  Uint8List _pack(CameraImage img) {
    final b = BytesBuilder(copy: false);
    for (final p in img.planes) {
      b.add(p.bytes);
    }
    return b.toBytes();
  }

  @override
  Future<void> stop() async {
    final c = controller;
    controller = null;
    active.value = null;
    try {
      if (c != null && c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c?.dispose();
    await _out?.close();
  }
}

class _Notifier {
  CameraController? _v;
  final _c = StreamController<CameraController?>.broadcast();
  Stream<CameraController?> get stream => _c.stream;
  CameraController? get value => _v;
  set value(CameraController? v) {
    _v = v;
    _c.add(v);
  }
}
