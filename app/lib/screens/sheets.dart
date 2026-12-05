import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/coordinator_controller.dart';
import '../services/device_profile.dart';
import '../services/models.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';

String hhmmss(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

void showInviteSheet(BuildContext context, [CoordinatorState? _]) {
  showMeshSheet(context, builder: (_) => const InviteSheet());
}

class InviteSheet extends ConsumerWidget {
  const InviteSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(coordinatorProvider);
    final hasIp = (state.ip ?? '').isNotEmpty && state.inviteUri.isNotEmpty;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Invite a phone', style: T.title22()),
      const SizedBox(height: 4),
      Text('Open DeviceMesh on the other phone, tap Join a mesh and scan.',
          style: T.body14(C.ink2), textAlign: TextAlign.center),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(24)),
        child: hasIp
            ? QrImageView(
                data: state.inviteUri,
                size: 208,
                padding: EdgeInsets.zero,
                backgroundColor: Colors.white,
                eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square, color: C.ink),
                dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square, color: C.ink),
              )
            : const SizedBox(
                width: 208,
                height: 208,
                child: Center(
                    child: Text('No Wi-Fi address found.',
                        style: TextStyle(fontFamily: 'Inter')))),
      ),
      const SizedBox(height: 16),
      Text('Join code', style: T.caption()),
      const SizedBox(height: 4),
      SizedBox(
        width: double.infinity,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(state.joinCode.isEmpty ? '····-····-····-····' : state.joinCode,
              key: const ValueKey('joinCode'),
              style: T.displaySize(30).copyWith(
                  fontFamily: 'InterTight',
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2)),
        ),
      ),
      const SizedBox(height: 4),
      Text(hasIp ? '${state.ip}:${state.port}' : 'Connect to Wi-Fi first',
          style: T.tabular(T.caption())),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
          child: MeshButton(
              label: 'Copy code',
              icon: LucideIcons.copy,
              kind: ButtonKind.glass,
              height: 44,
              onTap: state.joinCode.isEmpty
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: state.joinCode));
                    }),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: MeshButton(
              label: 'New code',
              icon: LucideIcons.refreshCw,
              kind: ButtonKind.glass,
              height: 44,
              onTap: () => ref.read(coordinatorProvider.notifier).rotateCode()),
        ),
      ]),
      const SizedBox(height: 12),
      Text('Both phones must be on the same Wi-Fi.', style: T.caption()),
      if (!state.advertising) ...[
        const SizedBox(height: 12),
        const ErrorState(
            message: 'Nearby discovery is off. The code still works.'),
      ],
    ]);
  }
}

void showEventLogSheet(BuildContext context, {bool scene = false}) {
  showMeshSheet(context, builder: (_) => EventLogSheet(scene: scene));
}

class EventLogSheet extends ConsumerStatefulWidget {
  const EventLogSheet({super.key, this.scene = false});
  final bool scene;
  @override
  ConsumerState<EventLogSheet> createState() => _EventLogSheetState();
}

class _EventLogSheetState extends ConsumerState<EventLogSheet> {
  late bool _scene = widget.scene;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(coordinatorProvider);
    final rows = _scene
        ? [for (final e in s.scene) (e.at, e.text, e.kind)]
        : [for (final e in s.log) (e.at, e.text, e.kind)];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_scene ? 'Scene' : 'Activity', style: T.title22()),
      const SizedBox(height: 12),
      GlassSegmented<bool>(
          options: const [false, true],
          value: _scene,
          labelOf: (v) => v ? 'Scene' : 'Activity',
          onChanged: (v) => setState(() => _scene = v)),
      const SizedBox(height: 16),
      if (rows.isEmpty)
        Center(
            child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: EmptyState(
              icon: _scene ? LucideIcons.eye : LucideIcons.bell,
              title: 'Nothing yet',
              message: _scene
                  ? 'What the phones see and hear shows up here.'
                  : 'Joins, drops and runs show up here.',
              compact: true),
        ))
      else
        for (final l in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              StatusDot(
                  size: 7,
                  color: switch (l.$3) {
                    LogKind.join => C.ok,
                    LogKind.dead => C.bad,
                    LogKind.job => C.ink,
                    LogKind.info => C.ink3,
                  }),
              const SizedBox(width: 8),
              Expanded(child: Text(l.$2, style: T.body14())),
              const SizedBox(width: 8),
              Text(hhmmss(l.$1), style: T.tabular(T.caption())),
            ]),
          ),
    ]);
  }
}

void showNodeSheet(BuildContext context, NodeView n) {
  showMeshSheet(context, builder: (_) => NodeSheet(node: n));
}

class NodeSheet extends StatelessWidget {
  const NodeSheet({super.key, required this.node});
  final NodeView node;

