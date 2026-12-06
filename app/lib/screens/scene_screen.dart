import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/coordinator_controller.dart';
import '../services/live_controller.dart';
import '../services/models.dart';
import '../services/sentry.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/icons.dart';
import '../ui/ui.dart';
import 'sentry_widgets.dart';
import 'sheets.dart';
import 'vision_screen.dart';

/// Mesh Scene: one application spread over the mesh. The camera of one phone
/// and the microphone of another stream at the same time, any phone computes,
/// and one timeline fuses what was seen and heard.
class SceneScreen extends ConsumerStatefulWidget {
  const SceneScreen({super.key, this.onBack});
  final VoidCallback? onBack;
  @override
  ConsumerState<SceneScreen> createState() => _SceneScreenState();
}

class _SceneScreenState extends ConsumerState<SceneScreen> {
  String? _cam, _mic;
  String _lens = 'back';

  @override
  Widget build(BuildContext context) {
    final cs = ref.watch(coordinatorProvider);
    final v = ref.watch(visionProvider);
    final s = ref.watch(soundProvider);
    final top = MediaQuery.paddingOf(context).top;
    final local = ref.read(coordinatorProvider.notifier).localId;
    final remote = cs.nodes.where((n) => n.alive && n.id != local).toList();
    final cams = remote.where((n) => n.caps.hasCamera && n.consent.camera).toList();
    final mics = remote.where((n) => n.caps.hasMic && n.consent.mic).toList();
    // A stream waiting for a phone to share its sensor still belongs to a running scene.
    final running = v.running || s.running || v.waiting || s.waiting;
    final starting = v.starting || s.starting;
    final camSel = (v.running || v.starting)
        ? v.nodeId
        : (cams.any((n) => n.id == _cam) ? _cam : cams.firstOrNull?.id);
    // The point of a scene is several phones: prefer a microphone on a
    // different phone than the camera.
    final micSel = (s.running || s.starting)
        ? s.nodeId
        : (mics.any((n) => n.id == _mic)
            ? _mic
            : (mics.where((n) => n.id != camSel).firstOrNull ?? mics.firstOrNull)?.id);
    String name(String id) => cs.nodes.where((n) => n.id == id).firstOrNull?.name ?? 'A phone';
    final share = <String, int>{...v.share};
    s.share.forEach((k, n) => share[k] = (share[k] ?? 0) + n);

    final problems = <String>[
      if (!cs.canCompute)
        'No phone is allowed to compute, so nothing will be analysed. Turn on Compute on a phone, or “This phone also computes” in Settings.',
      if (v.error != null) v.error!,
      if (s.error != null) s.error!,
      // A stream that ended by itself (not by Stop) says why.
      if (!v.running && v.stopReason != null && v.stopReason != 'stopped')
        stopText(v.stopReason, 'camera', waiting: v.waiting),
      if (!s.running && s.stopReason != null && s.stopReason != 'stopped')
        stopText(s.stopReason, 'mic', waiting: s.waiting),
    ];

    final banner = kSentryEnabled ? ref.watch(sentryProvider).banner : null;

    final list = ListView(
      padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, dockClearance(context, 160)),
      children: [
        Row(children: [
          if (widget.onBack != null) ...[
            IconCircleButton(
                icon: LucideIcons.chevronLeft, label: 'Back', onTap: widget.onBack),
            const SizedBox(width: 12),
          ],
          Expanded(child: Text('Scene', style: T.display32())),
          IconCircleButton(
              icon: LucideIcons.listTree,
              label: 'Scene log',
              onTap: () => showEventLogSheet(context, scene: true)),
        ]),
        const SizedBox(height: 4),
        Text('Camera on one phone, mic on another, one app.', style: T.caption()),
        const SizedBox(height: Sp.s16),
        // A scene that lost its only phones is still on and waiting: show
        // that, not the first-run empty state.
        if (remote.isEmpty && !running && !starting)
          const Entrance(
            child: GlassSurface(
              padding: EdgeInsets.all(24),
              child: EmptyState(
                  icon: LucideIcons.layers,
                  title: 'No phones yet',
                  message:
                      'Join phones, then turn on Camera sharing on one and Microphone sharing on another.'),
            ),
          )
        else ...[
          if (running || starting)
            // What each stream is using now: a stream that ended by itself
            // shows "Not running", not the phone the picker would choose next.
            _Route(
                cam: (v.running || v.starting) && v.nodeId != null
                    ? name(v.nodeId!)
                    : (v.waiting ? 'Waiting' : null),
                camId: (v.running || v.starting) ? v.nodeId : null,
                mic: (s.running || s.starting) && s.nodeId != null
                    ? name(s.nodeId!)
                    : (s.waiting ? 'Waiting' : null),
                micId: (s.running || s.starting) ? s.nodeId : null)
          else ...[
            _Label(icon: LucideIcons.camera, text: 'Camera from'),
            NodePicker(
                nodes: remote,
                sensor: 'camera',
                selected: camSel,
                onSelect: (id) => setState(() => _cam = id)),
            const SizedBox(height: Sp.s8),
            LensPicker(value: _lens, onChanged: (l) => setState(() => _lens = l)),
            const SizedBox(height: Sp.s12),
            _Label(icon: LucideIcons.mic, text: 'Microphone from'),
            NodePicker(
                nodes: remote,
                sensor: 'mic',
                selected: micSel,
                onSelect: (id) => setState(() => _mic = id)),
          ],
          const SizedBox(height: Sp.s12),
          Entrance(child: _Stage(v: v, s: s, name: name)),
          const SizedBox(height: Sp.s12),
          for (final p in problems)
            Padding(
              padding: const EdgeInsets.only(bottom: Sp.s12),
              child: ErrorState(message: p),
            ),
          MeshButton(
            label: running ? 'Stop scene' : (starting ? 'Starting…' : 'Start scene'),
            icon: running ? LucideIcons.square : LucideIcons.play,
            kind: running ? ButtonKind.ink : ButtonKind.accent,
            expand: true,
            onTap: starting
                ? null
                : running
                    ? _stop
                    : (camSel == null || micSel == null)
                        ? null
                        : () => _start(camSel, micSel),
          ),
          if (!running && (cams.isEmpty || mics.isEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  cams.isEmpty && mics.isEmpty
                      ? 'Turn on Camera sharing and Microphone sharing on the phones to start.'
                      : cams.isEmpty
                          ? 'Turn on Camera sharing on a phone to start.'
                          : 'Turn on Microphone sharing on a phone to start.',
                  style: T.caption(),
                  textAlign: TextAlign.center),
            ),
          if (kSentryEnabled) ...[
            const SizedBox(height: Sp.s16),
            SentryCard(
                camName: camSel == null ? 'Camera' : name(camSel),
                micName: micSel == null ? 'Microphone' : name(micSel),
                running: running),
          ],
          const SizedBox(height: Sp.s16),
          _Timeline(entries: cs.scene),
          if (running || v.frame != null || s.labels.isNotEmpty) ...[
            const SizedBox(height: Sp.s12),
            _StreamStats(v: v, s: s),
            const SizedBox(height: Sp.s16),
            ShareBar(
                share: share, names: name, title: 'Who processed · camera + mic · last 10 s'),
          ],
        ],
      ],
    );
    if (!kSentryEnabled) return list;
    // A Sentry alert stays on top of the screen however far it is scrolled.
    return Stack(children: [
      Positioned.fill(child: list),
      Positioned(
        top: top + 8,
        left: Sp.screen,
        right: Sp.screen,
        child: AnimatedSwitcher(
          duration: Dur.page,
          switchInCurve: kEase,
          switchOutCurve: kEase,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
                position: Tween(begin: const Offset(0, -0.4), end: Offset.zero).animate(a),
                child: child),
          ),
          child: banner == null
              ? const SizedBox.shrink()
              : SentryBanner(
                  key: ValueKey(banner.at),
                  alert: banner,
                  onDismiss: ref.read(sentryProvider.notifier).dismiss),
        ),
      ),
    ]);
  }

  Future<void> _start(String cam, String mic) => Future.wait([
        ref.read(visionProvider.notifier).start(cam, extra: {'lens': _lens}),
        ref.read(soundProvider.notifier).start(mic),
      ]);

  Future<void> _stop() => Future.wait([
        ref.read(visionProvider.notifier).stop(),
        ref.read(soundProvider.notifier).stop(),
      ]);
}

