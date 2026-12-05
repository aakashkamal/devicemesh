import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ui/icons.dart';

import '../services/bench_controller.dart';
import '../services/coordinator_controller.dart';
import '../services/models.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';
import 'vision_screen.dart' show NodePicker;

class BenchScreen extends ConsumerWidget {
  const BenchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(coordinatorProvider);
    final b = ref.watch(benchProvider);
    final ctl = ref.read(benchProvider.notifier);
    final top = MediaQuery.paddingOf(context).top;
    final localId = ref.read(coordinatorProvider.notifier).localId;
    final computing = [for (final n in s.nodes) if (n.alive && n.consent.compute) n];
    final selIds = b.selected ?? {for (final n in computing) n.id};
    final chosen = [for (final n in computing) if (selIds.contains(n.id)) n];
    final cams = [
      for (final n in s.nodes)
        if (n.alive && n.id != localId && n.caps.hasCamera && n.consent.camera) n
    ];
    final camSel = cams.any((n) => n.id == b.captureNode) ? b.captureNode : cams.firstOrNull?.id;
    final ds = b.dataset;
    final canRun = ds != null && !b.busy && chosen.isNotEmpty;
    return ListView(
      padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, dockClearance(context)),
      children: [
        Text('Bench', style: T.display32()),
        const SizedBox(height: 4),
        Text('Record real camera frames, then run object detection on them across phones.',
            style: T.body14(C.ink2)),
        const SizedBox(height: Sp.s20),
        _DatasetCard(b: b, cams: cams, camSel: camSel),
        const SizedBox(height: Sp.s16),
        if (ds != null) ...[
          Text('Phones that take part', style: T.title18()),
          const SizedBox(height: Sp.s8),
          if (computing.isEmpty)
            Text('No phone is sharing compute yet.', style: T.caption())
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final n in computing)
                _SelChip(
                    label: n.name,
                    on: selIds.contains(n.id),
                    onTap: b.busy
                        ? null
                        : () => ctl.toggleNode(n.id, {for (final x in computing) x.id})),
            ]),
          const SizedBox(height: Sp.s12),
          Row(children: [
            Expanded(
                child: Text('Kill test', style: T.label15())),
            MeshToggle(
                value: b.killTest,
                label: 'Kill test',
                onChanged: b.busy ? null : ctl.setKillTest),
          ]),
          Text('Shows what to do during a run to test failover.', style: T.caption()),
          const SizedBox(height: Sp.s12),
          MeshButton(
            kind: ButtonKind.accent,
            expand: true,
            height: 64,
            icon: LucideIcons.zap,
            label: b.running
                ? 'Running…'
                : chosen.isEmpty
                    ? 'Pick a phone'
                    : 'Run detection on ${chosen.length} ${chosen.length == 1 ? 'phone' : 'phones'}',
            onTap: canRun ? ctl.runDetection : null,
          ),
        ],
        if (b.error != null) ...[
          const SizedBox(height: Sp.s12),
          ErrorState(message: b.error!),
        ],
        const SizedBox(height: Sp.s20),
        if (b.running) ...[
          if (b.killTest) _KillHint(s: s, ids: selIds, localId: localId),
          _Running(s: s, b: b),
          const SizedBox(height: Sp.s12),
          MeshButton(
            label: 'Cancel run',
            icon: LucideIcons.x,
            kind: ButtonKind.glass,
            height: 48,
            expand: true,
            onTap: ctl.cancelRun,
          ),
        ],
        if (!b.running && b.last != null) _Result(b: b),
        if (!b.running && b.last == null && b.error == null && ds != null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: EmptyState(
                icon: LucideIcons.gauge,
                compact: true,
                title: 'No runs yet',
                message: 'Choose phones and press run.'),
          ),
        if (ds != null && (b.datasetRuns.isNotEmpty || computing.length > 1)) ...[
          const SizedBox(height: Sp.s16),
          _Scaling(b: b, canRun: !b.busy && computing.isNotEmpty),
        ],
      ],
    );
  }
}

class _SelChip extends StatelessWidget {
  const _SelChip({required this.label, required this.on, this.onTap});
  final String label;
  final bool on;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        semanticLabel: '$label, ${on ? 'selected' : 'not selected'}',
        minSize: const Size(44, 44),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? C.accentFill : Colors.white.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(R.pill),
            border: Border.all(color: Colors.white.withValues(alpha: 0.75)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (on) ...[
              const Icon(LucideIcons.check, size: 14, color: C.accentInk),
              const SizedBox(width: 6),
            ],
            Text(label, style: T.chip(on ? C.accentInk : C.ink)),
          ]),
        ),
      );
}

