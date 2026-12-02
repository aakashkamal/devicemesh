import 'package:animations/animations.dart';
import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';

import 'services/app_background.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:mesh_core/mesh_core.dart';

import 'services/coordinator_controller.dart';
import 'screens/coordinator_shell.dart';
import 'screens/join_screen.dart';
import 'screens/role_screen.dart';
import 'screens/worker_screen.dart';
import 'services/device_profile.dart';
import 'services/providers.dart';
import 'services/worker_controller.dart';
import 'theme/app_theme.dart';
import 'theme/tokens.dart';

class DeviceMeshApp extends ConsumerStatefulWidget {
  const DeviceMeshApp({super.key});
  @override
  ConsumerState<DeviceMeshApp> createState() => _DeviceMeshAppState();
}

class _DeviceMeshAppState extends ConsumerState<DeviceMeshApp> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(deviceProfileProvider.notifier).init());
    _initLinks();
  }

  StreamSubscription<Uri>? _links;

  Future<void> _initLinks() async {
    try {
      final al = AppLinks();
      final first = await al.getInitialLink();
      if (first != null) _onLink(first);
      _links = al.uriLinkStream.listen(_onLink);
    } catch (_) {}
  }

  String? _lastLink;
  DateTime _lastLinkAt = DateTime(0);

  Future<void> _onLink(Uri u) async {
    if (u.scheme != 'devicemesh') return;
    // App Links can deliver the launch link twice (initial + stream).
    final now = DateTime.now();
    if (u.toString() == _lastLink && now.difference(_lastLinkAt).inSeconds < 10) {
      return;
    }
    _lastLink = u.toString();
    _lastLinkAt = now;
    if (u.host == 'coordinate') {
      ref.read(coordinatorProvider.notifier).start();
      ref.read(appRouteProvider.notifier).go(AppRoute.coordinator);
    } else if (u.host == 'join') {
      try {
        final inv = PairingInvite.fromUri(u);
        // Wait for the device profile (node id) before joining.
        for (var i = 0; i < 40 && !ref.read(deviceProfileProvider).ready; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        final err = await ref.read(workerProvider.notifier).joinInvite(inv);
        if (err == null) {
          ref.read(appRouteProvider.notifier).go(AppRoute.worker);
        } else {
          ref.read(rejoinErrorProvider.notifier).state = err;
        }
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final route = ref.watch(appRouteProvider);
    final page = switch (route) {
      AppRoute.role => const RoleScreen(key: ValueKey('role')),
      AppRoute.join => const JoinScreen(key: ValueKey('join')),
      AppRoute.coordinator => const CoordinatorShell(key: ValueKey('coord')),
      AppRoute.worker => const WorkerScreen(key: ValueKey('worker')),
    };
    return MaterialApp(
      title: 'DeviceMesh',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: PopScope(
        // Coordinator/worker keep running in the background on Back.
        canPop: route == AppRoute.role,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && route == AppRoute.worker) moveAppToBackground();
          if (!didPop && route == AppRoute.join) {
            ref.read(joinProvider.notifier).end();
            ref.read(appRouteProvider.notifier).go(AppRoute.role);
          }
        },
        child: ColoredBox(
          color: C.bgTop,
          child: PageTransitionSwitcher(
            duration: Dur.page,
            transitionBuilder: (child, a, b) => SharedAxisTransition(
                animation: a,
                secondaryAnimation: b,
                transitionType: SharedAxisTransitionType.horizontal,
                fillColor: Colors.transparent,
                child: child),
            child: page,
          ),
        ),
      ),
    );
  }
}
