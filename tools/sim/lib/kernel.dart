import 'dart:typed_data';

/// Real CPU work: 3x3 convolution over a synthetic 320x240 grayscale image.
class ConvKernel {
  /// Creates the kernel with a deterministic image.
  ConvKernel() {
    for (var i = 0; i < _a.length; i++) {
      _a[i] = (i * 31 + (i >> 7) * 17) & 0xFF;
    }
  }

  static const w = 320, h = 240;
  final _a = Uint8List(w * h);
  final _b = Uint8List(w * h);

  /// Runs [iterations] passes; returns a checksum.
  int run(int iterations) {
    var src = _a, dst = _b;
    for (var it = 0; it < iterations; it++) {
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          final i = y * w + x;
          final v = src[i - w - 1] + 2 * src[i - w] + src[i - w + 1] -
              src[i + w - 1] - 2 * src[i + w] - src[i + w + 1] +
              src[i - 1] * 2 - src[i + 1] * 2 + src[i];
          dst[i] = v < 0 ? 0 : (v > 255 ? 255 : v);
        }
      }
      final t = src;
      src = dst;
      dst = t;
    }
    var sum = 0;
    for (var i = 0; i < src.length; i += 97) {
      sum += src[i];
    }
    return sum;
  }
}

/// Passes per task for a node of relative [speed].
int iterationsFor(double speed) => (30 / speed).round().clamp(1, 400);