class _DatasetCard extends ConsumerWidget {
  const _DatasetCard({required this.b, required this.cams, required this.camSel});
  final BenchViewState b;
  final List<NodeView> cams;
  final String? camSel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(benchProvider.notifier);
    final ds = b.dataset;
    String hm(int ms) {
      final d = DateTime.fromMillisecondsSinceEpoch(ms);
      return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }

    return Entrance(
      child: GlassSurface(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Dataset', style: T.title18()),
          const SizedBox(height: 4),
          Text(
              ds == null
                  ? 'No frames yet. Record some from a phone camera.'
                  : '${ds.count} frames · from ${ds.sourceName} · captured ${hm(ds.capturedAt)}',
              style: T.tabular(T.body14(C.ink2))),
          if (ds != null && b.thumbs.isNotEmpty) ...[
            const SizedBox(height: Sp.s12),
            _ThumbGrid(images: b.thumbs),
          ],
          const SizedBox(height: Sp.s12),
          if (cams.isEmpty)
            Text('Turn on Camera sharing on a phone to record.', style: T.caption())
          else ...[
            NodePicker(
                nodes: cams,
                sensor: 'camera',
                selected: camSel,
                locked: b.busy,
                onSelect: ctl.setCaptureNode),
            const SizedBox(height: Sp.s8),
            GlassSegmented<int>(
              options: const [100, 300],
              value: b.captureCount,
              enabled: !b.busy,
              labelOf: (v) => '$v frames',
              onChanged: ctl.setCaptureCount,
            ),
          ],
          const SizedBox(height: Sp.s12),
          MeshButton(
            label: b.capturing
                ? 'Capturing ${b.captured} / ${b.captureCount}'
                : (ds == null ? 'Capture dataset' : 'Capture again'),
            icon: LucideIcons.film,
            kind: ButtonKind.glass,
            expand: true,
            onTap: b.busy || camSel == null ? null : () => ctl.captureDataset(camSel!),
          ),
          if (b.captureError != null && !b.capturing) ...[
            const SizedBox(height: Sp.s12),
            ErrorState(message: b.captureError!),
          ],
        ]),
      ),
    );
  }
}

class _ThumbGrid extends StatelessWidget {
  const _ThumbGrid({required this.images});
  final List<ui.Image> images;
  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        padding: EdgeInsets.zero, // default adds the status-bar inset

        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 1,
        children: [
          for (final im in images)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: RawImage(image: im, fit: BoxFit.cover),
            ),
        ],
      );
}

class _KillHint extends StatelessWidget {
  const _KillHint({required this.s, required this.ids, required this.localId});
  final CoordinatorState s;
  final Set<String> ids;
  final String localId;
  @override
  Widget build(BuildContext context) {
    final target = s.nodes
        .where((n) => n.alive && n.id != localId && ids.contains(n.id))
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: Sp.s12),
      child: GlassSurface(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          const StatusDot(color: C.warn, size: 8, pulse: true),
          const SizedBox(width: 10),
          Expanded(
              child: Text(
                  target == null
                      ? 'Kill test needs a remote phone in the run.'
                      : 'Turn on airplane mode on ${target.name} now.',
                  style: T.label15())),
        ]),
      ),
    );
  }
}

class _Running extends StatelessWidget {
  const _Running({required this.s, required this.b});
  final CoordinatorState s;
  final BenchViewState b;
  @override
  Widget build(BuildContext context) {
    final frac = b.total == 0 ? 0.0 : b.done / b.total;
    return Entrance(
      child: GlassSurface(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          SizedBox(
            width: 180,
            height: 180,
            child: Stack(alignment: Alignment.center, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(end: frac),
                duration: Dur.count,
                builder: (_, v, _) => CustomPaint(
                    size: const Size(180, 180), painter: _ArcPainter(v)),
              ),
              Column(mainAxisSize: MainAxisSize.min, children: [
                TabularNumber(
                    value: frac * 100,
                    suffix: '%',
                    style: T.display40()),
                const SizedBox(height: 2),
                Text('${b.done} / ${b.total}', style: T.tabular(T.caption())),
              ]),
            ]),
          ),
          const SizedBox(height: Sp.s20),
          for (final n in s.nodes.where((n) => n.alive))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _NodeBar(
                  name: n.name,
                  count: b.perNode[n.id] ?? 0,
                  max: math.max(b.total, 1)),
            ),
        ]),
      ),
    );
  }
}

