import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/device_profile.dart';
import '../services/models.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';

String hhmmss(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

void showInviteSheet(BuildContext context, CoordinatorState s) {
  showMeshSheet(context, builder: (_) => InviteSheet(state: s));
}

class InviteSheet extends StatelessWidget {
  const InviteSheet({super.key, required this.state});
  final CoordinatorState state;

  @override
  Widget build(BuildContext context) {
    final hasIp = (state.ip ?? '').isNotEmpty;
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
                data: state.invitePayload,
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
      Text(hasIp ? '${state.ip}:${state.port}' : 'Connect to Wi-Fi first',
          style: T.label15()),
      const SizedBox(height: 2),
      Text('Both phones must be on the same Wi-Fi.', style: T.caption()),
      if (!state.advertising) ...[
        const SizedBox(height: 12),
        const ErrorState(
            message: 'Nearby discovery is off. The code still works.'),
      ],
    ]);
  }
}

void showEventLogSheet(BuildContext context, List<LogLine> log) {
  showMeshSheet(context, builder: (_) => EventLogSheet(log: log));
}

class EventLogSheet extends StatelessWidget {
  const EventLogSheet({super.key, required this.log});
  final List<LogLine> log;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Activity', style: T.title22()),
      const SizedBox(height: 16),
      if (log.isEmpty)
        const Center(
            child: Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: EmptyState(
              icon: LucideIcons.bell,
              title: 'Nothing yet',
              message: 'Joins, drops and runs show up here.',
              compact: true),
        ))
      else
        for (final l in log)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              StatusDot(
                  size: 7,
                  color: switch (l.kind) {
                    LogKind.join => C.ok,
                    LogKind.dead => C.bad,
                    LogKind.job => C.ink,
                    LogKind.info => C.ink3,
                  }),
              const SizedBox(width: 8),
              Expanded(child: Text(l.text, style: T.body14())),
              const SizedBox(width: 8),
              Text(hhmmss(l.at), style: T.tabular(T.caption())),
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
  showMeshSheet(
      context,
      builder: (_) => Column(children: [
            Text('Open mesh', style: T.title22()),
            const SizedBox(height: 8),
            Text(
                'Anyone on this Wi-Fi who scans the code can join. Pairing with a one-time token arrives in the next build.',
                style: T.body15(C.ink2),
                textAlign: TextAlign.center),
          ]));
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
