import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../services/providers.dart';
import '../services/worker_controller.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';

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
      WorkerStatus.rejected => (RingMode.bad, 'Not allowed to join', C.bad),
    };
    final title = s.rttMs == null
        ? s.coordinatorName
        : '${s.coordinatorName} · ${s.rttMs} ms';

    void consent(String k, bool v) => ctl.setConsent(switch (k) {
          'camera' => s.consent.copyWith(camera: v),
          'mic' => s.consent.copyWith(mic: v),
          _ => s.consent.copyWith(compute: v),
        });

    Widget tile(int i, IconData icon, String t, String k, bool on) => Expanded(
          child: MeshTile(
            index: i,
            compact: true,
            icon: icon,
            title: t,
            dim: !on,
            control: MeshToggle(
                value: on, label: '$t sharing', onChanged: (v) => consent(k, v)),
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
                      SizedBox(
                        width: 170,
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
          Row(children: [
            tile(0, LucideIcons.camera, 'Camera', 'camera', s.consent.camera),
            const SizedBox(width: Sp.s12),
            tile(1, LucideIcons.mic, 'Microphone', 'mic', s.consent.mic),
            const SizedBox(width: Sp.s12),
            tile(2, LucideIcons.cpu, 'Compute', 'compute', s.consent.compute),
          ]),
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