class _NodeBar extends StatelessWidget {
  const _NodeBar({required this.name, required this.count, required this.max});
  final String name;
  final int count, max;
  @override
  Widget build(BuildContext context) {
    return Row(children: [
      SizedBox(
          width: 84,
          child: Text(name,
              style: T.body14(), maxLines: 1, overflow: TextOverflow.ellipsis)),
      Expanded(
        child: LayoutBuilder(
          builder: (_, c) => Stack(children: [
            Container(
                height: 10,
                decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(5))),
            AnimatedContainer(
              duration: Dur.count,
              curve: kEase,
              height: 10,
              width: c.maxWidth * (count / max).clamp(0.0, 1.0),
              decoration: BoxDecoration(
                  color: C.accent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: C.accentInk.withValues(alpha: 0.18))),
            ),
          ]),
        ),
      ),
      SizedBox(
          width: 44,
          child: Text('$count',
              textAlign: TextAlign.right, style: T.tabular(T.label15()))),
    ]);
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.v);
  final double v;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - 8);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, 2 * math.pi, false, p..color = Colors.white.withValues(alpha: 0.75));
    if (v > 0) {
      canvas.drawArc(r, -math.pi / 2, 2 * math.pi * v, false,
          p..color = C.accent.withValues(alpha: 0.14)..strokeWidth = 16);
      canvas.drawArc(r, -math.pi / 2, 2 * math.pi * v, false,
          p..color = C.accent..strokeWidth = 14);
    }
  }

  @override
  bool shouldRepaint(_ArcPainter o) => o.v != v;
}

class _Result extends ConsumerWidget {
  const _Result({required this.b});
  final BenchViewState b;

  Widget _stat(String k, String v) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(R.small)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: T.caption()),
            const SizedBox(height: 2),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(v, style: T.tabular(T.title18()))),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = b.last!;
    final ok = r.lost == 0;
    final ctl = ref.read(benchProvider.notifier);
    return Entrance(
      child: GlassSurface(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${r.lost}', style: T.display56(ok ? C.ink : C.bad)),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    StatusDot(color: ok ? C.ok : C.bad, size: 7),
                    const SizedBox(width: 4),
                    Text(ok ? 'Nothing lost' : 'Frames lost', style: T.label15()),
                  ]),
                  Text('${r.chunks - r.lost} of ${r.chunks} frames done',
                      style: T.tabular(T.caption())),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: Sp.s16),
          Row(children: [
            _stat('Wall time', '${(r.wallMs / 1000).toStringAsFixed(2)} s'),
            const SizedBox(width: 8),
            _stat('Throughput', '${r.fps.toStringAsFixed(1)} fps'),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _stat('p50 / p95', '${r.p50} / ${r.p95} ms'),
            const SizedBox(width: 8),
            _stat('Requeued', '${r.requeued}'),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _stat('Objects found', '${r.objects}'),
            const SizedBox(width: 8),
            _stat('Encryption', r.crypto ? 'On' : 'Off'),
          ]),
          const SizedBox(height: Sp.s16),
          Text('Share of work and battery', style: T.label15()),
          const SizedBox(height: 8),
          for (final id in r.nodeIds)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(
                    child: Text(r.nodeNames[id] ?? 'A phone',
                        style: T.body14(), maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text(
                    '${r.perNode[id] ?? 0} · ${r.chunks == 0 ? 0 : ((r.perNode[id] ?? 0) * 100 / r.chunks).round()}%'
                    ' · ${r.batteryStart[id] ?? '–'}% to ${r.batteryEnd[id] ?? '–'}%',
                    style: T.tabular(T.caption(C.ink2))),
              ]),
            ),
          for (final f in r.failovers)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                const StatusDot(color: C.bad, size: 7),
                const SizedBox(width: 6),
                Expanded(child: Text(f, style: T.tabular(T.caption(C.ink2)))),
              ]),
            ),
          const SizedBox(height: Sp.s16),
          MeshButton(
            label: 'Export CSV',
            icon: LucideIcons.download,
            expand: true,
            onTap: () => ctl.exportCsv(),
          ),
          if (b.csvPath != null) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: Text('Saved · ${b.csvPath!.split('/').last}',
                      style: T.caption(), maxLines: 1, overflow: TextOverflow.ellipsis)),
              IconCircleButton(
                  icon: LucideIcons.share2, label: 'Share CSV', onTap: () => ctl.shareCsv()),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// Throughput per phone count for one dataset, from run history.
