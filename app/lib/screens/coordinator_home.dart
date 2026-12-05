import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ui/icons.dart';

import '../services/coordinator_controller.dart';
import '../services/models.dart';
import '../services/providers.dart';
import '../services/worker_controller.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';
import 'sheets.dart';

class CoordinatorHome extends ConsumerWidget {
  const CoordinatorHome(
      {super.key,
      required this.onBench,
      required this.onVision,
      required this.onSound,
      required this.onScene});
  final VoidCallback onBench, onVision, onSound, onScene;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(coordinatorProvider);
    final top = MediaQuery.paddingOf(context).top;
    final h = MediaQuery.sizeOf(context).height;
    final heroH = (h * 0.36).clamp(280.0, 400.0);
    final m = s.metrics;
    final live = s.online;
    return ListView(
      padding: EdgeInsets.fromLTRB(Sp.screen, top + 8, Sp.screen, dockClearance(context, 160)),
      children: [
        Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(color: C.ink, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: TabularNumber(
                value: s.online,
                style: T.title18(Colors.white).copyWith(fontFamily: 'InterTight')),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Mesh · ${s.meshName}',
                      style: T.title18(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text(
                      s.phase == CoordPhase.error
                          ? 'Not running'
                          : 'Coordinating · port ${s.port}',
                      style: T.tabular(T.caption())),
                ]),
          ),
          IconCircleButton(
              icon: LucideIcons.bell,
              label: 'Activity',
              onTap: () => showEventLogSheet(context)),
          const SizedBox(width: 8),
          IconCircleButton(
              icon: LucideIcons.qrCode,
              label: 'Invite a phone',
              onTap: () => showInviteSheet(context)),
        ]),
        const SizedBox(height: Sp.s16),
        if (s.takenOverBy != null) ...[
          _TakenOver(target: s.takenOverBy!),
          const SizedBox(height: Sp.s12),
        ],
        if (s.phase == CoordPhase.error) ...[
          ErrorState(
              message: s.error ?? 'The mesh could not start.',
              onRetry: () => ref.read(coordinatorProvider.notifier).start()),
          const SizedBox(height: Sp.s12),
        ],
        Entrance(
          child: GlassSurface(
            height: heroH,
            child: Stack(children: [
              Positioned.fill(
                child: TopologyView(
                  nodes: s.workers,
                  coordinatorLabel: 'You',
                  onTapNode: (n) => showNodeSheet(context, n),
                ),
              ),
              if (s.workers.isEmpty)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 20,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Waiting for phones', style: T.title18()),
                    const SizedBox(height: 2),
                    Text('Show the code to join', style: T.caption()),
                    const SizedBox(height: 12),
                    MeshButton(
                        label: 'Show the code',
                        icon: LucideIcons.qrCode,
                        height: 44,
                        onTap: () => showInviteSheet(context)),
                  ]),
                ),
            ]),
          ),
        ),
        const SizedBox(height: Sp.s12),
        Entrance(
          index: 1,
          child: Pressable(
            onTap: onBench,
            semanticLabel: 'Open benchmark',
            child: GlassSurface(
              radius: R.pill,
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(children: [
                StatusDot(color: live > 0 ? C.ok : C.ink3, size: 7, pulse: live > 0),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      '${s.online} ${s.online == 1 ? 'node' : 'nodes'} · ${m.throughput.round()}/s · p95 ${m.p95} ms',
                      style: T.tabular(T.label15()),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                kChevron,
              ]),
            ),
          ),
        ),
        const SizedBox(height: Sp.s12),
        _grid(context, [
          MeshTile(
            index: 2,
            accent: live > 0,
            icon: LucideIcons.smartphone,
            title: 'Nodes',
            caption: '$live online · ${s.offline} offline',
            control: Icon(LucideIcons.arrowUpRight,
                size: 20, color: live > 0 ? C.accentInk : C.ink),
            onTap: () => showNodesSheet(context, s.nodes),
          ),
          MeshTile(
            index: 3,
            icon: LucideIcons.camera,
            title: 'Vision',
            caption: 'Detect objects together',
            control: const Icon(LucideIcons.arrowUpRight, size: 20, color: C.ink),
            onTap: onVision,
          ),
          MeshTile(
            index: 4,
            icon: LucideIcons.mic,
            title: 'Sound',
            caption: 'Listen together',
            control: const Icon(LucideIcons.arrowUpRight, size: 20, color: C.ink),
            onTap: onSound,
          ),
          MeshTile(
            index: 5,
            icon: LucideIcons.lock,
            title: 'Security',
            caption: s.secure
                ? '${s.encryption ? 'Paired · encrypted' : 'Paired · Encryption off'}${s.rejected > 0 ? ' · ${s.rejected} rejected' : ''}'
                : 'Open',
            control: const Icon(LucideIcons.arrowUpRight, size: 20, color: C.ink),
            onTap: () => showSecuritySheet(context),
          ),
        ]),
        const SizedBox(height: Sp.s12),
        Entrance(
          index: 6,
          child: Pressable(
            onTap: onScene,
            semanticLabel: 'Open Mesh Scene',
            child: GlassSurface(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(color: C.ink, shape: BoxShape.circle),
                  child: const Icon(LucideIcons.layers, size: 20, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Mesh Scene', style: T.title18()),
                    const SizedBox(height: 2),
                    Text('Camera on one phone, mic on another, one app',
                        style: T.caption(), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ]),
                ),
                const SizedBox(width: 8),
                const Icon(LucideIcons.arrowUpRight, size: 20, color: C.ink),
              ]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _grid(BuildContext context, List<Widget> t) => Column(children: [
        IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: t[0]),
          const SizedBox(width: Sp.s12),
          Expanded(child: t[1]),
        ])),
        const SizedBox(height: Sp.s12),
        IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: t[2]),
          const SizedBox(width: Sp.s12),
          Expanded(child: t[3]),
        ])),
      ]);
}

/// Shown when another phone took over this mesh while this one was away.
class _TakenOver extends ConsumerStatefulWidget {
  const _TakenOver({required this.target});
  final MeshTarget target;
  @override
  ConsumerState<_TakenOver> createState() => _TakenOverState();
}

class _TakenOverState extends ConsumerState<_TakenOver> {
  bool _busy = false;

  Future<void> _join() async {
    // Read every notifier up front: stopping the coordinator removes this
    // banner, so `ref` is unusable after the first await.
    final ctl = ref.read(coordinatorProvider.notifier);
    final worker = ref.read(workerProvider.notifier);
    final route = ref.read(appRouteProvider.notifier);
    final rejoinErr = ref.read(rejoinErrorProvider.notifier);
    final inv = ctl.successorInvite();
    if (inv == null) return;
    setState(() => _busy = true);
    await ctl.stop();
    route.go(AppRoute.worker); // shows "Connecting" while the join runs
    final err = await worker.joinInvite(inv);
    if (err != null) {
      rejoinErr.state = err;
      route.go(AppRoute.role);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: GlassSurface(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(LucideIcons.arrowLeftRight, size: 18, color: C.ink),
            const SizedBox(width: 8),
            Expanded(
                child: Text('${widget.target.name} took over this mesh',
                    style: T.label15(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis)),
          ]),
          const SizedBox(height: 4),
          Text('The phones moved to it while this one was offline. Join it to add this phone back.',
              style: T.caption()),
          const SizedBox(height: 12),
          MeshButton(
              label: _busy ? 'Joining…' : 'Join ${widget.target.name}',
              icon: LucideIcons.logIn,
              height: 44,
              expand: true,
              onTap: _busy ? null : _join),
        ]),
      ),
    );
  }
}
