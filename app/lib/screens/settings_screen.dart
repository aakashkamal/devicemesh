import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../services/coordinator_controller.dart';
import '../services/device_profile.dart';
import '../services/providers.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';
import 'sheets.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(deviceProfileProvider);
    final s = ref.watch(coordinatorProvider);
    final top = MediaQuery.paddingOf(context).top;
    return ListView(
      padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, 140),
      children: [
        Text('Settings', style: T.display32()),
        const SizedBox(height: Sp.s20),
        _Group(index: 0, children: [
          _Row(
            label: 'Device name',
            value: p.name,
            trailing: const Icon(LucideIcons.pencil, size: 16, color: C.ink2),
            onTap: () => showRenameSheet(context, ref, p.name),
          ),
          _Row(
            label: 'Benchmark score',
            value: p.benchmarking || p.benchScore == null
                ? 'Measuring…'
                : '${p.benchScore!.toStringAsFixed(1)} · ${p.cores} cores',
            trailing: MeshButton(
                label: 'Re-run',
                kind: ButtonKind.glass,
                height: 36,
                onTap: p.benchmarking
                    ? null
                    : () => ref.read(deviceProfileProvider.notifier).rerunBenchmark()),
          ),
        ]),
        const SizedBox(height: Sp.s12),
        _Group(index: 1, children: [
          _Row(
            label: 'This phone also computes',
            value: s.localCompute ? 'On' : 'Off',
            trailing: MeshToggle(
                value: s.localCompute,
                label: 'This phone also computes',
                onChanged: (v) =>
                    ref.read(coordinatorProvider.notifier).setLocalCompute(v)),
          ),
          _Row(label: 'Network address', value: (s.ip ?? '').isEmpty ? 'Not on Wi-Fi' : '${s.ip}:${s.port}'),
          _Row(label: 'Mesh id', value: s.meshId.isEmpty ? '—' : s.meshId),
        ]),
        const SizedBox(height: Sp.s12),
        _Group(index: 2, children: [
          _Row(
            label: 'Stop the mesh',
            danger: true,
            trailing: const Icon(LucideIcons.logOut, size: 18, color: C.bad),
            onTap: () => showMeshSheet(
              context,
              builder: (ctx) => Column(children: [
                Text('Stop this mesh?', style: T.title22()),
                const SizedBox(height: 8),
                Text('Connected phones will be disconnected.',
                    style: T.body14(C.ink2)),
                const SizedBox(height: 20),
                MeshButton(
                    label: 'Stop mesh',
                    kind: ButtonKind.danger,
                    expand: true,
                    onTap: () async {
                      Navigator.pop(ctx);
                      await ref.read(coordinatorProvider.notifier).stop();
                      ref.read(appRouteProvider.notifier).go(AppRoute.role);
                    }),
                const SizedBox(height: 8),
                MeshButton(
                    label: 'Keep running',
                    kind: ButtonKind.glass,
                    expand: true,
                    onTap: () => Navigator.pop(ctx)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: Sp.s12),
        _Group(index: 3, children: [
          const _Row(label: 'DeviceMesh', value: 'Version 0.1.0'),
          const _Row(label: 'About', value: 'Built with Flutter, mesh_core'),
        ]),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children, required this.index});
  final List<Widget> children;
  final int index;
  @override
  Widget build(BuildContext context) {
    return Entrance(
      index: index,
      child: GlassSurface(
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  color: Colors.white.withValues(alpha: 0.6)),
            children[i],
          ],
        ]),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
      {required this.label,
      this.value,
      this.trailing,
      this.onTap,
      this.danger = false});
  final String label;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(children: [
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: T.label15(danger ? C.bad : C.ink)),
                  if (value != null)
                    Text(value!,
                        style: T.tabular(T.body14(C.ink2)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                ]),
          ),
          ?trailing,
        ]),
      ),
    );
    return onTap == null ? row : Pressable(onTap: onTap, scale: 0.985, child: row);
  }
}
