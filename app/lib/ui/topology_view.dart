import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:mesh_core/mesh_core.dart';

import '../services/models.dart';
import '../services/providers.dart';
import '../theme/tokens.dart';
import 'motion.dart';

/// Where orbs sit for a given box. Shared by painter and hit testing.
class TopoGeometry {
  TopoGeometry(Size size, int n, {bool demo = false}) {
    final empty = n == 0 && !demo;
    final k = (math.min(size.width, size.height) / 2 / 165).clamp(0.78, 1.0);
    coordR = (demo ? 34 : 38) * (demo ? 1.0 : k);
    workerR = (demo ? 30 : 32) * (demo ? 1.0 : k);
    center = Offset(size.width / 2, size.height * (empty ? 0.38 : 0.5));
    final labelRoom = demo ? 6.0 : 40.0;
    ringR = math.max(
        coordR + workerR + 16,
        math.min(size.width / 2 - workerR - 10,
            size.height / 2 - workerR - labelRoom));
    final start =
        n.isEven ? -math.pi / 2 + math.pi / math.max(n, 1) : -math.pi / 2;
    for (var i = 0; i < n; i++) {
      var a = start + 2 * math.pi * i / n;
      var r = ringR;
      if (demo) {
        a += i.isEven ? 0.18 : -0.12;
        r = ringR * (i.isEven ? 1.0 : 0.82);
      }
      positions.add(center + Offset(math.cos(a), math.sin(a)) * r);
    }
  }
  late final double coordR, workerR, ringR;
  late final Offset center;
  final List<Offset> positions = [];
}

List<NodeView> demoNodes() => [
      for (var i = 0; i < 4; i++)
        NodeView(
            id: 'demo$i',
            name: '',
            caps: const Capabilities(),
            consent: const Consent(),
            status: NodeLive.alive),
    ];

/// Topology hero: coordinator in the middle, workers on a ring, live packets.
class TopologyView extends ConsumerStatefulWidget {
  const TopologyView({
    super.key,
    required this.nodes,
    this.onTapNode,
    this.demo = false,
    this.coordinatorLabel = 'You',
  });

  final List<NodeView> nodes;
  final ValueChanged<NodeView>? onTapNode;
  final bool demo;
  final String coordinatorLabel;

  @override
  ConsumerState<TopologyView> createState() => _TopologyViewState();
}

class _TopologyViewState extends ConsumerState<TopologyView>
    with SingleTickerProviderStateMixin {
  final _time = ValueNotifier<int>(0);
  Ticker? _ticker;
  Size _size = Size.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fixed = ref.read(topologyClockProvider);
    final frozen = fixed != null || reduceMotion(context);
    if (frozen) {
      _ticker?.stop();
      _time.value = fixed ?? MeshClock.nowMs;
    } else {
      _ticker ??= createTicker((_) => _time.value = MeshClock.nowMs);
      if (!_ticker!.isActive) _ticker!.start();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _time.dispose();
    super.dispose();
  }

  /// More nodes than this do not fit around the ring legibly; online ones are
  /// drawn first and the rest are summarised as "+N more".
  static const maxShown = 12;

  List<NodeView> get _shown {
    final all = widget.nodes;
    if (all.length <= maxShown) return all;
    return [...all.where((n) => n.alive), ...all.where((n) => !n.alive)]
        .take(maxShown)
        .toList();
  }

  void _tap(Offset p) {
    final shown = _shown;
    final g = TopoGeometry(_size, shown.length, demo: widget.demo);
    for (var i = 0; i < g.positions.length; i++) {
      if ((g.positions[i] - p).distance <= g.workerR + 14) {
        HapticFeedback.selectionClick();
        widget.onTapNode?.call(shown[i]);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bus = ref.watch(packetBusProvider);
    final off = widget.nodes.where((n) => !n.alive).length;
    return Semantics(
      label: widget.demo
          ? 'Mesh illustration'
          : '${widget.nodes.length} nodes, $off offline',
      child: LayoutBuilder(builder: (context, c) {
        _size = c.biggest;
        final shown = _shown;
        final hidden = widget.nodes.length - shown.length;
        final paint = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tap(d.localPosition),
          child: CustomPaint(
            size: c.biggest,
            painter: TopologyPainter(
              nodes: shown,
              bus: bus,
              time: _time,
              demo: widget.demo,
              label: widget.coordinatorLabel,
              frozen: ref.read(topologyClockProvider) != null ||
                  reduceMotion(context),
            ),
          ),
        );
        if (hidden <= 0) return paint;
        return Stack(children: [
          paint,
          Positioned(
            left: 0,
            right: 0,
            bottom: 4,
            child: IgnorePointer(
              child: Text('+$hidden more · see Nodes',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600, color: C.ink2)),
            ),
          ),
        ]);
      }),
    );
  }
}

double _easeInOutSine(double t) => -(math.cos(math.pi * t) - 1) / 2;

