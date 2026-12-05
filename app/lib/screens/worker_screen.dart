import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ui/icons.dart';

import '../sensors/camera_source.dart';
import '../sensors/mic_source.dart';
import '../services/providers.dart';
import '../services/worker_controller.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';

/// Live camera thumbnail; tests override with a placeholder.
final previewBuilderProvider = Provider<Widget Function()>((ref) {
  return () => StreamBuilder<CameraController?>(
        stream: CameraSource.active.stream,
        initialData: CameraSource.active.value,
        builder: (_, snap) {
          final c = snap.data;
          if (c == null || !c.value.isInitialized) {
            return const ColoredBox(color: C.ink);
          }
          return FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
                width: c.value.previewSize?.height ?? 1,
                height: c.value.previewSize?.width ?? 1,
                child: CameraPreview(c)),
          );
        },
      );
});

class _LevelMeter extends StatelessWidget {
  const _LevelMeter();
  @override
  Widget build(BuildContext context) => StreamBuilder<double>(
        stream: MicSource.level.stream,
        initialData: 0,
        builder: (_, snap) => Container(
          width: 64,
          height: 4,
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(2)),
          alignment: Alignment.centerLeft,
          child: AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 120),
            widthFactor: (snap.data ?? 0).clamp(0.02, 1.0),
            child: Container(
                decoration: BoxDecoration(
                    color: C.accent, borderRadius: BorderRadius.circular(2))),
          ),
        ),
      );
}

class WorkerScreen extends ConsumerWidget {
  const WorkerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(workerProvider);
    final ctl = ref.read(workerProvider.notifier);
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;

    final (RingMode mode, String caption, Color dot) = switch (s.status) {
      WorkerStatus.working => (RingMode.working, 'Working', C.ok),
      WorkerStatus.idle => (RingMode.idle, 'Idle — waiting for work', C.ok),
      WorkerStatus.connecting => (RingMode.connecting, 'Connecting…', C.warn),
      WorkerStatus.disconnected => (RingMode.bad, 'Reconnecting…', C.bad),
      WorkerStatus.coordinatorLost => (RingMode.bad, 'Coordinator lost — reconnecting', C.warn),
      WorkerStatus.rejected => (RingMode.bad, 'Not allowed to join — wrong or expired code', C.bad),
    };
    // A latency is only true while connected; offline it would be stale.
    final live = s.status == WorkerStatus.idle || s.status == WorkerStatus.working;
    final title = s.rttMs == null || !live
        ? s.coordinatorName
        : '${s.coordinatorName} · ${s.rttMs} ms';

    void consent(String k, bool v) => ctl.setConsent(switch (k) {
          'camera' => s.consent.copyWith(camera: v),
          'mic' => s.consent.copyWith(mic: v),
          _ => s.consent.copyWith(compute: v),
        });

    // Short titles: the compact tile shrinks a title that does not fit, and
    // "Microphone" came out smaller than its neighbours on narrow phones.
    Widget tile(int i, IconData icon, String t, String full, String k, bool on) => Expanded(
          child: MeshTile(
            index: i,
            compact: true,
            icon: icon,
            title: t,
            dim: !on,
            control: MeshToggle(
                value: on, label: '$full sharing', onChanged: (v) => consent(k, v)),
          ),
        );

    return MeshScaffold(
      child: Padding(
        padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, bottom + 16),
        child: Column(children: [
          PillChip(
            label: title.isEmpty ? 'Mesh' : title,
            leading: StatusDot(
                color: dot, size: 7, pulse: s.status == WorkerStatus.working),
          ),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  StatusRing(
                    mode: mode,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      TabularNumber(value: s.chunksDone, style: T.display56()),
                      const SizedBox(height: 6),
                      // Wide enough for the idle caption on one line even at
                      // a larger system font (tablets); long ones still wrap.
                      SizedBox(
                        width: 200,
                        child: Text(caption,
                            style: T.body14(C.ink2), textAlign: TextAlign.center),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  Text(
                      s.lastTaskMs == null
                          ? 'No tasks yet'
                          : 'Last task · ${s.lastTaskMs} ms · chunk #${s.chunksDone}',
                      style: T.tabular(T.caption())),
                ]),
              ),
            ),
          ),
          if (s.sharing != Sharing.none) ...[
            GlassSurface(
              radius: 22,
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                if (s.sharing == Sharing.camera)
                  ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                          width: 56, height: 56, child: ref.watch(previewBuilderProvider)()))
                else
                  Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(14)),
                      child: const Icon(LucideIcons.mic, color: C.ink, size: 22)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                            s.sharing == Sharing.camera
                                ? 'Sharing camera · ${s.fps} fps'
                                : 'Sharing microphone',
                            style: T.tabular(T.label15())),
                        const SizedBox(height: 6),
                        if (s.sharing == Sharing.mic)
                          const _LevelMeter()
                        else
                          Text('The coordinator can see this view', style: T.caption()),
                      ]),
                ),
                const StatusDot(color: C.ok, size: 7, pulse: true),
                const SizedBox(width: 8),
              ]),
            ),
            const SizedBox(height: Sp.s12),
          ],
          Row(children: [
            tile(0, LucideIcons.camera, 'Camera', 'Camera', 'camera', s.consent.camera),
            const SizedBox(width: Sp.s12),
            tile(1, LucideIcons.mic, 'Mic', 'Microphone', 'mic', s.consent.mic),
            const SizedBox(width: Sp.s12),
            tile(2, LucideIcons.cpu, 'Compute', 'Compute', 'compute', s.consent.compute),
          ]),
          if (s.message != null) ...[
            const SizedBox(height: Sp.s8),
            Text(s.message!, style: T.caption(C.bad), textAlign: TextAlign.center),
          ],
          const SizedBox(height: Sp.s16),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            PillChip(
                label: '${s.battery}%',
                leading: Icon(
                    s.charging ? LucideIcons.batteryCharging : LucideIcons.battery,
                    size: 14,
                    color: C.ink)),
            PillChip(label: 'Score ${s.score.toStringAsFixed(1)}'),
            PillChip(label: '${s.cores} cores'),
          ]),
          const SizedBox(height: Sp.s8),
          if (s.status == WorkerStatus.rejected)
            MeshButton(
              label: 'Scan again',
              icon: LucideIcons.scan,
              kind: ButtonKind.accent,
              onTap: () async {
                await ctl.leave();
                ref.read(appRouteProvider.notifier).go(AppRoute.join);
              },
            ),
          Pressable(
            minSize: const Size(44, 44),
            onTap: () async {
              await ctl.leave();
              ref.read(appRouteProvider.notifier).go(AppRoute.role);
            },
            semanticLabel: 'Leave mesh',
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Leave mesh', style: T.label15(C.bad)),
            ),
          ),
        ]),
      ),
    );
  }
}
