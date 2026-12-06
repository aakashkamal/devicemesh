import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ui/icons.dart';

import '../services/coordinator_controller.dart';
import '../services/live_controller.dart';
import '../services/models.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';
import 'sheets.dart';

const _nodePalette = [
  C.accent,
  C.ink,
  Color(0xFF4F6D7A),
  Color(0xFF7A8B4F),
  Color(0xFFB0793A),
];

Color nodeColor(String id) =>
    _nodePalette[id.codeUnits.fold<int>(0, (a, b) => a + b) % _nodePalette.length];

String stopText(String? reason, String sensor, {bool waiting = false}) {
  final what = sensor == 'camera' ? 'Camera' : 'Microphone';
  if (waiting) {
    return '${stopText(reason, sensor)}. No other phone shares its ${what.toLowerCase()}: '
        'this resumes by itself when one does.';
  }
  return switch (reason) {
    'consent' => '$what stopped by owner',
    'node_dead' => 'That phone went offline',
    'node_left' => 'That phone left the mesh',
    'coordinator_stopped' => 'The mesh stopped',
    'error' => 'That phone could not start the ${what.toLowerCase()}',
    _ => 'Stopped',
  };
}

/// Horizontal chips of phones that could provide [sensor].
class NodePicker extends StatelessWidget {
  const NodePicker(
      {super.key,
      required this.nodes,
      required this.sensor,
      required this.selected,
      required this.onSelect,
      this.locked = false});
  final List<NodeView> nodes;
  final String sensor;
  final String? selected;
  final ValueChanged<String> onSelect;
  final bool locked;

  bool _usable(NodeView n) => sensor == 'camera'
      ? n.caps.hasCamera && n.consent.camera
      : n.caps.hasMic && n.consent.mic;

  @override
  Widget build(BuildContext context) {
    // Phones that can provide the sensor first, so the selected one is never
    // pushed off-screen behind phones that cannot.
    final nodes = [...this.nodes.where(_usable), ...this.nodes.where((n) => !_usable(n))];
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: nodes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final n = nodes[i];
          final has = sensor == 'camera' ? n.caps.hasCamera : n.caps.hasMic;
          final ok = sensor == 'camera' ? n.consent.camera : n.consent.mic;
          final enabled = has && ok && n.alive && !locked;
          final sel = n.id == selected;
          final why = !has
              ? 'no ${sensor == 'camera' ? 'camera' : 'mic'}'
              : !ok
                  ? '${sensor == 'camera' ? 'camera' : 'mic'} not shared'
                  : null;
          return Pressable(
            onTap: enabled ? () => onSelect(n.id) : null,
            semanticLabel: why == null ? n.name : '${n.name}, $why',
            child: Opacity(
              opacity: (has && ok) ? 1 : 0.6,
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: sel ? C.accentFill : Colors.white.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(R.pill),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.75)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                      width: 8,
                      height: 8,
                      decoration:
                          BoxDecoration(color: nodeColor(n.id), shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text(n.name,
                      style: T.chip(sel ? C.accentInk : C.ink)),
                  if (why != null) ...[
                    const SizedBox(width: 6),
                    Text('· $why', style: T.caption(C.ink2)),
                  ],
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Back or front (selfie) camera of the camera phone.
class LensPicker extends StatelessWidget {
  const LensPicker(
      {super.key, required this.value, required this.onChanged, this.enabled = true});
  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => GlassSegmented<String>(
      options: const ['back', 'front'],
      value: value,
      enabled: enabled,
      labelOf: (v) => v == 'front' ? 'Front camera' : 'Back camera',
      onChanged: onChanged);
}

class StatsRow extends StatelessWidget {
  const StatsRow({super.key, required this.s});
  final LiveState s;

  Widget _cell(String k, Widget v) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          v,
          const SizedBox(height: 2),
          Text(k, style: T.caption()),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final st = T.title22();
    return GlassSurface(
      radius: R.small + 8,
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        _cell('fps in', TabularNumber(value: s.fpsIn, decimals: 1, style: st)),
        _cell('fps out', TabularNumber(value: s.fpsOut, decimals: 1, style: st)),
        _cell('p95 ms', TabularNumber(value: s.p95, style: st)),
        _cell('dropped', TabularNumber(value: s.dropped, style: st)),
      ]),
    );
  }
}

/// Per-node share of frames in the last 10 s.
class ShareBar extends StatelessWidget {
  const ShareBar(
      {super.key,
      required this.share,
      required this.names,
      this.title = 'Who processed frames · last 10 s'});
  final Map<String, int> share;
  final String Function(String) names;
  final String title;

