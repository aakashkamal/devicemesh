import 'dart:io';
import 'dart:typed_data';

import 'package:devicemesh/ml/image_utils.dart';
import 'package:devicemesh/ml/labels.dart';
import 'package:devicemesh/ml/models.dart';
import 'package:devicemesh/sensors/camera_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('NV21 known pixels', () {
    // 2x2: all pixels gray (Y=128, V=U=128) then pure-red-ish.
    final gray = Uint8List.fromList([128, 128, 128, 128, 128, 128]);
    final rgb = nv21ToRgb(gray, 2, 2);
    expect(rgb.sublist(0, 3), [128, 128, 128]);
    final red = Uint8List.fromList([76, 76, 76, 76, 255, 84]); // V=255, U=84
    final r = nv21ToRgb(red, 2, 2);
    expect(r[0], greaterThan(245));
    expect(r[1], lessThan(10));
    expect(r[2], lessThan(10));
    final white = Uint8List.fromList([255, 255, 255, 255, 128, 128]);
    expect(nv21ToRgb(white, 2, 2).sublist(0, 3), [255, 255, 255]);
  });

  test('iOS NV12 with row padding becomes packed NV21', () {
    // 4x2 frame, Y stride 6 (2 padding bytes), UV stride 6.
    final y = Uint8List.fromList([1, 2, 3, 4, 0, 0, 5, 6, 7, 8, 0, 0]);
    // One UV row: (Cb,Cr) pairs (10,20) (30,40), then padding.
    final uv = Uint8List.fromList([10, 20, 30, 40, 0, 0]);
    expect(nv12ToNv21(y, 6, uv, 6, 4, 2),
        [1, 2, 3, 4, 5, 6, 7, 8, 20, 10, 40, 30]);
  });

  test('Android YUV_420_888 with pixel stride 2 becomes packed NV21', () {
    // 4x2 frame, Y stride 6; U/V planes share an interleaved buffer layout
    // (pixel stride 2, row stride 6) as on most Android devices.
    final y = Uint8List.fromList([1, 2, 3, 4, 0, 0, 5, 6, 7, 8, 0, 0]);
    final u = Uint8List.fromList([10, 0, 30, 0, 0, 0]);
    final v = Uint8List.fromList([20, 0, 40, 0, 0, 0]);
    expect(yuv420ToNv21(y, 6, u, v, 6, 2, 4, 2),
        [1, 2, 3, 4, 5, 6, 7, 8, 20, 10, 40, 30]);
    // Planar chroma (pixel stride 1).
    expect(
        yuv420ToNv21(y, 6, Uint8List.fromList([10, 30]),
            Uint8List.fromList([20, 40]), 2, 1, 4, 2),
        [1, 2, 3, 4, 5, 6, 7, 8, 20, 10, 40, 30]);
  });

  test('camera frame rotation per platform', () {
    expect(frameRotation(isIOS: false, sensorOrientation: 90, w: 320, h: 240),
        90);
    expect(frameRotation(isIOS: false, sensorOrientation: 270, w: 320, h: 240),
        270);
    // iOS: frames come pre-rotated to portrait even though the plugin
    // reports sensorOrientation 90.
    expect(frameRotation(isIOS: true, sensorOrientation: 90, w: 288, h: 352),
        0);
    expect(frameRotation(isIOS: true, sensorOrientation: 90, w: 352, h: 288),
        90);
  });

  test('camera frame rotation on landscape-natural tablets (portrait UI)', () {
    // Phones: screen rotation 0, unchanged.
    expect(
        frameRotation(
            isIOS: false, sensorOrientation: 270, w: 320, h: 240, front: true),
        270);
    // Tablet whose screen is turned 90 from natural: back camera loses it,
    // the unmirrored front camera gains it.
    expect(
        frameRotation(
            isIOS: false, sensorOrientation: 0, w: 320, h: 240, screenRotation: 90),
        270);
    expect(
        frameRotation(
            isIOS: false,
            sensorOrientation: 0,
            w: 320,
            h: 240,
            screenRotation: 90,
            front: true),
        90);
    expect(
        frameRotation(
            isIOS: false, sensorOrientation: 90, w: 320, h: 240, screenRotation: 270),
        180);
  });

  test('rotation maps pixels clockwise', () {
    // 2x1 RGB: [A][B] rotated 90 cw -> 1x2 column [A] over [B].
    final px = Uint8List.fromList([1, 1, 1, 2, 2, 2]);
    final r = rotatePixels(px, 2, 1, 90, 3);
    expect(r, [1, 1, 1, 2, 2, 2]);
    final r180 = rotatePixels(px, 2, 1, 180, 3);
    expect(r180, [2, 2, 2, 1, 1, 1]);
    expect(uprightSize(640, 480, 90), (480, 640));
  });

  test('letterbox and box un-mapping', () {
    final lb = Letterbox(640, 480, 320); // scale .5 -> 320x240, oy 40
    expect((lb.nw, lb.nh, lb.ox, lb.oy), (320, 240, 0, 40));
    // full letterbox content box maps to the full frame
    final b = lb.unmap(0, 40 / 320, 1, 280 / 320);
    expect(b[0], closeTo(0, 1e-9));
    expect(b[1], closeTo(0, 1e-9));
    expect(b[2], closeTo(1, 1e-9));
    expect(b[3], closeTo(1, 1e-9));
    // centre stays centre; padding clamps
    final c = lb.unmap(0.25, 0.5, 0.75, 0.5);
    expect(c[0], closeTo(0.25, 1e-9));
    expect(c[1], closeTo(0.5, 1e-9));
    expect(lb.unmap(0, 0, 1, 1)[1], 0);
    final tall = Letterbox(480, 640, 320); // pillarbox, ox 40
    expect(tall.ox, 40);
    expect(tall.unmap(40 / 320, 0, 280 / 320, 1)[0], closeTo(0, 1e-9));
  });

  test('letterboxRgb pads and places content', () {
    final rgb = Uint8List.fromList(List.filled(4 * 2 * 3, 200));
    final out = letterboxRgb(rgb, 4, 2, 0, 8); // 8x4 content at oy 2
    expect(out[0], 0); // pad
    expect(out[(2 * 8 + 0) * 3], 200);
    expect(out[(6 * 8) * 3], 0);
  });

  test('PCM16 to float', () {
    final b = ByteData(6)
      ..setInt16(0, 0, Endian.little)
      ..setInt16(2, 16384, Endian.little)
      ..setInt16(4, -32768, Endian.little);
    final f = pcm16ToFloat(b.buffer.asUint8List());
    expect(f[0], 0);
    expect(f[1], 0.5);
    expect(f[2], -1.0);
  });

  test('label files', () {
    final coco = parseLabels(File('assets/models/coco_labels.txt').readAsStringSync());
    expect(coco.length, 90);
    expect(coco.where((l) => l != '???').length, 80);
    expect(coco.first, 'person');
    final yam = parseLabels(File('assets/models/yamnet_labels.txt').readAsStringSync());
    expect(yam.length, 521);
    expect(yam.first, 'Speech');
  });

  test('topLabels threshold and order', () {
    final s = List<double>.filled(5, 0.01)..[3] = 0.7..[1] = 0.2..[4] = 0.1;
    final t = topLabels(s, ['a', 'b', 'c', 'd', 'e']);
    expect(t.map((e) => e['label']), ['d', 'b']);
  });
}
