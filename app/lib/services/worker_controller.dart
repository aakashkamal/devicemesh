import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mesh_core/mesh_core.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'device_profile.dart';
import 'models.dart';
import 'nsd_discovery.dart';

enum CameraPerm { unknown, granted, denied }

class JoinState {
  const JoinState({
    this.meshes = const [],
    this.searching = true,
    this.timedOut = false,
    this.camera = CameraPerm.unknown,
    this.connecting = false,
    this.error,
  });
  final List<MeshTarget> meshes;
  final bool searching, timedOut, connecting;
  final CameraPerm camera;
  final String? error;

  JoinState copyWith({
    List<MeshTarget>? meshes,
    bool? searching,
    bool? timedOut,
    CameraPerm? camera,
    bool? connecting,
    String? error,
    bool clearError = false,
  }) =>
      JoinState(
        meshes: meshes ?? this.meshes,
        searching: searching ?? this.searching,
        timedOut: timedOut ?? this.timedOut,
        camera: camera ?? this.camera,
        connecting: connecting ?? this.connecting,
        error: clearError ? null : (error ?? this.error),
      );
}

class JoinController extends Notifier<JoinState> {
  NsdDiscovery? _nsd;
  StreamSubscription<List<MeshTarget>>? _sub;
  Timer? _timeout;

  @override
  JoinState build() => const JoinState();

  Future<void> begin() async {
    state = const JoinState();
    unawaited(requestCamera());
    final n = _nsd = NsdDiscovery();
    _sub = n.meshes.listen((m) => state = state.copyWith(meshes: m));
    n.errors.listen((e) => state = state.copyWith(
        searching: false, error: 'Could not look for meshes. $e'));
    _timeout = Timer(const Duration(seconds: 8), () {
      state = state.copyWith(searching: false, timedOut: true);
    });
    await n.startBrowse();
  }

  Future<void> requestCamera() async {
    try {
      final s = await Permission.camera.request();
      state = state.copyWith(
          camera: s.isGranted ? CameraPerm.granted : CameraPerm.denied);
    } catch (_) {
      state = state.copyWith(camera: CameraPerm.denied);
    }
  }

  Future<void> openSettings() async {
    await openAppSettings();
  }

  Future<void> end() async {
    _timeout?.cancel();
    await _sub?.cancel();
    await _nsd?.stopBrowse();
    _nsd = null;
  }

  void setConnecting(bool v, {String? error}) => state = state.copyWith(
      connecting: v, error: error, clearError: error == null);
}

enum WorkerStatus { connecting, idle, working, rejected, disconnected }

class WorkerState {
  const WorkerState({
    this.status = WorkerStatus.connecting,
    this.chunksDone = 0,
    this.rttMs,
    this.coordinatorName = '',
    this.consent = const Consent(),
    this.battery = 100,
    this.charging = false,
    this.score = 0,
    this.cores = 1,
    this.lastTaskMs,
  });
  final int? lastTaskMs;
  final WorkerStatus status;
  final int chunksDone;
  final int? rttMs;
  final String coordinatorName;
  final Consent consent;
  final int battery;
  final bool charging;
  final double score;
  final int cores;

  WorkerState copyWith({
    WorkerStatus? status,
    int? chunksDone,
    Consent? consent,
    int? battery,
    bool? charging,
    double? score,
    int? cores,
    String? coordinatorName,
    int? lastTaskMs,
  }) =>
      WorkerState(
        status: status ?? this.status,
        chunksDone: chunksDone ?? this.chunksDone,
        rttMs: rttMs,
        coordinatorName: coordinatorName ?? this.coordinatorName,
        consent: consent ?? this.consent,
        battery: battery ?? this.battery,
        charging: charging ?? this.charging,
        score: score ?? this.score,
        cores: cores ?? this.cores,
        lastTaskMs: lastTaskMs ?? this.lastTaskMs,
      );
}

