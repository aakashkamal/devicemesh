import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../services/coordinator_controller.dart';
import '../services/models.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';

class BenchScreen extends ConsumerStatefulWidget {
  const BenchScreen({super.key});
  @override
  ConsumerState<BenchScreen> createState() => _BenchScreenState();
}

class _BenchScreenState extends ConsumerState<BenchScreen> {
  int _n = 300;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(coordinatorProvider);
    final b = s.bench;
    final top = MediaQuery.paddingOf(context).top;
    final online = s.online;
    return ListView(
      padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, 140),
      children: [
        Text('Bench', style: T.display32()),
        const SizedBox(height: 4),
        Text('Send a batch of test work and see how the mesh shares it.',
            style: T.body14(C.ink2)),
        const SizedBox(height: Sp.s20),
        GlassSegmented<int>(
          options: const [100, 300, 600],
          value: _n,
          enabled: !b.running,
          labelOf: (v) => '$v chunks',
          onChanged: (v) => setState(() => _n = v),
        ),
        const SizedBox(height: Sp.s16),
        MeshButton(
          kind: ButtonKind.accent,
          expand: true,
          height: 64,
          icon: LucideIcons.zap,
          label: b.running
              ? 'Running…'
              : online == 0
                  ? 'Waiting for phones'
                  : 'Run on $online ${online == 1 ? 'phone' : 'phones'}',
          onTap: b.running || online == 0
              ? null
              : () => ref.read(coordinatorProvider.notifier).runBenchmark(_n),
        ),
        if (b.error != null) ...[
          const SizedBox(height: Sp.s12),
          ErrorState(message: b.error!),
        ],
        const SizedBox(height: Sp.s20),
        if (b.running) _Running(s: s),
        if (!b.running && b.last != null) _Result(s: s),
        if (!b.running && b.last == null && b.error == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: EmptyState(
                icon: LucideIcons.gauge,
                compact: true,
                title: 'No runs yet',
                message: 'Pick a size and press run.'),
          ),
        if (b.history.isNotEmpty) ...[
          const SizedBox(height: Sp.s24),
          Text('History', style: T.title18()),
          const SizedBox(height: Sp.s12),
          for (final r in b.history)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GlassSurface(
                radius: 18,
                shadow: false,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(children: [
                  Expanded(
                    child: Text(
                        '${r.chunks} chunks · ${r.nodes} ${r.nodes == 1 ? 'phone' : 'phones'} · ${(r.report.wallTimeMs / 1000).toStringAsFixed(1)} s · ${r.report.throughputPerSec.round()}/s',
                        style: T.tabular(T.body14()),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ),
                  Text('lost ${r.report.lost}',
                      style: T.tabular(T.caption(r.report.lost == 0 ? C.ink2 : C.bad))),
                ]),
              ),
            ),
        ],
      ],
    );
  }
}

class _Running extends StatelessWidget {
  const _Running({required this.s});
  final CoordinatorState s;
  @override
  Widget build(BuildContext context) {
    final b = s.bench;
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
  const _Result({required this.s});
  final CoordinatorState s;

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
    final r = s.bench.last!.report;
    final ok = r.lost == 0;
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
                  Text(ok ? 'Nothing lost' : 'Chunks lost',
                      style: T.label15()),
                ]),
                Text('${r.completed} of ${r.total} chunks done',
                    style: T.tabular(T.caption())),
              ]),
            )),
          ]),
          const SizedBox(height: Sp.s16),
          Row(children: [
            _stat('Wall time', '${(r.wallTimeMs / 1000).toStringAsFixed(2)} s'),
            const SizedBox(width: 8),
            _stat('Throughput', '${r.throughputPerSec.toStringAsFixed(1)}/s'),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            _stat('p50 / p95', '${r.p50Ms} / ${r.p95Ms} ms'),
            const SizedBox(width: 8),
            _stat('Requeued', '${r.requeued}'),
          ]),
          const SizedBox(height: Sp.s16),
          MeshButton(
            label: 'Export CSV',
            icon: LucideIcons.download,
            expand: true,
            onTap: () => ref.read(coordinatorProvider.notifier).exportCsv(),
          ),
          if (s.bench.csvPath != null) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                  child: Text('Saved · ${s.bench.csvPath!.split('/').last}',
                      style: T.caption(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis)),
              IconCircleButton(
                  icon: LucideIcons.share2,
                  label: 'Share CSV',
                  onTap: () => ref.read(coordinatorProvider.notifier).shareCsv()),
            ]),
          ],
        ]),
      ),
    );
  }
}
