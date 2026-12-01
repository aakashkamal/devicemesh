import 'dart:typed_data';

import 'package:devicemesh/services/bench_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('NV21 frame encodes to an upright, decodable JPEG', () {
    const w = 64, h = 48;
    final nv = Uint8List(w * h * 3 ~/ 2)..fillRange(0, w * h, 200)..fillRange(w * h, w * h * 3 ~/ 2, 128);
    final jpg = nv21ToJpegArgs(<Object>[nv, w, h, 90]);
    final im = img.decodeJpg(jpg)!;
    expect(im.width, h); // rotated 90° -> portrait
    expect(im.height, w);
    expect(jpg.length, lessThan(nv.length));
    final p = im.getPixel(10, 10);
    expect(p.r, closeTo(200, 12));
  });
}
