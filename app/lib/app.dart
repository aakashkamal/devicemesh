import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
        canPop: route == AppRoute.role || route == AppRoute.coordinator,
        onPopInvokedWithResult: (didPop, _) {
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