class TopologyPainter extends CustomPainter {
  TopologyPainter({
    required this.nodes,
    required this.bus,
    required this.time,
    required this.demo,
    required this.label,
    required this.frozen,
  }) : super(repaint: time);

  final List<NodeView> nodes;
  final PacketBus bus;
  final ValueNotifier<int> time;
  final bool demo, frozen;
  final String label;

  TextPainter _tp(String s, double size, FontWeight w, Color c,
      {String family = 'Inter'}) {
    return TextPainter(
      text: TextSpan(
          text: s,
          style: TextStyle(
              fontFamily: family,
              fontSize: size,
              fontWeight: w,
              color: c,
              fontFeatures: const [FontFeature.tabularFigures()])),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 90);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final now = time.value;
    final g = TopoGeometry(size, nodes.length, demo: demo);
    final center = g.center;

    // Faint ring guide.
    if (!demo && nodes.isNotEmpty) {
      canvas.drawCircle(
          center,
          g.ringR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = C.ink.withValues(alpha: 0.05));
    }

    // Empty: pulsing coordinator.
    if (nodes.isEmpty && !demo) {
      final t = frozen ? 0.35 : (now % 2400) / 2400;
      for (var k = 0; k < 2; k++) {
        final p = (t + k * 0.5) % 1.0;
        canvas.drawCircle(
            center,
            g.coordR + 50 * p,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = C.accent.withValues(alpha: 0.9 * (1 - p)));
      }
    }

    // Edges.
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      final p = g.positions[i];
      final path = Path()..moveTo(center.dx, center.dy);
      final dead = !n.alive;
      if (dead) {
        final d = p - center;
        final len = d.distance;
        final u = d / len;
        for (double s = g.coordR; s < len - g.workerR; s += 9) {
          final e = math.min(s + 4.5, len - g.workerR);
          path
            ..moveTo(center.dx + u.dx * s, center.dy + u.dy * s)
            ..lineTo(center.dx + u.dx * e, center.dy + u.dy * e);
        }
      } else {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = dead ? 1.4 : 1.2
            ..strokeCap = StrokeCap.round
            ..color = dead
                ? C.bad.withValues(alpha: 0.55)
                : C.ink.withValues(alpha: demo ? 0.16 : 0.2));
    }

    // Orbs.
    for (var i = 0; i < nodes.length; i++) {
      _orb(canvas, g, i, now);
    }

    // Coordinator orb.
    final cs = demo ? 1.0 : 1 + 0.0175 * (1 - math.cos(2 * math.pi * (frozen ? 0.25 : now / 2400)));
    final cr = g.coordR * cs;
    canvas.drawCircle(center + const Offset(0, 6), cr,
        Paint()..color = const Color(0x33141414)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
    canvas.drawCircle(center, cr, Paint()..color = C.ink);
    canvas.drawCircle(
        center,
        cr - 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = C.accent);
    if (!demo) {
      final tp = _tp(label, 13, FontWeight.w600, Colors.white);
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
    }

    // Packets above orbs' edges but below nothing else.
    _packets(canvas, g, now);
  }

  void _orb(Canvas canvas, TopoGeometry g, int i, int now) {
    final n = nodes[i];
    final p = g.positions[i];
    final dead = !n.alive;
    final phase = (i * 0.37);
    final scale = dead
        ? 1.0
        : 1 + 0.0175 * (1 - math.cos(2 * math.pi * (frozen ? 0.25 : now / 2400 + phase)));
    final r = g.workerR * scale;
    final a = dead ? 0.3 : 1.0;

    final since = now - n.changedAtMs;
    if (dead && since >= 0 && since < 600 || (dead && frozen && since >= 0 && since < 700)) {
      final t = (since / 600).clamp(0.0, 1.0);
      canvas.drawCircle(
          p,
          r + 16 * t,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = C.bad.withValues(alpha: 0.8 * (1 - t)));
    }
    if (!dead && n.rejoined && since >= 0 && since < 900) {
      final t = since / 900;
      canvas.drawCircle(
          p,
          r + 26 * t,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = C.ok.withValues(alpha: 0.7 * (1 - t)));
    }

    canvas.drawCircle(p + const Offset(0, 4), r,
        Paint()..color = Color.fromRGBO(20, 20, 20, 0.10 * a)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
    final rect = Rect.fromCircle(center: p, radius: r);
    canvas.drawCircle(
        p,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.4, -0.5),
            colors: [
              Colors.white.withValues(alpha: 0.95 * a),
              Colors.white.withValues(alpha: 0.6 * a),
            ],
          ).createShader(rect));
    canvas.drawCircle(
        p,
        r - 0.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = dead ? 2 : 1.2
          ..color = dead ? C.bad : Colors.white.withValues(alpha: 0.95));