  @override
  Widget build(BuildContext context) {
    final total = share.values.fold<int>(0, (a, b) => a + b);
    final entries = share.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: T.caption()),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          height: 8,
          child: total == 0
              ? ColoredBox(color: Colors.white.withValues(alpha: 0.6))
              : Row(children: [
                  for (final e in entries)
                    Expanded(
                        flex: e.value,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 2),
                          child: ColoredBox(color: nodeColor(e.key)),
                        )),
                ]),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 14, runSpacing: 4, children: [
        for (final e in entries)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: nodeColor(e.key), shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text('${names(e.key)} ${(100 * e.value / total).round()}%',
                style: T.tabular(T.caption(C.ink))),
          ]),
      ]),
    ]);
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.image, this.dets);
  final ui.Image? image;
  final List<Detection> dets;

  @override
  void paint(Canvas canvas, Size size) {
    final im = image;
    canvas.drawRect(Offset.zero & size, Paint()..color = C.ink);
    if (im == null) return;
    final src = Size(im.width.toDouble(), im.height.toDouble());
    final fit = applyBoxFit(BoxFit.contain, src, size);
    final dst = Alignment.center.inscribe(fit.destination, Offset.zero & size);
    canvas.drawImageRect(im, Offset.zero & src, dst, Paint()..filterQuality = FilterQuality.low);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = C.accent;
    for (final d in dets) {
      final r = Rect.fromLTRB(dst.left + d.box[0] * dst.width, dst.top + d.box[1] * dst.height,
          dst.left + d.box[2] * dst.width, dst.top + d.box[3] * dst.height);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)), stroke);
      final tp = TextPainter(
        text: TextSpan(
            text: '${d.label} ${d.score.toStringAsFixed(2)}',
            style: T.chip(C.accentInk).copyWith(fontSize: 12)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: math.max(40, dst.width - 8));
      final pw = tp.width + 12, ph = tp.height + 6;
      final px = r.left.clamp(dst.left, math.max(dst.left, dst.right - pw)).toDouble();
      final py = (r.top - ph).clamp(dst.top, math.max(dst.top, dst.bottom - ph)).toDouble();
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(px, py, pw, ph), Radius.circular(ph / 2)),
          Paint()..color = C.accentFill);
      tp.paint(canvas, Offset(px + 6, py + 3));
    }
  }

  @override
  bool shouldRepaint(_FramePainter o) => o.image != image || o.dets != dets;
}

class NodeTag extends StatelessWidget {
  const NodeTag({super.key, required this.name, required this.id});
  final String name, id;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
      decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(R.pill)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: nodeColor(id), shape: BoxShape.circle),
          child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
              style: T.chip(Colors.white).copyWith(fontSize: 12)),
        ),
        const SizedBox(width: 6),
        Flexible(
            child: Text(name, style: T.chip(), maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}

/// The camera frame with its detection boxes and the phone that computed it.
class LiveFrame extends StatelessWidget {
  const LiveFrame({super.key, required this.v, required this.name});
  final LiveState v;
  final String Function(String) name;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      padding: const EdgeInsets.all(6),
      radius: R.tile,
      child: AspectRatio(
        aspectRatio: 3 / 4,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(R.tile - 6),
          child: v.frame == null
              ? (v.starting || v.running
                  ? const SkeletonGlass(radius: 0)
                  : Container(
                      color: C.ink.withValues(alpha: 0.9),
                      alignment: Alignment.center,
                      child: const Icon(LucideIcons.camera, color: Colors.white54, size: 32)))
              : Stack(fit: StackFit.expand, children: [
                  CustomPaint(painter: _FramePainter(v.frame, v.detections)),
                  if (v.computedBy != null)
                    // Bottom-left: detection labels sit above their boxes, so
                    // the top edge is where they collide.
                    // Both edges set so a long phone name ends in "…" inside
                    // the frame instead of running past it.
                    Positioned(
                        left: 10,
                        right: 10,
                        bottom: 10,
                        child: Align(
                            alignment: Alignment.bottomLeft,
                            child: NodeTag(name: name(v.computedBy!), id: v.computedBy!))),
                ]),
        ),
      ),
    );
  }
}