class WorkerController extends Notifier<WorkerState> {
  MeshWorker? _w;
  StreamSubscription<WorkerEvent>? _sub;
  Timer? _capsTimer, _idleTimer;
  int _running = 0;
  final _startedAt = <String, int>{};

  @override
  WorkerState build() => const WorkerState();

  /// Returns null on success, else a human error.
  Future<String?> join(MeshTarget t) async {
    final profile = ref.read(deviceProfileProvider);
    final ctl = ref.read(deviceProfileProvider.notifier);
    state = WorkerState(
        coordinatorName: t.name,
        score: profile.benchScore ?? 0,
        cores: profile.cores);
    final w = MeshWorker(profile.nodeId, const MeshConfig(),
        capsProvider: ctl.buildCaps);
    w.registerHandler('sim', (input) async {
      final score = ref.read(deviceProfileProvider).benchScore ?? 40;
      final ms = (40 * (40 / max(score, 1))).clamp(20, 160).round();
      await Future<void>.delayed(Duration(milliseconds: ms));
      return const TaskOutput({
        'detections': [
          {'label': 'sim', 'conf': 0.9}
        ]
      });
    });
    _sub = w.events.listen(_onEvent);
    try {
      await w.connect(t.uri);
    } catch (_) {
      await _sub?.cancel();
      return 'Couldn’t reach ${t.name}. Check that you’re on the same Wi-Fi.';
    }
    _w = w;
    try {
      await WakelockPlus.enable();
    } catch (_) {}
    _capsTimer = Timer.periodic(const Duration(seconds: 10), (_) => _refreshCaps());
    _refreshCaps();
    return null;
  }

  Future<void> _refreshCaps() async {
    final p = ref.read(deviceProfileProvider);
    final caps = await ref.read(deviceProfileProvider.notifier).buildCaps();
    state = state.copyWith(
        battery: caps.batteryPct,
        charging: caps.charging,
        score: p.benchScore ?? state.score);
  }

  void _onEvent(WorkerEvent e) {
    switch (e.type) {
      case WorkerEventType.connected:
        state = state.copyWith(status: WorkerStatus.idle);
      case WorkerEventType.disconnected:
        _running = 0;
        if (state.status != WorkerStatus.rejected) {
          state = state.copyWith(status: WorkerStatus.disconnected);
        }
      case WorkerEventType.taskStarted:
        _running++;
        if (e.chunkId != null) _startedAt[e.chunkId!] = DateTime.now().millisecondsSinceEpoch;
        _idleTimer?.cancel();
        state = state.copyWith(status: WorkerStatus.working);
      case WorkerEventType.taskDone:
        _running = max(0, _running - 1);
        final st = _startedAt.remove(e.chunkId);
        state = state.copyWith(
            chunksDone: state.chunksDone + 1,
            lastTaskMs: st == null ? null : DateTime.now().millisecondsSinceEpoch - st);
        if (_running == 0) {
          _idleTimer?.cancel();
          _idleTimer = Timer(const Duration(milliseconds: 600), () {
            if (_running == 0 && state.status == WorkerStatus.working) {
              state = state.copyWith(status: WorkerStatus.idle);
            }
          });
        }
      case WorkerEventType.rejected:
        state = state.copyWith(status: WorkerStatus.rejected);
      case WorkerEventType.failoverStarted || WorkerEventType.promotedToCoordinator:
        break;
    }
  }

  void setConsent(Consent c) {
    HapticFeedback.selectionClick();
    _w?.setConsent(c);
    state = state.copyWith(consent: c);
  }

  Future<void> leave() async {
    _capsTimer?.cancel();
    _idleTimer?.cancel();
    await _sub?.cancel();
    try {
      await _w?.leave();
    } catch (_) {}
    _w = null;
    try {
      await WakelockPlus.disable();
    } catch (_) {}
    state = const WorkerState();
  }
}

final joinProvider =
    NotifierProvider<JoinController, JoinState>(JoinController.new);
final workerProvider =
    NotifierProvider<WorkerController, WorkerState>(WorkerController.new);