  Widget _cell(String k, String v) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(R.small)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: T.caption()),
            const SizedBox(height: 4),
            Text(v, style: T.tabular(T.title18())),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = node.caps;
    final (label, color) = switch (node.status) {
      NodeLive.alive => ('Online', C.ok),
      NodeLive.suspect => ('Slow to respond', C.warn),
      NodeLive.dead => ('Offline', C.bad),
      NodeLive.left => ('Left', C.ink3),
    };
    final row = const SizedBox(height: 8);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
            child: Text(node.name.isEmpty ? 'Phone' : node.name,
                style: T.title22(), maxLines: 1, overflow: TextOverflow.ellipsis)),
        PillChip(label: label, leading: StatusDot(color: color, size: 7)),
      ]),
      const SizedBox(height: 16),
      Row(children: [
        _cell('Cores', '${c.cpuCores}'),
        const SizedBox(width: 8),
        _cell('Score', node.score.toStringAsFixed(1)),
      ]),
      row,
      Row(children: [
        _cell('Battery', '${c.batteryPct}%${c.charging ? ' · charging' : ''}'),
        const SizedBox(width: 8),
        _cell('Free RAM', c.freeRamMb > 0 ? '${c.freeRamMb} MB' : 'Unknown'),
      ]),
      row,
      Row(children: [
        _cell('Round trip', node.rttMs > 0 ? '${node.rttMs.round()} ms' : '—'),
        const SizedBox(width: 8),
        _cell('Chunks done', '${node.completed}'),
      ]),
      const SizedBox(height: 16),
      Text('Allowed to use', style: T.caption()),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _consent(LucideIcons.camera, 'Camera', node.consent.camera),
        _consent(LucideIcons.mic, 'Microphone', node.consent.mic),
        _consent(LucideIcons.cpu, 'Compute', node.consent.compute),
      ]),
    ]);
  }

  Widget _consent(IconData i, String l, bool on) => PillChip(
        label: l,
        dim: !on,
        leading: Icon(on ? i : LucideIcons.x, size: 14, color: on ? C.ink : C.ink3),
      );
}

void showNodesSheet(BuildContext context, List<NodeView> nodes) {
  showMeshSheet(
      context,
      builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Nodes', style: T.title22()),
            const SizedBox(height: 12),
            if (nodes.isEmpty)
              const EmptyState(
                  icon: LucideIcons.smartphone,
                  title: 'No phones yet',
                  message: 'Show the code to bring one in.',
                  compact: true)
            else
              for (final n in nodes)
                Pressable(
                  onTap: () {
                    Navigator.pop(ctx);
                    showNodeSheet(context, n);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(children: [
                      StatusDot(color: n.alive ? C.ok : C.bad, size: 8),
                      const SizedBox(width: 8),
                      Expanded(child: Text(n.name, style: T.label15())),
                      Text('${n.completed} chunks', style: T.tabular(T.caption())),
                      const SizedBox(width: 8),
                      kChevron,
                    ]),
                  ),
                ),
          ]));
}

void showSecuritySheet(BuildContext context) {
  showMeshSheet(context, builder: (_) => const SecuritySheet());
}

class SecuritySheet extends ConsumerWidget {
  const SecuritySheet({super.key});

  Widget _cell(String k, String v) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(R.small)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: T.caption()),
            const SizedBox(height: 4),
            Text(v, style: T.tabular(T.title18())),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(coordinatorProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Security', style: T.title22())),
        PillChip(
            label: s.secure ? 'Encrypted' : 'Open',
            leading: StatusDot(color: s.secure ? C.ok : C.warn, size: 7)),
      ]),
      const SizedBox(height: 4),
      Text(
          s.secure
              ? 'Phones pair with a one-time code and every message is encrypted.'
              : 'Anyone on this Wi-Fi can join.',
          style: T.body14(C.ink2)),
      const SizedBox(height: 16),
      Row(children: [
        _cell('Rejected attempts', '${s.rejected}'),
        const SizedBox(width: 8),
        _cell('Bad frames', '${s.badFrames}'),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        _cell('Replays blocked', '${s.replays}'),
        const SizedBox(width: 8),
        _cell('Encryption', s.secure ? 'On' : 'Off'),
      ]),
      const SizedBox(height: 16),
      Text('Paired phones', style: T.caption()),
      const SizedBox(height: 8),
      if (s.paired.isEmpty)
        Text('No phones paired yet.', style: T.body14(C.ink2))
      else
        for (final p in s.paired)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              const Icon(LucideIcons.shieldCheck, size: 18, color: C.ink),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(p.name,
                      style: T.label15(), maxLines: 1, overflow: TextOverflow.ellipsis)),
              Text('key ${p.fingerprint}', style: T.tabular(T.caption())),
              // Offline phones can be forgotten; they then need the code again.
              if (!s.nodes.any((n) => n.id == p.id && n.alive))
                TextButton(
                  onPressed: () =>
                      ref.read(coordinatorProvider.notifier).forgetPhone(p.id),
                  child: Text('Forget', style: T.caption(C.bad)),
                ),
            ]),
          ),
    ]);
  }
}

void showRenameSheet(BuildContext context, WidgetRef ref, String current) {
  showMeshSheet(context, builder: (ctx) {
    final ctl = TextEditingController(text: current);
    void save() {
      ref.read(deviceProfileProvider.notifier).rename(ctl.text);
      Navigator.pop(ctx);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Device name', style: T.title22()),
      const SizedBox(height: 4),
      Text('Other phones see this name.', style: T.caption()),
      const SizedBox(height: 16),
      GlassSurface(
        radius: R.small + 4,
        shadow: false,
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Center(
          child: TextField(
            controller: ctl,
            autofocus: true,
            maxLength: 24,
            style: T.body15(),
            cursorColor: C.ink,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => save(),
            inputFormatters: [LengthLimitingTextInputFormatter(24)],
            decoration: const InputDecoration.collapsed(hintText: 'Pixel 7')
                .copyWith(counterText: ''),
          ),
        ),
      ),
      const SizedBox(height: 16),
      MeshButton(label: 'Save', onTap: save, expand: true),
    ]);
  });
}