class VisionScreen extends ConsumerStatefulWidget {
  const VisionScreen({super.key});
  @override
  ConsumerState<VisionScreen> createState() => _VisionScreenState();
}

class _VisionScreenState extends ConsumerState<VisionScreen> {
  String? _sel;
  String _lens = 'back';

  @override
  Widget build(BuildContext context) {
    final cs = ref.watch(coordinatorProvider);
    final v = ref.watch(visionProvider);
    final ctl = ref.read(visionProvider.notifier);
    final top = MediaQuery.paddingOf(context).top;
    final remote = cs.nodes.where((n) => n.alive && n.id != _localId(cs)).toList();
    final cams = remote.where((n) => n.caps.hasCamera && n.consent.camera).toList();
    final sel = (v.running || v.starting)
        ? v.nodeId
        : (cams.any((n) => n.id == _sel) ? _sel : cams.firstOrNull?.id);
    String name(String id) =>
        cs.nodes.where((n) => n.id == id).firstOrNull?.name ?? 'A phone';

    return ListView(
      padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, dockClearance(context, 160)),
      children: [
        Row(children: [
          Expanded(child: Text('Vision', style: T.display32())),
          IconCircleButton(
              icon: LucideIcons.listTree,
              label: 'Scene log',
              onTap: () => showEventLogSheet(context, scene: true)),
        ]),
        const SizedBox(height: Sp.s16),
        if (remote.isEmpty)
          const Entrance(
            child: GlassSurface(
              padding: EdgeInsets.all(24),
              child: EmptyState(
                  icon: LucideIcons.camera,
                  title: 'No camera yet',
                  message: 'Join a phone and turn on Camera sharing.'),
            ),
          )
        else ...[
          NodePicker(
              nodes: remote,
              sensor: 'camera',
              selected: sel,
              locked: v.running || v.starting,
              onSelect: (id) => setState(() => _sel = id)),
          const SizedBox(height: Sp.s8),
          LensPicker(
              value: _lens,
              enabled: !(v.running || v.starting),
              onChanged: (l) => setState(() => _lens = l)),
          const SizedBox(height: Sp.s12),
          Entrance(child: LiveFrame(v: v, name: name)),
          const SizedBox(height: Sp.s12),
          if (!cs.canCompute)
            const Padding(
              padding: EdgeInsets.only(bottom: Sp.s12),
              child: ErrorState(
                  message:
                      'No phone is allowed to compute, so nothing will be analysed. Turn on Compute on a phone, or “This phone also computes” in Settings.'),
            ),
          // Only a stream that ended by itself says why; Stop is not an error.
          if (v.stopReason != null && v.stopReason != 'stopped' && !v.running)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.s12),
              child: ErrorState(message: stopText(v.stopReason, 'camera', waiting: v.waiting)),
            ),
          if (v.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.s12),
              child: ErrorState(message: v.error!),
            ),
          MeshButton(
            label: v.running || v.waiting ? 'Stop' : (v.starting ? 'Starting…' : 'Start Mesh Vision'),
            icon: v.running || v.waiting ? LucideIcons.square : LucideIcons.play,
            kind: v.running || v.waiting ? ButtonKind.ink : ButtonKind.accent,
            expand: true,
            onTap: v.starting || (!v.running && !v.waiting && sel == null)
                ? null
                : () => v.running || v.waiting ? ctl.stop() : ctl.start(sel!, extra: {'lens': _lens}),
          ),
          if (cams.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Turn on Camera sharing on a phone to start.',
                  style: T.caption(), textAlign: TextAlign.center),
            ),
          if (v.running || v.frame != null) ...[
            const SizedBox(height: Sp.s16),
            StatsRow(s: v),
            const SizedBox(height: Sp.s16),
            ShareBar(share: v.share, names: name),
          ],
        ],
      ],
    );
  }

  String _localId(CoordinatorState cs) => ref.read(coordinatorProvider.notifier).localId;
}

class SoundScreen extends ConsumerStatefulWidget {
  const SoundScreen({super.key, this.onBack});
  final VoidCallback? onBack;
  @override
  ConsumerState<SoundScreen> createState() => _SoundScreenState();
}

class _SoundScreenState extends ConsumerState<SoundScreen> {
  String? _sel;