class _Scaling extends ConsumerWidget {
  const _Scaling({required this.b, required this.canRun});
  final BenchViewState b;
  final bool canRun;

  /// fps per phone count: the latest run for 2+ phones, and the FASTEST
  /// single phone for 1, so the speed-up is measured against the best one
  /// phone can do (not against whichever, possibly slow, phone ran alone).
  /// Only runs with the same encryption setting as the latest are compared.
  static Map<int, double> series(List<RunSummary> runs) {
    if (runs.isEmpty) return const {};
    final crypto = runs.first.crypto; // newest first
    final m = <int, double>{};
    for (final r in runs.reversed) {
      if (r.crypto != crypto) continue;
      m[r.nodes] = r.nodes == 1 ? math.max(m[1] ?? 0, r.fps) : r.fps;
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = series(b.datasetRuns);
    final base = data[1];
    return GlassSurface(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Scaling', style: T.title18()),
        const SizedBox(height: 4),
        Text(
            data.isEmpty
                ? 'Run on 1, 2, 3 phones to see how throughput grows.'
                : 'Frames per second by number of phones, same dataset.',
            style: T.body14(C.ink2)),
        if (data.isNotEmpty) ...[
          const SizedBox(height: Sp.s12),
          Semantics(
            label: 'Scaling chart: ${[for (final e in data.entries) '${e.key} ${e.key == 1 ? 'phone' : 'phones'} ${e.value.toStringAsFixed(1)} fps'].join(', ')}',
            child: SizedBox(
              height: 150,
              width: double.infinity,
              child: CustomPaint(painter: ScalingPainter(data, base)),
            ),
          ),
        ],
        const SizedBox(height: Sp.s12),
        MeshButton(
          label: b.scalingStep != null ? 'Testing ${b.scalingStep}…' : 'Run scaling test',
          icon: LucideIcons.layers,
          kind: ButtonKind.glass,
          expand: true,
          onTap: canRun ? () => ref.read(benchProvider.notifier).runScaling() : null,
        ),
      ]),
    );
  }
}

class ScalingPainter extends CustomPainter {
  ScalingPainter(this.data, this.base);
  final Map<int, double> data;
  final double? base;

  void _text(Canvas c, String t, Offset center, TextStyle st) {
    final tp = TextPainter(
        text: TextSpan(text: t, style: st), textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(c, center - Offset(tp.width / 2, 0));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    final maxV = data.values.reduce(math.max);
    const labelH = 18.0, topH = 34.0;
    final plotH = size.height - labelH - topH;
    final slot = size.width / data.length;
    final bw = math.min(48.0, slot * 0.55);
    var i = 0;
    for (final e in data.entries) {
      final cx = slot * i + slot / 2;
      final h = maxV == 0 ? 0.0 : plotH * e.value / maxV;
      final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - bw / 2, topH + plotH - h, bw, math.max(h, 2)),
          const Radius.circular(8));
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(cx - bw / 2, topH, bw, plotH), const Radius.circular(8)),
          Paint()..color = Colors.white.withValues(alpha: 0.55));
      canvas.drawRRect(rect, Paint()..color = C.accent);
      _text(canvas, e.value.toStringAsFixed(1), Offset(cx, topH - 32),
          T.tabular(T.label15()));
      if (base != null && base! > 0) {
        _text(canvas, '${(e.value / base!).toStringAsFixed(1)}×', Offset(cx, topH - 16),
            T.tabular(T.caption(C.ink2)));
      }
      _text(canvas, '${e.key} ${e.key == 1 ? 'phone' : 'phones'}',
          Offset(cx, size.height - labelH + 3), T.tabular(T.caption(C.ink2)));
      i++;
    }
  }

  @override
  bool shouldRepaint(ScalingPainter o) => o.data != data || o.base != base;
}