class _Label extends StatelessWidget {
  const _Label({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6, left: 2),
        child: Row(children: [
          Icon(icon, size: 14, color: C.ink2),
          const SizedBox(width: 6),
          Text(text, style: T.caption()),
        ]),
      );
}

/// While a scene runs: which phone is the eyes and which the ears.
class _Route extends StatelessWidget {
  const _Route({this.cam, this.camId, this.mic, this.micId});
  final String? cam, camId, mic, micId;

  Widget _chip(IconData icon, String? name, String? id) => Flexible(
        child: Container(
          height: 36,
          padding: const EdgeInsets.fromLTRB(10, 0, 12, 0),
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(R.pill),
              border: Border.all(color: Colors.white.withValues(alpha: 0.85))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15, color: C.ink),
            const SizedBox(width: 6),
            if (id != null) ...[
              Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: nodeColor(id), shape: BoxShape.circle)),
              const SizedBox(width: 6),
            ],
            Flexible(
                child: Text(name ?? 'Not running',
                    style: T.chip(), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(children: [
        _chip(LucideIcons.camera, cam, camId),
        const SizedBox(width: 8),
        _chip(LucideIcons.mic, mic, micId),
      ]);
}

/// Camera frame and what the microphone hears, side by side.
class _Stage extends StatelessWidget {
  const _Stage({required this.v, required this.s, required this.name});
  final LiveState v, s;
  final String Function(String) name;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final frameW = (c.maxWidth - Sp.s12) * 0.56;
      final h = (frameW - 12) * 4 / 3 + 12;
      return SizedBox(
        height: h,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: frameW, child: LiveFrame(v: v, name: name)),
          const SizedBox(width: Sp.s12),
          Expanded(child: _HearingPanel(s: s, name: name)),
        ]),
      );
    });
  }
}