  @override
  Widget build(BuildContext context) {
    final cs = ref.watch(coordinatorProvider);
    final v = ref.watch(soundProvider);
    final ctl = ref.read(soundProvider.notifier);
    final top = MediaQuery.paddingOf(context).top;
    final local = ref.read(coordinatorProvider.notifier).localId;
    final remote = cs.nodes.where((n) => n.alive && n.id != local).toList();
    final mics = remote.where((n) => n.caps.hasMic && n.consent.mic).toList();
    final sel = (v.running || v.starting)
        ? v.nodeId
        : (mics.any((n) => n.id == _sel) ? _sel : mics.firstOrNull?.id);
    String name(String id) =>
        cs.nodes.where((n) => n.id == id).firstOrNull?.name ?? 'A phone';
    return ListView(
      padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, dockClearance(context, 160)),
      children: [
        Row(children: [
          if (widget.onBack != null) ...[
            IconCircleButton(
                icon: LucideIcons.chevronLeft, label: 'Back', onTap: widget.onBack),
            const SizedBox(width: 12),
          ],
          Expanded(child: Text('Sound', style: T.display32())),
          IconCircleButton(
              icon: LucideIcons.listTree,
              label: 'Scene log',
              onTap: () => showEventLogSheet(context, scene: true)),
        ]),
        const SizedBox(height: Sp.s16),
        if (remote.isEmpty)
          const GlassSurface(
            padding: EdgeInsets.all(24),
            child: EmptyState(
                icon: LucideIcons.mic,
                title: 'No microphone yet',
                message: 'Join a phone and turn on Microphone sharing.'),
          )
        else ...[
          NodePicker(
              nodes: remote,
              sensor: 'mic',
              selected: sel,
              locked: v.running || v.starting,
              onSelect: (id) => setState(() => _sel = id)),
          const SizedBox(height: Sp.s12),
          GlassSurface(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(v.running ? 'Listening' : 'Not listening', style: T.title18()),
                const SizedBox(width: 12),
                if (v.computedBy != null && v.running)
                  Expanded(
                      child: Align(
                          alignment: Alignment.centerRight,
                          child: NodeTag(name: name(v.computedBy!), id: v.computedBy!))),
              ]),
              const SizedBox(height: 16),
              if (v.starting)
                const SkeletonGlass(height: 56, radius: 16)
              else if (v.labels.isEmpty)
                Text(v.running ? 'Quiet right now.' : 'Start to hear what the room hears.',
                    style: T.body14(C.ink2))
              else
                for (final l in v.labels) SoundLabelRow(l: l),
            ]),
          ),
          const SizedBox(height: Sp.s12),
          if (!cs.canCompute)
            const Padding(
              padding: EdgeInsets.only(bottom: Sp.s12),
              child: ErrorState(
                  message:
                      'No phone is allowed to compute, so nothing will be analysed. Turn on Compute on a phone, or “This phone also computes” in Settings.'),
            ),
          if (v.stopReason != null && v.stopReason != 'stopped' && !v.running)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.s12),
              child: ErrorState(message: stopText(v.stopReason, 'mic', waiting: v.waiting)),
            ),
          if (v.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.s12),
              child: ErrorState(message: v.error!),
            ),
          MeshButton(
            label: v.running || v.waiting ? 'Stop' : 'Start listening',
            icon: v.running || v.waiting ? LucideIcons.square : LucideIcons.mic,
            kind: v.running || v.waiting ? ButtonKind.ink : ButtonKind.accent,
            expand: true,
            onTap: v.starting || (!v.running && !v.waiting && sel == null)
                ? null
                : () => v.running || v.waiting ? ctl.stop() : ctl.start(sel!),
          ),
          if (v.running) ...[
            const SizedBox(height: Sp.s16),
            StatsRow(s: v),
          ],
        ],
      ],
    );
  }
}

class SoundLabelRow extends StatelessWidget {
  const SoundLabelRow({super.key, required this.l});
  final SoundLabel l;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(l.label, style: T.label15(), maxLines: 1, overflow: TextOverflow.ellipsis)),
          Text('${(l.score * 100).round()}%', style: T.tabular(T.caption(C.ink))),
        ]),
        const SizedBox(height: 6),
        Container(
          height: 6,
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(3)),
          alignment: Alignment.centerLeft,
          child: AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 300),
            curve: kEase,
            widthFactor: l.score.clamp(0.02, 1.0),
            child: Container(
                decoration: BoxDecoration(
                    color: C.accent, borderRadius: BorderRadius.circular(3))),
          ),
        ),
      ]),
    );
  }
}
