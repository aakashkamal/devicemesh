import 'dart:typed_data';

/// Pure pixel/geometry helpers shared by detection, display and tests.

int _clamp8(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);

/// NV21 (Y plane then interleaved VU) to packed RGB (w*h*3).
Uint8List nv21ToRgb(Uint8List nv, int w, int h) {
  final out = Uint8List(w * h * 3);
  final fs = w * h;
  var o = 0;
  for (var y = 0; y < h; y++) {
    final row = fs + (y >> 1) * w;
    for (var x = 0; x < w; x++) {
      final yy = nv[y * w + x];
      final i = row + (x & ~1);
      final v = nv[i] - 128, u = nv[i + 1] - 128;
      out[o++] = _clamp8(yy + ((1436 * v) >> 10));
      out[o++] = _clamp8(yy - ((352 * u + 731 * v) >> 10));
      out[o++] = _clamp8(yy + ((1814 * u) >> 10));
    }
  }
  return out;
}

/// Size of the upright frame after rotating a w*h frame by [rotation].
(int, int) uprightSize(int w, int h, int rotation) =>
    (rotation == 90 || rotation == 270) ? (h, w) : (w, h);

/// Rotates packed pixels clockwise by [rotation] (0/90/180/270).
/// [ch] is channels per pixel (3 = RGB, 4 = RGBA).
Uint8List rotatePixels(Uint8List src, int w, int h, int rotation, int ch) {
  if (rotation % 360 == 0) return src;
  final (uw, uh) = uprightSize(w, h, rotation);
  final out = Uint8List(uw * uh * ch);
  for (var uy = 0; uy < uh; uy++) {
    for (var ux = 0; ux < uw; ux++) {
      final (sx, sy) = switch (rotation) {
        90 => (uy, h - 1 - ux),
        180 => (w - 1 - ux, h - 1 - uy),
        _ => (w - 1 - uy, ux),
      };
      final si = (sy * w + sx) * ch, di = (uy * uw + ux) * ch;
      for (var c = 0; c < ch; c++) {
        out[di + c] = src[si + c];
      }
    }
  }
  return out;
}

/// NV21 to upright RGBA for display.
Uint8List nv21ToRgba(Uint8List nv, int w, int h, int rotation) {
  final rgb = nv21ToRgb(nv, w, h);
  final rgba = Uint8List(w * h * 4);
  for (var i = 0, j = 0, k = 0; i < w * h; i++) {
    rgba[k++] = rgb[j++];
    rgba[k++] = rgb[j++];
    rgba[k++] = rgb[j++];
    rgba[k++] = 255;
  }
  return rotatePixels(rgba, w, h, rotation, 4);
}

/// Geometry of fitting a [w]x[h] frame inside a [size] square.
class Letterbox {
  Letterbox(int w, int h, this.size)
      : scale = (size / w < size / h) ? size / w : size / h {
    nw = (w * scale).round().clamp(1, size);
    nh = (h * scale).round().clamp(1, size);
    ox = (size - nw) ~/ 2;
    oy = (size - nh) ~/ 2;
  }
  final int size;
  final double scale;
  late final int nw, nh, ox, oy;

  /// Normalised box in letterboxed space to normalised box in the frame.
  List<double> unmap(double x0, double y0, double x1, double y1) {
    double fx(double v) => ((v * size - ox) / nw).clamp(0.0, 1.0);
    double fy(double v) => ((v * size - oy) / nh).clamp(0.0, 1.0);
    return [fx(x0), fy(y0), fx(x1), fy(y1)];
  }
}

/// Rotates [rgb] upright then letterboxes into [size]x[size] RGB (pad = 0).
Uint8List letterboxRgb(Uint8List rgb, int w, int h, int rotation, int size) {
  final up = rotatePixels(rgb, w, h, rotation, 3);
  final (uw, uh) = uprightSize(w, h, rotation);
  final lb = Letterbox(uw, uh, size);
  final out = Uint8List(size * size * 3);
  for (var dy = 0; dy < lb.nh; dy++) {
    final sy = (dy * uh ~/ lb.nh).clamp(0, uh - 1);
    for (var dx = 0; dx < lb.nw; dx++) {
      final sx = (dx * uw ~/ lb.nw).clamp(0, uw - 1);
      final si = (sy * uw + sx) * 3;
      final di = ((dy + lb.oy) * size + dx + lb.ox) * 3;
      out[di] = up[si];
      out[di + 1] = up[si + 1];
      out[di + 2] = up[si + 2];
    }
  }
  return out;
}

/// Little-endian Int16 PCM to floats in [-1, 1].
Float32List pcm16ToFloat(Uint8List bytes) {
  final n = bytes.length ~/ 2;
  final bd = ByteData.sublistView(bytes);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}

/// Converts iOS camera frames (NV12: Y plane, then interleaved Cb,Cr) to
/// tightly packed NV21 (Y, then interleaved Cr,Cb) so the rest of the
/// pipeline handles both platforms the same. Strides drop any row padding.
Uint8List nv12ToNv21(
    Uint8List y, int yStride, Uint8List uv, int uvStride, int w, int h) {
  final out = Uint8List(w * h + 2 * (w ~/ 2) * (h ~/ 2));
  for (var r = 0; r < h; r++) {
    out.setRange(r * w, r * w + w, y, r * yStride);
  }
  var o = w * h;
  for (var r = 0; r < h ~/ 2; r++) {
    final base = r * uvStride;
    for (var c = 0; c < w ~/ 2; c++) {
      out[o++] = uv[base + 2 * c + 1]; // Cr (V)
      out[o++] = uv[base + 2 * c]; // Cb (U)
    }
  }
  return out;
}

/// Converts YUV_420_888 planes (with row and pixel strides) to tightly packed
/// NV21, for Android devices that ignore the NV21 stream request.
Uint8List yuv420ToNv21(Uint8List y, int yStride, Uint8List u, Uint8List v,
    int uvStride, int uvPixelStride, int w, int h) {
  final out = Uint8List(w * h + 2 * (w ~/ 2) * (h ~/ 2));
  for (var r = 0; r < h; r++) {
    out.setRange(r * w, r * w + w, y, r * yStride);
  }
  var o = w * h;
  for (var r = 0; r < h ~/ 2; r++) {
    for (var c = 0; c < w ~/ 2; c++) {
      final i = r * uvStride + c * uvPixelStride;
      out[o++] = v[i];
      out[o++] = u[i];
    }
  }
  return out;
}
