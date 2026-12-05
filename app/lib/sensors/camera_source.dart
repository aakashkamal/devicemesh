import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:mesh_core/mesh_core.dart';
import 'package:permission_handler/permission_handler.dart';

import '../ml/image_utils.dart';
import '../services/app_background.dart';

/// Camera frames as NV21 (iOS NV12 is converted), throttled to params['fps'].
/// params['lens'] = 'front' picks the selfie camera; anything else the back one.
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
        final want = params['lens'] == 'front'
            ? CameraLensDirection.front
            : CameraLensDirection.back;
        // A phone without the wanted lens still streams from the other one.
        final cam = cams.firstWhere((c) => c.lensDirection == want,
            orElse: () => cams.first);
        final c = controller = CameraController(cam, ResolutionPreset.low,
            enableAudio: false,
            // Android can deliver NV21 directly; iOS only offers NV12 / BGRA.
            imageFormatGroup:
                Platform.isIOS ? ImageFormatGroup.yuv420 : ImageFormatGroup.nv21);
        await c.initialize();
        // The app is portrait-only, so the screen rotation is fixed for the
        // whole stream.
        final screenDeg = Platform.isIOS ? 0 : await displayRotationDegrees();
        // iOS rotates stream frames to the device orientation itself (and
        // still reports sensorOrientation 90), so pin it to portrait to keep
        // frames upright and stable when the phone is tilted.
        if (Platform.isIOS) {
          try {
            await c.lockCaptureOrientation(DeviceOrientation.portraitUp);
          } catch (_) {}
        }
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
                : _toNv21(img);
          }
          out.add(SensorFrame(bytes, ts: now, params: {
            'w': w,
            'h': h,
            'rotation': frameRotation(
                isIOS: Platform.isIOS,
                sensorOrientation: cam.sensorOrientation,
                screenRotation: screenDeg,
                front: cam.lensDirection == CameraLensDirection.front,
                w: w,
                h: h),
            'format': 'nv21',
          }));
        });
      } catch (e) {
        if (!out.isClosed) out.addError(e);
      }
    }();
    return out.stream;
  }

  /// Fallback for a device that ignores the NV21 request and sends
  /// YUV_420_888 planes (strided, possibly interleaved chroma).
  Uint8List _toNv21(CameraImage img) {
    final y = img.planes[0], u = img.planes[1], v = img.planes[2];
    return yuv420ToNv21(y.bytes, y.bytesPerRow, u.bytes, v.bytes,
        u.bytesPerRow, u.bytesPerPixel ?? 1, img.width, img.height);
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

/// Clockwise rotation that makes a stream frame upright in the portrait UI.
/// Android delivers sensor-native frames: the sensor angle is relative to the
/// device's natural orientation, so the screen's own rotation from natural
/// ([screenRotation], 90/270 on landscape-natural tablets, 0 on phones) is
/// taken off for the back camera and added for the (unmirrored) front one.
/// iOS delivers frames already rotated to the (locked) capture orientation,
/// so a portrait frame needs none; a landscape one means the lock did not take.
int frameRotation(
    {required bool isIOS,
    required int sensorOrientation,
    required int w,
    required int h,
    int screenRotation = 0,
    bool front = false}) {
  if (isIOS) return w > h ? 90 : 0;
  final r = front ? sensorOrientation + screenRotation : sensorOrientation - screenRotation;
  return (r % 360 + 360) % 360;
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
