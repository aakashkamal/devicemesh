// Generates app/assets/icon/icon.png and icon_fg.png. Run: dart run tool/gen_icon.dart
import 'dart:io';
import 'dart:math' as math;
import 'package:image/image.dart' as img;

const int S = 1024, K = 4; // supersample factor
final espresso = img.ColorRgba8(0x2B, 0x1A, 0x10, 255);
final latte = img.ColorRgba8(0xE8, 0xD5, 0xBE, 255);

void drawMesh(img.Image im, double scale) {
  final c = S * K / 2;
  final r = S * K * 0.28 * scale; // orbit radius
  final pts = <List<double>>[];
  for (var i = 0; i < 4; i++) {
    final a = math.pi / 4 + i * math.pi / 2;
    pts.add([c + r * math.cos(a), c + r * math.sin(a)]);
  }
  final lw = (S * K * 0.012 * scale).round().clamp(2, 999);
  final line = img.ColorRgba8(0xE8, 0xD5, 0xBE, 255);
  for (final p in pts) {
    img.drawLine(im,
        x1: c.round(), y1: c.round(), x2: p[0].round(), y2: p[1].round(),
        color: line, thickness: lw, antialias: true);
  }
  for (var i = 0; i < 4; i++) {
    final a = pts[i], b = pts[(i + 1) % 4];
    img.drawLine(im,
        x1: a[0].round(), y1: a[1].round(), x2: b[0].round(), y2: b[1].round(),
        color: line, thickness: lw, antialias: true);
  }
  for (final p in pts) {
    img.fillCircle(im, x: p[0].round(), y: p[1].round(), radius: (S * K * 0.055 * scale).round(), color: latte, antialias: true);
  }
  img.fillCircle(im, x: c.round(), y: c.round(), radius: (S * K * 0.085 * scale).round(), color: latte, antialias: true);
}

void save(img.Image big, String path) {
  final out = img.copyResize(big, width: S, height: S, interpolation: img.Interpolation.average);
  File(path).writeAsBytesSync(img.encodePng(out));
}

void main() {
  // Full icon: rounded espresso square.
  final a = img.Image(width: S * K, height: S * K, numChannels: 4);
  img.fillRect(a, x1: 0, y1: 0, x2: S * K, y2: S * K, color: img.ColorRgba8(0, 0, 0, 0));
  img.fillRect(a, x1: 0, y1: 0, x2: S * K - 1, y2: S * K - 1, color: espresso, radius: S * K * 0.22);
  drawMesh(a, 1.0);
  save(a, 'assets/icon/icon.png');
  // Adaptive foreground: transparent, content inside the central 66% safe zone.
  final b = img.Image(width: S * K, height: S * K, numChannels: 4);
  img.fillRect(b, x1: 0, y1: 0, x2: S * K, y2: S * K, color: img.ColorRgba8(0, 0, 0, 0));
  drawMesh(b, 0.9);
  save(b, 'assets/icon/icon_fg.png');
}
