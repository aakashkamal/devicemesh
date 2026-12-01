import 'package:flutter/widgets.dart';

/// Monotonic millisecond clock shared by painters and the packet bus.
abstract final class MeshClock {
  static final Stopwatch _sw = Stopwatch()..start();
  static int get nowMs => _sw.elapsedMilliseconds;
}

/// True when animations should reduce to fades / stand still.
bool reduceMotion(BuildContext c) =>
    MediaQuery.maybeDisableAnimationsOf(c) ?? false;
