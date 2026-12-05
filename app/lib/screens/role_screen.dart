import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ui/icons.dart';

import '../services/coordinator_controller.dart';
import '../services/device_profile.dart';
import '../services/providers.dart';
import '../services/worker_controller.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';
import 'sheets.dart';

class RoleScreen extends ConsumerWidget {
  const RoleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(deviceProfileProvider);
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return MeshScaffold(
      child: Padding(
        padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, bottom + 20),
        child: Column(children: [
          Row(children: [
            Text('DM', style: T.display32()),
            const SizedBox(width: 16),
            // Expanded + Align, not Spacer + Flexible: those split the row in
            // half and left the chip floating mid-screen.
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: PillChip(
                  label: p.name,
                  trailingIcon: LucideIcons.pencil,
                  semanticLabel: 'Device name ${p.name}. Rename',
                  onTap: () => showRenameSheet(context, ref, p.name),
                ),
              ),
            ),
          ]),
          Expanded(
            flex: 11,
            child: Align(
              alignment: const Alignment(0, -0.25),
              child: SizedBox(
                height: 340,
                child: Stack(alignment: Alignment.center, children: [
                  Text('MESH',
                      style: T.displaySize(116, C.ink.withValues(alpha: 0.14)),
                      maxLines: 1),
                  Positioned.fill(
                      child: TopologyView(demo: true, nodes: demoNodes())),
                ]),
              ),
            ),
          ),
          const Spacer(flex: 1),
          Align(
            alignment: Alignment.centerLeft,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Spare phones.\nOne mesh.', style: T.displaySize(40)),
              const SizedBox(height: 8),
              Text(
                  'Pool cameras, mics and compute across phones on the same Wi-Fi.',
                  style: T.body15(C.ink2)),
            ]),
          ),
          const SizedBox(height: Sp.s16),
          Builder(builder: (context) {
            final last = ref.watch(lastInviteProvider).valueOrNull;
            final err = ref.watch(rejoinErrorProvider);
            if (err != null) {
              return Padding(
                  padding: const EdgeInsets.only(bottom: Sp.s12),
                  child: ErrorState(message: err));
            }
            if (last == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: Sp.s12),
              child: MeshButton(
                label: 'Rejoin ${last.name.isEmpty ? last.host : last.name}',
                icon: LucideIcons.history,
                kind: ButtonKind.glass,
                height: 48,
                expand: true,
                onTap: () async {
                  final e = await ref.read(workerProvider.notifier).joinInvite(last);
                  if (e != null) {
                    ref.read(rejoinErrorProvider.notifier).state = e;
                  } else {
                    ref.read(rejoinErrorProvider.notifier).state = null;
                    ref.read(appRouteProvider.notifier).go(AppRoute.worker);
                  }
                },
              ),
            );
          }),
          Row(children: [
            Expanded(
              child: MeshTile(
                index: 0,
                accent: true,
                icon: LucideIcons.network,
                title: 'Start a mesh',
                caption: 'This phone coordinates',
                control: const Icon(LucideIcons.arrowUpRight,
                    size: 20, color: C.accentInk),
                onTap: () {
                  ref.read(coordinatorProvider.notifier).start();
                  ref.read(appRouteProvider.notifier).go(AppRoute.coordinator);
                },
              ),
            ),
            const SizedBox(width: Sp.s12),
            Expanded(
              child: MeshTile(
                index: 1,
                icon: LucideIcons.scan,
                title: 'Join a mesh',
                caption: 'Scan or pick nearby',
                control: const Icon(LucideIcons.arrowUpRight,
                    size: 20, color: C.ink),
                onTap: () =>
                    ref.read(appRouteProvider.notifier).go(AppRoute.join),
              ),
            ),
          ]),
          const SizedBox(height: Sp.s16),
          SizedBox(
            height: 20,
            child: p.benchmarking || p.benchScore == null
                ? const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    SkeletonGlass(width: 190, height: 12, radius: 6)
                  ])
                : Center(
                    child: Text(
                        'This phone · ${p.cores} cores · score ${p.benchScore!.toStringAsFixed(1)}',
                        style: T.tabular(T.caption()))),
          ),
        ]),
      ),
    );
  }
}
