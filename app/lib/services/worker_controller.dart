import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show WebSocketException;
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mesh_core/mesh_core.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../sensors/camera_source.dart';
import '../sensors/mic_source.dart';
import 'app_background.dart';
import 'device_profile.dart';
import 'coordinator_controller.dart';
import 'ml_provider.dart';
import 'models.dart';
import 'nsd_discovery.dart';
import 'providers.dart';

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

enum WorkerStatus { connecting, idle, working, rejected, disconnected, coordinatorLost }

enum Sharing { none, camera, mic }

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
    this.sharing = Sharing.none,
    this.fps = 0,
    this.message,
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
  final Sharing sharing;
  final int fps;

  /// Inline notice (permission denied etc).
  final String? message;

  WorkerState copyWith({
    WorkerStatus? status,
    int? chunksDone,
    int? rttMs,
    Consent? consent,
    int? battery,
    bool? charging,
    double? score,
    int? cores,
    String? coordinatorName,
    int? lastTaskMs,
    Sharing? sharing,
    int? fps,
    String? message,
    bool clearMessage = false,
  }) =>
      WorkerState(
        status: status ?? this.status,
        chunksDone: chunksDone ?? this.chunksDone,
        rttMs: rttMs ?? this.rttMs,
        coordinatorName: coordinatorName ?? this.coordinatorName,
        consent: consent ?? this.consent,
        battery: battery ?? this.battery,
        charging: charging ?? this.charging,
        score: score ?? this.score,
        cores: cores ?? this.cores,
        lastTaskMs: lastTaskMs ?? this.lastTaskMs,
        sharing: sharing ?? this.sharing,
        fps: fps ?? this.fps,
        message: clearMessage ? null : (message ?? this.message),
      );
}

/// Reports start/stop of a sensor to the UI.
class _Tracked implements SensorSource {
  _Tracked(this.inner, this.onStart, this.onStop);
  final SensorSource inner;
  final void Function(Map<String, dynamic>) onStart;
  final VoidCallback onStop;
  @override
  Stream<SensorFrame> start(Map<String, dynamic> params) {
    onStart(params);
    return inner.start(params);
  }

  @override
  Future<void> stop() async {
    onStop();
    await inner.stop();
  }
}

/// The first coordinator of [meshId] advertised on Nearby within [timeout].
Future<MeshTarget?> findMeshNearby(String meshId,
    {Duration timeout = const Duration(seconds: 5)}) async {
  final n = NsdDiscovery();
  try {
    final hit = n.meshes
        .map((l) => l.where((t) => t.meshId == meshId).firstOrNull)
        .firstWhere((t) => t != null, orElse: () => null)
        .timeout(timeout, onTimeout: () => null);
    await n.startBrowse();
    return await hit;
  } catch (_) {
    return null;
  } finally {
    await n.stopBrowse();
  }
}

/// The saved last invite (for "Rejoin").
Future<PairingInvite?> loadLastInvite() async {
  try {
    final p = await SharedPreferences.getInstance();
    final u = p.getString('lastInvite');
    return u == null ? null : PairingInvite.fromUri(Uri.parse(u));
  } catch (_) {
    return null;
  }
}

final lastInviteProvider =
    FutureProvider.autoDispose<PairingInvite?>((ref) => loadLastInvite());

class WorkerController extends Notifier<WorkerState> {
  MeshWorker? _w;
  StreamSubscription<WorkerEvent>? _sub;
  Timer? _capsTimer, _idleTimer;
  int _running = 0;
  final _startedAt = <String, int>{};
  PairingInvite? _last;

  @override
  WorkerState build() => const WorkerState();

  PairingInvite? get lastInvite => _last;

  /// Returns null on success, else a human error.
  Future<String?> joinInvite(PairingInvite inv, {bool keepRetryFlag = false}) async {
    // One worker per phone: ignore re-entrant joins, replace any old worker
    // (two workers with the same node id would keep displacing each other).
    if (_joining) return null;
    _joining = true;
    if (!keepRetryFlag) _retriedFreshKey = false;
    try {
      await _teardown();
      return await _join(inv);
    } finally {
      _joining = false;
    }
  }