/// What the microphone hears: the dominant sound large, the runners-up small,
/// and which device computed it. As tall as the camera frame beside it.
class _HearingPanel extends StatelessWidget {
  const _HearingPanel({required this.s, required this.name});
  final LiveState s;
  final String Function(String) name;

  static String _pct(double v) => '${(v * 100).round()}%';

  /// Two lines for a long sound name when they fit above the bar and
  /// percentage, else one (small phones with large text).
  static int _heroLines(BuildContext context, SoundLabel top, BoxConstraints box) {
    final scaler = MediaQuery.textScalerOf(context);
    double height(String text, TextStyle style, int lines) => (TextPainter(
            text: TextSpan(text: text, style: style),
            textScaler: scaler,
            maxLines: lines,
            textDirection: TextDirection.ltr)
          ..layout(maxWidth: box.maxWidth))
        .height;
    final rest = 8 + 6 + 6 + height(_pct(top.score), T.tabular(T.caption(C.ink)), 1);
    return height(top.label, T.title18(), 2) + rest <= box.maxHeight ? 2 : 1;
  }

  @override
  Widget build(BuildContext context) {
    final top = s.labels.firstOrNull;
    final by = s.computedBy;
    return GlassSurface(
      radius: R.tile,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(LucideIcons.mic, size: 14, color: C.ink2),
          const SizedBox(width: 6),
          Expanded(
              child: Text('Hearing',
                  style: T.caption(C.ink2), maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (s.running) const StatusDot(color: C.ok, size: 7, pulse: true),
        ]),
        const SizedBox(height: 12),
        Expanded(
          // A guard only: rows are counted to fit, so nothing is cut mid-row.
          child: ClipRect(
            child: s.starting
                ? const Align(
                    alignment: Alignment.topLeft, child: SkeletonGlass(height: 64, radius: 16))
                : top == null
                    ? Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(LucideIcons.mic, size: 22, color: C.ink3),
                          const SizedBox(height: 8),
                          Text(s.running ? 'Quiet right now' : 'Not listening yet',
                              style: T.caption(), textAlign: TextAlign.center),
                        ]),
                      )
                    : LayoutBuilder(builder: (context, box) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(top.label,
                            style: T.title18(),
                            maxLines: _heroLines(context, top, box),
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 8),
                        _Bar(value: top.score),
                        const SizedBox(height: 6),
                        Text(_pct(top.score),
                            style: T.tabular(T.caption(C.ink)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        Expanded(
                          child: LayoutBuilder(builder: (context, box) {
                            final rowH = MediaQuery.textScalerOf(context).scale(13) * 1.4 + 8;
                            final rest = s.labels.skip(1).take((box.maxHeight / rowH).floor());
                            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              for (final l in rest)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Row(children: [
                                    Expanded(
                                        child: Text(l.label,
                                            style: T.caption(C.ink2),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis)),
                                    const SizedBox(width: 8),
                                    Text(_pct(l.score), style: T.tabular(T.caption(C.ink2))),
                                  ]),
                                ),
                            ]);
                          }),
                        ),
                      ])),
          ),
        ),
        if (by != null && (s.running || top != null)) ...[
          const SizedBox(height: 10),
          Text('Computed on', style: T.caption(C.ink3)),
          const SizedBox(height: 2),
          // One line: clips move between phones every few seconds, so a name
          // that wrapped would make the card jump on each change.
          Row(children: [
            Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: nodeColor(by), shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Expanded(
                child: Text(name(by),
                    style: T.chip(), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ]),
        ],
      ]),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value});
  final double value;
  @override
  Widget build(BuildContext context) => Container(
        height: 6,
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(3)),
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: Dur.count,
          curve: kEase,
          widthFactor: value.clamp(0.02, 1.0),
          child: Container(
              decoration:
                  BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(3))),
        ),
      );
}

