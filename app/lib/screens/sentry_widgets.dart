import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/sentry.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/icons.dart';
import '../ui/ui.dart';
import 'sheets.dart' show hhmmss;

/// Arms Sentry, picks the rule and shows each half of it lighting up live.
class SentryCard extends ConsumerWidget {
  const SentryCard(
      {super.key, required this.camName, required this.micName, required this.running});
  final String camName, micName;
  final bool running;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sentryProvider);
    final ctl = ref.read(sentryProvider.notifier);
    final status = !s.armed
        ? 'Alert when the devices together notice someone.'
        : running
            ? 'Watching for a person + ${s.preset.hearLabel.toLowerCase()}'
            : 'Armed. Start the scene to watch.';
    return GlassSurface(
      radius: R.tile,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          AnimatedContainer(
            duration: Dur.count,
            curve: kEase,
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: s.armed ? C.accentInk : Colors.white.withValues(alpha: 0.8),
              border: Border.all(color: Colors.white.withValues(alpha: s.armed ? 0 : 0.9)),
            ),
            child: Icon(LucideIcons.shieldCheck,
                size: 20, color: s.armed ? C.accentFill : C.ink),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Sentry', style: T.title18()),
              const SizedBox(height: 2),
              Text(status,
                  style: T.caption(), maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 12),
          MeshToggle(value: s.armed, label: 'Sentry', onChanged: ctl.arm),
        ]),
        AnimatedSize(
          duration: Dur.count,
          curve: kEase,
          alignment: Alignment.topCenter,
          child: !s.armed
              ? const SizedBox(width: double.infinity)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height: 14),
                  GlassSegmented<SentryPreset>(
                      options: SentryPreset.values,
                      value: s.preset,
                      labelOf: (p) => p.hearLabel,
                      onChanged: ctl.setPreset),
                  const SizedBox(height: 12),
                  IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                          child: _Condition(
                              icon: LucideIcons.camera,
                              title: 'Person',
                              device: camName,
                              hit: s.seen?.label)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Center(child: Text('+', style: T.title18(C.ink2))),
                      ),
                      Expanded(
                          child: _Condition(
                              icon: LucideIcons.mic,
                              title: s.preset.hearLabel,
                              device: micName,
                              hit: s.heard?.label)),
                    ]),
                  ),
                  if (s.alerts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(children: [
                      const StatusDot(color: C.accent, size: 7),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                            '${s.alerts.length} ${s.alerts.length == 1 ? 'alert' : 'alerts'} · last ${s.alerts.first.title} at ${hhmmss(s.alerts.first.at)}',
                            style: T.tabular(T.caption(C.ink)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                    ]),
                  ],
                ]),
        ),
      ]),
    );
  }
}

/// One half of the rule; lit while it is satisfied.
class _Condition extends StatelessWidget {
  const _Condition(
      {required this.icon, required this.title, required this.device, required this.hit});
  final IconData icon;
  final String title, device;

  /// The label that satisfied it within the window, or null.
  final String? hit;

  @override
  Widget build(BuildContext context) {
    final lit = hit != null;
    return Semantics(
      container: true,
      label: '$title ${lit ? 'detected: $hit' : 'not detected'}, $device',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: Dur.count,
        curve: kEase,
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          color: lit ? C.accentFill : Colors.white.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(R.small),
          border: Border.all(
              color: lit ? C.accent.withValues(alpha: 0.6) : Colors.white.withValues(alpha: 0.8)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 16, color: lit ? C.accentInk : C.ink2),
            const SizedBox(width: 6),
            Expanded(
                child: Text(lit && hit != title.toLowerCase() ? hit! : title,
                    style: T.label15(lit ? C.accentInk : C.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis)),
            AnimatedOpacity(
              duration: Dur.count,
              opacity: lit ? 1 : 0,
              child: const Icon(LucideIcons.check, size: 16, color: C.accentInk),
            ),
          ]),
          const SizedBox(height: 2),
          Text(device,
              style: T.caption(lit ? C.accentInk.withValues(alpha: 0.72) : C.ink2),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ]),
      ),
    );
  }
}

/// The alert, pinned over the top of the Scene screen. Tap or swipe it up to
/// dismiss; it also hides by itself after [SentryController.bannerFor].
class SentryBanner extends StatelessWidget {
  const SentryBanner({super.key, required this.alert, required this.onDismiss});
  final SentryAlert alert;
  final VoidCallback onDismiss;

  static const _pad = 12.0, _thumb = 64.0, _thumbRadius = 16.0;

  @override
  Widget build(BuildContext context) {
    final snap = alert.snapshot;
    return Dismissible(
      key: ValueKey(alert.at),
      direction: DismissDirection.up,
      onDismissed: (_) => onDismiss(),
      child: Pressable(
        onTap: onDismiss,
        semanticLabel: 'Sentry alert at ${hhmmss(alert.at)}: ${alert.title}. '
            '${alert.sensors}. Tap to dismiss',
        child: Container(
          padding: const EdgeInsets.all(_pad),
          decoration: BoxDecoration(
            color: C.accentInk,
            // Concentric with the snapshot: inner radius + padding.
            borderRadius: BorderRadius.circular(_thumbRadius + _pad),
            boxShadow: [
              BoxShadow(
                  color: C.accentInk.withValues(alpha: 0.18),
                  blurRadius: 20,
                  offset: const Offset(0, 6)),
            ],
          ),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(_thumbRadius),
              child: SizedBox.square(
                dimension: _thumb,
                child: snap == null
                    ? ColoredBox(
                        color: Colors.white.withValues(alpha: 0.08),
                        child: const Icon(LucideIcons.camera, size: 22, color: Colors.white54))
                    : RawImage(image: snap, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(LucideIcons.shieldCheck, size: 13, color: C.accentLight),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('SENTRY ALERT',
                          style: T.caption(C.accentLight)
                              .copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.8),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    const SizedBox(width: 8),
                    Text(hhmmss(alert.at), style: T.tabular(T.caption(C.accentLight))),
                  ]),
                  const SizedBox(height: 3),
                  Text(alert.title,
                      style: T.title18(Colors.white),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(alert.sensors,
                      style: T.caption(Colors.white.withValues(alpha: 0.72)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