    if (demo) {
      const icons = [
        LucideIcons.smartphone,
        LucideIcons.camera,
        LucideIcons.mic,
        LucideIcons.cpu
      ];
      final ic = icons[i % icons.length];
      final tp = TextPainter(
        text: TextSpan(
            text: String.fromCharCode(ic.codePoint),
            style: TextStyle(
                fontFamily: ic.fontFamily,
                package: ic.fontPackage,
                fontSize: 20,
                color: C.ink2)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }
    if (!demo) {
      final tp = _tp(n.shortName, 11.5, FontWeight.w600, C.ink.withValues(alpha: dead ? 0.45 : 1));
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
      final low = !n.caps.charging && n.caps.batteryPct < 20;
      final sub = dead
          ? 'offline'
          : '${n.caps.batteryPct}% · ${n.score.toStringAsFixed(n.score >= 100 ? 0 : 1)}';
      final lp = _tp(sub, 10.5, FontWeight.w500,
          dead ? C.bad : (low ? C.warn : C.ink2));
      final above = p.dy < g.center.dy - 4;
      final ly = above ? p.dy - r - 6 - lp.height : p.dy + r + 6;
      lp.paint(canvas, Offset(p.dx - lp.width / 2, ly));
    }

    // Status dot at 45deg.
    if (!dead || true) {
      final d = p + Offset(math.cos(-math.pi / 4), math.sin(-math.pi / 4)) * (r - 3);
      final col = switch (n.status) {
        NodeLive.alive => C.ok,
        NodeLive.suspect => C.warn,
        _ => C.bad,
      };
      canvas.drawCircle(d, 6, Paint()..color = Colors.white.withValues(alpha: dead ? 0.5 : 1));
      canvas.drawCircle(d, 4, Paint()..color = col);
    }
  }

  /// One trip along an edge, in ms. The demo cycle is 4 trips long, matching
  /// the 2400 ms breathing of the orbs so motion reads as one rhythm.
  static const _tripMs = 600;
  static const _taskR = 4.0, _resultR = 3.0;

  void _packets(Canvas canvas, TopoGeometry g, int now) {
    final idx = {for (var i = 0; i < nodes.length; i++) nodes[i].id: i};
    final src = demo ? _demoPackets(now) : bus.packets;
    for (final pk in src) {
      final i = idx[pk.nodeId];
      if (i == null) continue;
      final age = now - pk.startMs;
      if (age < 0 || age > _tripMs) continue;
      final t = _easeInOutSine(age / _tripMs);
      final to = g.positions[i];
      final d = to - g.center;
      final len = d.distance;
      if (len <= 0) continue;
      final u = d / len;
      final r = pk.kind == PacketKind.complete ? _resultR : _taskR;
      // Ride the drawn (straight) edge and keep a constant gap from both orbs
      // so a dot never overlaps an orb's rim (the orbs breathe up to +3.5%).
      final a = g.coordR * 1.04 + r + 4;
      final b = len - (g.workerR * 1.04 + r + 4);
      if (b <= a) continue;
      double along(double s) => a + (b - a) * s;
      final s = pk.kind == PacketKind.assign ? t : 1 - t;
      final pos = g.center + u * along(s);
      // Fade in/out over the first and last 15% so dots emerge cleanly.
      final raw = age / _tripMs;
      final fade = (math.min(raw, 1 - raw) / 0.15).clamp(0.0, 1.0);
      switch (pk.kind) {
        case PacketKind.assign:
          _dot(canvas, pos, r, C.accent, fade, glow: true);
        case PacketKind.complete:
          _dot(canvas, pos, r, C.ink, fade);
        case PacketKind.requeue:
          canvas.drawCircle(
              pos,
              r + 1,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.6
                ..color = C.bad.withValues(alpha: 0.85 * fade));
      }
    }
  }

  /// Evenly staggered demo: the coordinator sends a task to each orb in turn
  /// (one per 600 ms around the ring); each orb "computes" for 300 ms and
  /// sends the result back. Same speed, spacing and size on every edge.
  List<TopoPacket> _demoPackets(int now) {
    const cycle = _tripMs * 4, compute = 300;
    final out = <TopoPacket>[];
    final k = now ~/ cycle;
    for (var j = k - 1; j <= k; j++) {
      for (var i = 0; i < nodes.length; i++) {
        final send = j * cycle + i * (cycle ~/ math.max(nodes.length, 1));
        out.add(TopoPacket(nodes[i].id, PacketKind.assign, send));
        out.add(TopoPacket(nodes[i].id, PacketKind.complete, send + _tripMs + compute));
      }
    }
    return out;
  }

  void _dot(Canvas canvas, Offset p, double r, Color c, double alpha,
      {bool glow = false}) {
    if (alpha <= 0) return;
    if (glow) {
      canvas.drawCircle(
          p,
          r + 2.5,
          Paint()
            ..color = c.withValues(alpha: 0.28 * alpha)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    }
    canvas.drawCircle(p, r, Paint()..color = c.withValues(alpha: alpha));
  }

  @override
  bool shouldRepaint(TopologyPainter o) =>
      o.nodes != nodes || o.demo != demo || o.label != label || o.frozen != frozen;
}
