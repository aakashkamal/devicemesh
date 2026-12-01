import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';

class _Placeholder extends StatelessWidget {
  const _Placeholder(
      {required this.icon, required this.title, required this.text, this.onBack});
  final IconData icon;
  final String title, text;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return ListView(
      padding: EdgeInsets.fromLTRB(Sp.screen, top + 12, Sp.screen, 140),
      children: [
        Row(children: [
          if (onBack != null) ...[
            IconCircleButton(
                icon: LucideIcons.chevronLeft, label: 'Back', onTap: onBack),
            const SizedBox(width: 12),
          ],
          Text(title, style: T.title22()),
        ]),
        const SizedBox(height: Sp.s24),
        Entrance(
          child: GlassSurface(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.8),
                    border: Border.all(color: Colors.white)),
                child: Icon(icon, size: 24, color: C.ink),
              ),
              const SizedBox(height: 16),
              Text(title, style: T.title22()),
              const SizedBox(height: 8),
              Text(text,
                  style: T.body15(C.ink2), textAlign: TextAlign.center),
              const SizedBox(height: 24),
              const MeshButton(
                  label: 'Coming in the next build',
                  kind: ButtonKind.accent,
                  expand: true),
            ]),
          ),
        ),
      ],
    );
  }
}

class VisionScreen extends StatelessWidget {
  const VisionScreen({super.key});
  @override
  Widget build(BuildContext context) => const _Placeholder(
      icon: LucideIcons.camera,
      title: 'Vision',
      text: 'Phones will share what their cameras see and run detection across the mesh.');
}

class SoundScreen extends StatelessWidget {
  const SoundScreen({super.key, this.onBack});
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => _Placeholder(
      icon: LucideIcons.mic,
      title: 'Sound',
      text: 'Microphones across the room will listen together and tell you what they hear.',
      onBack: onBack);
}
