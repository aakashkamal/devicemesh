import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

import '../services/app_background.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../theme/tokens.dart';
import '../ui/ui.dart';
import 'bench_screen.dart';
import 'coordinator_home.dart';
import 'vision_screen.dart';
import 'settings_screen.dart';

/// Tabs: Mesh, Vision, Bench, Settings (+ Sound pushed from a tile).
class CoordinatorShell extends StatefulWidget {
  const CoordinatorShell({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  State<CoordinatorShell> createState() => _CoordinatorShellState();
}

class _CoordinatorShellState extends State<CoordinatorShell> {
  late int _tab = widget.initialTab;
  bool _sound = false;
  int _prev = 0;

  static const _items = [
    DockItem(LucideIcons.share2, 'Mesh'),
    DockItem(LucideIcons.camera, 'Vision'),
    DockItem(LucideIcons.gauge, 'Bench'),
    DockItem(LucideIcons.settings2, 'Settings'),
  ];

  void _go(int i) => setState(() {
        _prev = _tab;
        _tab = i;
        _sound = false;
      });

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final Widget page = _sound
        ? SoundScreen(
            key: const ValueKey('sound'), onBack: () => setState(() => _sound = false))
        : switch (_tab) {
            0 => CoordinatorHome(
                key: const ValueKey(0),
                onBench: () => _go(2),
                onVision: () => _go(1),
                onSound: () => setState(() => _sound = true)),
            1 => const VisionScreen(key: ValueKey(1)),
            2 => const BenchScreen(key: ValueKey(2)),
            _ => const SettingsScreen(key: ValueKey(3)),
          };
    return PopScope(
      // Never let Back finish the activity: that would stop the mesh.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_sound) {
          setState(() => _sound = false);
        } else if (_tab != 0) {
          _go(0);
        } else {
          moveAppToBackground();
        }
      },
      child: MeshScaffold(
        child: Stack(children: [
          Positioned.fill(
            child: PageTransitionSwitcher(
              duration: Dur.page,
              reverse: _tab < _prev,
              transitionBuilder: (child, a, b) => FadeThroughTransition(
                  animation: a,
                  secondaryAnimation: b,
                  fillColor: Colors.transparent,
                  child: child),
              child: page,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 20 + bottom,
            child: Center(
                child: FloatingDock(items: _items, index: _tab, onChanged: _go)),
          ),
        ]),
      ),
    );
  }
}