/// The fused scene log: vision and sound events, newest first.
class _Timeline extends StatelessWidget {
  const _Timeline({required this.entries});
  final List<SceneEntry> entries;
  static const _max = 8;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      radius: R.tile,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Timeline', style: T.title18())),
          Text('newest first', style: T.caption()),
        ]),
        const SizedBox(height: 8),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
                'What the camera sees and the microphone hears shows up here, with the phone that sensed it and the phone that computed it.',
                style: T.body14(C.ink2)),
          )
        else
          for (final e in entries.take(_max)) _TimelineRow(e: e),
      ]),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.e});
  final SceneEntry e;

  @override
  Widget build(BuildContext context) {
    final cam = e.source == 'camera', mic = e.source == 'mic', sentry = e.source == 'sentry';
    final move = e.source == 'move';
    final String? how = e.source == null
        ? null
        : move
            ? e.sensorName
        : sentry
            ? '${e.sensorName} · ${e.computedName}'
        : e.sensorName == null
            ? 'computed on ${e.computedName}'
            : e.sensorName == e.computedName
                ? '${e.sensorName} ${cam ? 'camera' : 'mic'} · computed there'
                : '${e.sensorName} ${cam ? 'camera' : 'mic'} → computed on ${e.computedName}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: sentry
                ? C.accentInk
                : cam
                    ? C.ink
                    : (mic ? C.accent : Colors.white.withValues(alpha: 0.8)),
          ),
          child: Icon(
              sentry
                  ? LucideIcons.shieldCheck
                  : move
                      ? LucideIcons.arrowLeftRight
                      : cam
                      ? LucideIcons.camera
                      : (mic ? LucideIcons.mic : LucideIcons.zap),
              size: 15,
              color: sentry ? C.accentFill : ((cam || mic) ? Colors.white : C.ink)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(e.what ?? e.text,
                      style: T.label15(),
                      maxLines: move ? 2 : 1,
                      overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              Text(hhmmss(e.at), style: T.tabular(T.caption())),
            ]),
            if (how != null)
              Text(how, style: T.caption(), maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
    );
  }
}

/// fps, p95 and drops for each of the two streams.
class _StreamStats extends StatelessWidget {
  const _StreamStats({required this.v, required this.s});
  final LiveState v, s;

  Widget _cell(String k, num value, [int decimals = 0]) => SizedBox(
        width: 62,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          TabularNumber(
              value: value, decimals: decimals, style: T.title18(), textAlign: TextAlign.right),
          Text(k, style: T.caption()),
        ]),
      );

  Widget _line(IconData icon, String title, LiveState x) => Row(children: [
        Icon(icon, size: 16, color: C.ink),
        const SizedBox(width: 8),
        Expanded(child: Text(title, style: T.label15())),
        _cell('fps', x.fpsOut, 1),
        _cell('p95 ms', x.p95),
        _cell('dropped', x.dropped),
      ]);

  @override
  Widget build(BuildContext context) => GlassSurface(
        radius: R.small + 8,
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          _line(LucideIcons.camera, 'Vision', v),
          const SizedBox(height: 12),
          _line(LucideIcons.mic, 'Sound', s),
        ]),
      );
}