  /// Rejoins the saved mesh. If its coordinator cannot be reached (another
  /// phone may have taken over since), looks on Nearby for whichever phone now
  /// coordinates the same mesh and joins that one with the saved code.
  Future<String?> rejoin(PairingInvite last) async {
    final err = await joinInvite(last);
    if (err == null) return null;
    final t = await findMeshNearby(last.meshId);
    if (t == null || (t.host == last.host && t.port == last.port)) return err;
    // A fresh invite, so the header names the phone that coordinates now.
    return joinInvite(PairingInvite(
        meshId: last.meshId,
        host: t.host,
        port: t.port,
        name: t.name.isEmpty ? last.name : t.name,
        coordinatorPub: t.pub.isEmpty ? last.coordinatorPub : t.pub,
        code: last.code));
  }

  bool _joining = false;
  bool _retriedFreshKey = false;
  Timer? _rttTimer;

  Future<void> _teardown() async {
    _capsTimer?.cancel();
    _rttTimer?.cancel();
    _idleTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    final old = _w;
    _w = null;
    if (old != null) {
      try {
        await old.leave();
      } catch (_) {}
    }
  }

  Future<String?> _join(PairingInvite inv) async {
    _last = inv;
    final profile = ref.read(deviceProfileProvider);
    final ctl = ref.read(deviceProfileProvider.notifier);
    state = WorkerState(
        coordinatorName: inv.name.isEmpty ? 'Mesh' : inv.name,
        score: profile.benchScore ?? 0,
        cores: profile.cores);
    final prefs = await SharedPreferences.getInstance();
    NodeIdentity? id;
    final raw = prefs.getString('identity');
    if (raw != null) {
      try {
        id = await NodeIdentity.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    id ??= await NodeIdentity.generate();
    await prefs.setString('identity', jsonEncode(await id.toJson()));
    final ml = ref.read(mlServiceProvider);
    await ml.load();
    final nodeId = await ctl.ensureNodeId();
    final w = MeshWorker(nodeId, const MeshConfig(enableFailover: true, standbyPort: 47800),
        capsProvider: ctl.buildCaps,
        identity: id,
        logger: kDebugMode ? (m) => debugPrint('DM_W $m') : null);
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
    ml.registerAll(w.registerHandler);
    w.registerSensor(
        'camera',
        _Tracked(
            CameraSource(),
            (p) => state = state.copyWith(
                sharing: Sharing.camera, fps: (p['fps'] as num?)?.toInt() ?? 8),
            () => state = state.copyWith(sharing: Sharing.none)));
    w.registerSensor(
        'mic',
        _Tracked(
            MicSource(),
            (p) => state = state.copyWith(sharing: Sharing.mic),
            () => state = state.copyWith(sharing: Sharing.none)));
    _sub = w.events.listen(_onEvent);
    // A coordinator busy pairing other phones (or flooded) answers slowly or
    // with 503; retry a few times before giving up.
    Object? lastErr;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        await w.connect(inv.wsUri, invite: inv);
        lastErr = null;
        break;
      } catch (e) {
        lastErr = e;
        final retryable = e is TimeoutException ||
            (e is WebSocketException && e.message.contains('503'));
        if (!retryable) break;
        await Future<void>.delayed(Duration(seconds: 1 + attempt));
      }
    }
    if (lastErr != null) {
      await _sub?.cancel();
      _sub = null;
      try {
        await w.leave(); // releases the standby listener
      } catch (_) {}
      final who = inv.name.isEmpty ? inv.host : inv.name;
      if (lastErr is WebSocketException && lastErr.message.contains('503')) {
        return '$who is busy pairing other phones. Try again in a few seconds.';
      }
      return 'Couldn’t reach $who. Check that you’re on the same Wi-Fi.'
          '${defaultTargetPlatform == TargetPlatform.iOS ? ' On iPhone, also allow Settings › Privacy & Security › Local Network › DeviceMesh.' : ''}';
    }
    _w = w;
    await prefs.setString('lastInvite', inv.toUri().toString());
    try {
      await WakelockPlus.enable();
    } catch (_) {}
    unawaited(startMeshService(
        'Working for ${inv.name.isEmpty ? 'a mesh' : inv.name}'));
    _capsTimer = Timer.periodic(const Duration(seconds: 10), (_) => _refreshCaps());
    _rttTimer?.cancel();
    _rttTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final r = _w?.coordinatorRttMs;
      if (r != null && r > 0) state = state.copyWith(rttMs: r.round());
    });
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
        // After a takeover the coordinator is another phone: name it.
        final name = _w?.invite?.name ?? '';
        state = state.copyWith(
            status: WorkerStatus.idle,
            coordinatorName: name.isEmpty ? null : name);
        // After a takeover the worker is on a new coordinator; keep "Rejoin"
        // pointing at it.
        // Compare the whole invite: a takeover can keep host and port but
        // change the coordinator key, and a rotation changes the code.
        final inv = _w?.invite;
        if (inv != null && inv.toUri().toString() != _last?.toUri().toString()) {
          _last = inv;
          unawaited(SharedPreferences.getInstance()
              .then((p) => p.setString('lastInvite', inv.toUri().toString())));
        }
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
      case WorkerEventType.taskCancelled:
        _running = max(0, _running - 1);
        _startedAt.remove(e.chunkId);
        if (_running == 0) {
          _idleTimer?.cancel();
          _idleTimer = Timer(const Duration(milliseconds: 600), () {
            if (_running == 0 && state.status == WorkerStatus.working) {
              state = state.copyWith(status: WorkerStatus.idle);
            }
          });
        }
      case WorkerEventType.rejected:
        // A saved invite can hold a stale coordinator key (the mesh moved to
        // another phone, or the original coordinator restarted). Refresh the
        // key from the coordinator and try once more before giving up.
        final last = _last;
        if (last != null && !_retriedFreshKey) {
          _retriedFreshKey = true;
          unawaited(() async {
            final fresh = await last.refreshed();
            if (fresh != null && fresh.coordinatorPub != last.coordinatorPub) {
              final err = await joinInvite(fresh, keepRetryFlag: true);
              if (err == null) return;
            }
            state = state.copyWith(status: WorkerStatus.rejected);
          }());
          return;
        }
        state = state.copyWith(status: WorkerStatus.rejected);
      case WorkerEventType.failoverStarted:
        state = state.copyWith(status: WorkerStatus.coordinatorLost);
      case WorkerEventType.promotedToCoordinator:
        // This phone now runs the mesh: hand the live coordinator to the
        // coordinator UI and switch screens. The worker has already halted.
        final c = e.coordinator;
        if (c != null) unawaited(_takeOver(c));
    }
  }

  Future<void> _takeOver(MeshCoordinator c) async {
    _capsTimer?.cancel();
    _rttTimer?.cancel();
    _idleTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    _w = null; // halted by the promotion; leave() would only send LEAVE
    _running = 0;
    _startedAt.clear();
    state = const WorkerState();
    await ref.read(coordinatorProvider.notifier).adopt(c);
    ref.read(appRouteProvider.notifier).go(AppRoute.coordinator);
  }

  Future<void> setConsent(Consent c) async {
    HapticFeedback.selectionClick();
    String? msg;
    var next = c;
    if (c.camera && !state.consent.camera) {
      final ok = await _ask(Permission.camera);
      if (!ok) {
        next = next.copyWith(camera: false);
        msg = 'Camera permission is off. Allow it in Android settings.';
      }
    }
    if (c.mic && !state.consent.mic) {
      final ok = await _ask(Permission.microphone);
      if (!ok) {
        next = next.copyWith(mic: false);
        msg = 'Microphone permission is off. Allow it in Android settings.';
      }
    }
    _w?.setConsent(next);
    state = state.copyWith(consent: next, message: msg, clearMessage: msg == null);
  }

  Future<bool> _ask(Permission p) async {
    try {
      return (await p.request()).isGranted;
    } catch (_) {
      return false;
    }
  }

  Future<void> leave() async {
    await _teardown();
    unawaited(stopMeshService());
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

/// Error from a failed one-tap rejoin (role screen).
final rejoinErrorProvider = StateProvider<String?>((ref) => null);
