import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:mesh_core/mesh_core.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/models.dart';
import '../services/providers.dart';
import '../services/worker_controller.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';
import 'join_sheets.dart';

typedef ViewfinderBuilder = Widget Function(void Function(String raw) onCode);

/// Real camera preview; tests override with a placeholder.
final viewfinderBuilderProvider = Provider<ViewfinderBuilder>((ref) {
  return (onCode) => MobileScanner(
        onDetect: (cap) {
          for (final b in cap.barcodes) {
            final v = b.rawValue;
            if (v != null) {
              onCode(v);
              break;
            }
          }
        },
        errorBuilder: (context, error) => const Center(
            child: Icon(LucideIcons.cameraOff, color: Colors.white70)),
      );
});

class JoinScreen extends ConsumerStatefulWidget {
  const JoinScreen({super.key});
  @override
  ConsumerState<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends ConsumerState<JoinScreen> {
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(joinProvider.notifier).begin());
  }

  Future<void> _connect(PairingInvite inv) async {
    final join = ref.read(joinProvider.notifier);
    join.setConnecting(true);
    final err = await ref.read(workerProvider.notifier).joinInvite(inv);
    _handled = false;
    if (err != null) {
      join.setConnecting(false, error: err);
      return;
    }
    join.setConnecting(false);
    await join.end();
    ref.read(appRouteProvider.notifier).go(AppRoute.worker);
  }

  void _onCode(String raw) {
    if (_handled || ref.read(joinProvider).connecting) return;
    final PairingInvite inv;
    try {
      inv = PairingInvite.fromUri(Uri.parse(raw));
    } catch (_) {
      return;
    }
    _handled = true;
    _connect(inv);
  }

  @override
  void dispose() {
    Future.microtask(() {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(joinProvider);
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return MeshScaffold(
      child: ListView(
        padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, bottom + 24),
        children: [
          Row(children: [
            IconCircleButton(
              icon: LucideIcons.chevronLeft,
              label: 'Back',
              onTap: () {
                ref.read(joinProvider.notifier).end();
                ref.read(appRouteProvider.notifier).go(AppRoute.role);
              },
            ),
            const SizedBox(width: 12),
            Text('Join a mesh', style: T.title22()),
          ]),
          const SizedBox(height: Sp.s20),
          Entrance(
            child: GlassSurface(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                AspectRatio(
                  aspectRatio: 1.1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Stack(fit: StackFit.expand, children: [
                      Container(color: C.ink),
                      if (s.camera == CameraPerm.granted)
                        ref.watch(viewfinderBuilderProvider)(_onCode)
                      else if (s.camera == CameraPerm.denied)
                        _Denied(onOpen: () => ref.read(joinProvider.notifier).openSettings())
                      else
                        const Center(
                            child: Icon(LucideIcons.camera, color: Colors.white54)),
                      if (s.camera != CameraPerm.denied)
                        const Positioned.fill(
                            child: Padding(
                                padding: EdgeInsets.all(28),
                                child: CustomPaint(painter: _BracketPainter()))),
                      if (s.connecting)
                        Container(
                            color: C.ink.withValues(alpha: 0.6),
                            alignment: Alignment.center,
                            child: Text('Connecting…',
                                style: T.title18(Colors.white))),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Scan the code on the coordinator',
                    style: T.body14(C.ink2)),
                const SizedBox(height: 4),
              ]),
            ),
          ),
          if (s.error != null) ...[
            const SizedBox(height: Sp.s12),
            ErrorState(message: s.error!),
          ],
          const SizedBox(height: Sp.s24),
          Row(children: [
            Text('Nearby', style: T.title18()),
            const SizedBox(width: 8),
            if (s.searching && s.meshes.isEmpty)
              const StatusDot(color: C.ink3, size: 6, pulse: true),
          ]),
          const SizedBox(height: Sp.s12),
          if (s.meshes.isNotEmpty)
            for (var i = 0; i < s.meshes.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Entrance(index: i, child: _MeshRow(t: s.meshes[i], onTap: () => showCodeSheet(context, s.meshes[i], _connect))),
              )
          else if (s.timedOut)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: EmptyState(
                icon: LucideIcons.radar,
                compact: true,
                title: 'No meshes found',
                message:
                    'Same Wi-Fi? Some routers block devices from seeing each other — try a phone hotspot.'
                    '${defaultTargetPlatform == TargetPlatform.iOS ? ' On iPhone, check Settings › Privacy & Security › Local Network.' : ''}',
              ),
            )
          else if (!s.timedOut) ...[
            Text('Looking for meshes on this Wi-Fi…', style: T.body14(C.ink2)),
            const SizedBox(height: 12),
            for (var i = 0; i < 2; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: SkeletonGlass(height: 64, radius: 20),
              ),
          ],
          const SizedBox(height: 8),
          Pressable(
            onTap: () => showManualSheet(context, s.meshes, _connect),
            semanticLabel: 'Enter manually',
            child: GlassSurface(
              radius: 22,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.8),
                      border: Border.all(color: Colors.white)),
                  child: const Icon(LucideIcons.keyboard, size: 20, color: C.ink),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text('Enter manually', style: T.label15())),
                kChevron,
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _MeshRow extends StatelessWidget {
  const _MeshRow({required this.t, required this.onTap});
  final MeshTarget t;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: 'Join ${t.name}',
      child: GlassSurface(
        radius: 22,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.8),
                border: Border.all(color: Colors.white)),
            child: const Icon(LucideIcons.network, size: 20, color: C.ink),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.name,
                      style: T.label15(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text('${t.host}:${t.port}', style: T.tabular(T.caption())),
                ]),
          ),
          kChevron,
        ]),
      ),
    );
  }
}

class _Denied extends StatelessWidget {
  const _Denied({required this.onOpen});
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    return Container(
      color: C.ink,
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(LucideIcons.cameraOff, color: Colors.white70, size: 28),
        const SizedBox(height: 12),
        Text('Camera is off for DeviceMesh',
            style: T.title18(Colors.white), textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text('Allow it to scan the code, or pick a mesh below.',
            style: T.body14(Colors.white70), textAlign: TextAlign.center),
        const SizedBox(height: 16),
        MeshButton(
            label: 'Open settings',
            onTap: onOpen,
            kind: ButtonKind.accent,
            height: 44),
      ]),
    );
  }
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = C.accentLight;
    const l = 30.0;
    final w = size.width, h = size.height;
    for (final (dx, dy) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)]) {
      final sx = dx == 0 ? 1 : -1, sy = dy == 0 ? 1 : -1;
      final o = Offset(dx * w, dy * h);
      canvas.drawPath(
          Path()
            ..moveTo(o.dx, o.dy + sy * l)
            ..lineTo(o.dx, o.dy)
            ..lineTo(o.dx + sx * l, o.dy),
          p);
    }
  }

  @override
  bool shouldRepaint(_BracketPainter o) => false;
}
