import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/motion.dart';
import 'models.dart';

enum AppRoute { role, join, coordinator, worker }

class AppRouteNotifier extends Notifier<AppRoute> {
  @override
  AppRoute build() => AppRoute.role;
  void go(AppRoute r) => state = r;
}

final appRouteProvider =
    NotifierProvider<AppRouteNotifier, AppRoute>(AppRouteNotifier.new);

final packetBusProvider = Provider<PacketBus>((ref) => PacketBus());

/// Non-null freezes painter time (golden tests).
final topologyClockProvider = Provider<int?>((ref) => null);

int nowMs() => MeshClock.nowMs;
