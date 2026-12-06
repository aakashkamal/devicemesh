import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mesh_core/mesh_core.dart';

import '../ml/image_utils.dart';
import 'coordinator_controller.dart';
import 'models.dart';
import 'sentry.dart';

class Detection {
  const Detection(this.label, this.score, this.box);
  final String label;
  final double score;

  /// x0,y0,x1,y1 normalised to the upright frame.
  final List<double> box;
}

class SoundLabel {
  const SoundLabel(this.label, this.score);
  final String label;
  final double score;
}

/// The phone to take over [sensor] ('camera' or 'mic') from [without]: a worker, alive,
/// has the sensor and shares it; one that is not [avoid] (the other stream's
/// phone in a scene) if there is one.
NodeView? pickSensorPhone(List<NodeView> nodes, String sensor,
    {required String without, String? avoid}) {
  bool ok(NodeView n) =>
      n.id != without &&
      !n.isLocal && // the pickers never offer the coordinator's own sensors
      n.alive &&
      (sensor == 'camera'
          ? n.caps.hasCamera && n.consent.camera
          : n.caps.hasMic && n.consent.mic);
  final options = nodes.where(ok);
  return options.where((n) => n.id != avoid).firstOrNull ?? options.firstOrNull;
}

class LiveState {
  const LiveState({
    this.starting = false,
    this.running = false,
    this.nodeId,
    this.frame,
    this.detections = const [],
    this.labels = const [],
    this.computedBy,
    this.fpsIn = 0,
    this.fpsOut = 0,
    this.p95 = 0,
    this.dropped = 0,
    this.share = const {},
    this.stopReason,
    this.error,
    this.waiting = false,
  });
  final bool starting, running;

  /// The sensor's phone went away and no other phone shares that sensor: the
  /// stream resumes by itself as soon as one does (or Stop gives up).
  final bool waiting;
  final String? nodeId;
  final ui.Image? frame;
  final List<Detection> detections;
  final List<SoundLabel> labels;
  final String? computedBy;
  final double fpsIn, fpsOut;
  final int p95, dropped;

  /// nodeId -> frames in the last 10 s.
  final Map<String, int> share;
  final String? stopReason, error;

  LiveState copyWith({
    bool? starting,
    bool? running,
    String? nodeId,
    ui.Image? frame,
    List<Detection>? detections,
    List<SoundLabel>? labels,
    String? computedBy,
    double? fpsIn,
    double? fpsOut,
    int? p95,
    int? dropped,
    Map<String, int>? share,
    String? stopReason,
    String? error,
    bool? waiting,
    bool clearReason = false,
    bool clearError = false,
  }) =>
      LiveState(
        starting: starting ?? this.starting,
        running: running ?? this.running,
        nodeId: nodeId ?? this.nodeId,
        frame: frame ?? this.frame,
        detections: detections ?? this.detections,
        labels: labels ?? this.labels,
        computedBy: computedBy ?? this.computedBy,
        fpsIn: fpsIn ?? this.fpsIn,
        fpsOut: fpsOut ?? this.fpsOut,
        p95: p95 ?? this.p95,
        dropped: dropped ?? this.dropped,
        share: share ?? this.share,
        stopReason: clearReason ? null : (stopReason ?? this.stopReason),
        error: clearError ? null : (error ?? this.error),
        waiting: waiting ?? this.waiting,
      );
}

abstract class LiveController extends Notifier<LiveState> {
  String get sensor;
  String get kind;
  Map<String, dynamic> get params => const {};

  LiveStream? _s;
  StreamSubscription<LiveResult>? _sub;
  Timer? _tick;
  final _hist = <(int, String)>[];
  final _seen = <String, int>{};
  bool _converting = false;
  int _lastSeq = -1;

  /// Bumped whenever a stream starts or ends, so a frame still being decoded
  /// for an ended stream is dropped instead of reappearing on screen.
  int _gen = 0;

  /// Sensor params of the current stream, to restart it on another phone.
  Map<String, dynamic> _extra = const {};

  /// Reasons a stream ends because its sensor went away, not because anyone
  /// pressed Stop: the stream then moves to another phone sharing the sensor.
  static const _sensorGone = {'consent', 'node_dead', 'node_left'};

  /// Watches the mesh while [LiveState.waiting], to resume on the first phone
  /// that shares the sensor.
  ProviderSubscription<CoordinatorState>? _wait;

  @override
  LiveState build() {
    ref.onDispose(() {
      _tick?.cancel();
      _wait?.close();
    });
    return const LiveState();
  }

  void _stopWaiting() {
    _wait?.close();
    _wait = null;
  }

  CoordinatorController get _cc => ref.read(coordinatorProvider.notifier);

  /// [extra] is merged into the sensor params (e.g. {'lens': 'front'}).
  Future<void> start(String nodeId, {Map<String, dynamic> extra = const {}}) async {
    final c = _cc.coordinator;
    if (c == null || state.running || state.starting) return;
    _stopWaiting();
    state = LiveState(starting: true, nodeId: nodeId);
    _extra = extra;
    _gen++;
    try {
      final s = _s = await c.startSensorStream(
          sensorNodeId: nodeId,
          sensor: sensor,
          processKind: kind,
          params: {...params, ...extra});
      state = state.copyWith(starting: false, running: true);
      _hist.clear();
      _lastSeq = -1;
      _sub = s.results.listen(_onResult);
      _tick = Timer.periodic(const Duration(milliseconds: 500), (_) => _poll(s));
      s.closed.then((reason) {
        if (_s != s) return;
        _tick?.cancel();
        _sub?.cancel();
        _s = null;
        _gen++;
        if (_sensorGone.contains(reason)) {
          sensorWentAway(nodeId, reason);
          return;
        }
        // Rates describe "now": a stopped stream has none. p95 and dropped
        // stay as the summary of the run that just ended.
        state = state.copyWith(
            running: false,
            starting: false,
            stopReason: reason,
            fpsIn: 0,
            fpsOut: 0,
            share: const {});
      });
    } on ConsentDenied {
      state = LiveState(
          error: 'That phone is not sharing its ${sensor == 'camera' ? 'camera' : 'microphone'}.');
    } catch (e) {
      state = LiveState(error: 'Could not start. $e');
    }
  }

  Future<void> stop() async {
    final s = _s;
    if (s == null) {
      // Already ended by itself: Stop acknowledges why, so stop showing it,
      // and stops waiting for a phone to resume on.
      _stopWaiting();
      state = state.copyWith(clearReason: true, waiting: false);
      return;
    }
    await s.stop();
  }

  /// The phone providing the sensor stopped sharing it, went offline or left.
  /// Its last picture is not kept on screen (the owner may have withdrawn it),
  /// and the stream carries on from another phone that shares the sensor,
  /// preferring one that is not already the other stream's sensor.
  @visibleForTesting
  Future<void> sensorWentAway(String oldId, String reason) async {
    final old = state.frame;
    state = LiveState(
        nodeId: oldId, stopReason: reason, p95: state.p95, dropped: state.dropped);
    Future.delayed(const Duration(milliseconds: 200), () => old?.dispose());
    // The other stream of a scene (camera vs mic) keeps its phone if possible.
    final busy = ref.read(this is VisionController ? soundProvider : visionProvider).nodeId;
    final next = pickSensorPhone(ref.read(coordinatorProvider).nodes, sensor,
        without: oldId, avoid: busy);
    final from = _cc.nameOf(oldId);
    final what = sensor == 'camera' ? 'Camera' : 'Mic';
    final why = switch (reason) {
      'consent' => '$from stopped sharing',
      'node_dead' => '$from went offline',
      _ => '$from left the mesh',
    };
    if (next == null) {
      // Nothing is switched on that its owner has not shared: wait for a
      // phone that shares the sensor (this one coming back counts).
      state = state.copyWith(waiting: true);
      final none = 'no other phone shares its ${sensor == 'camera' ? 'camera' : 'microphone'}';
      _cc.addScene('$what paused: $why, $none', LogKind.info, 'move', '$what paused', '$why, $none');
      _wait = ref.listen<CoordinatorState>(coordinatorProvider, (_, cs) => _resume(cs.nodes));
      return;
    }
    _cc.addScene('$what moved to ${next.name}: $why', LogKind.info, 'move',
        '$what moved to ${next.name}', why);
    await start(next.id, extra: _extra);
  }

  /// While waiting, the first phone that shares the sensor picks the stream up.
  void _resume(List<NodeView> nodes) {
    if (!state.waiting || state.running || state.starting) return;
    final busy = ref.read(this is VisionController ? soundProvider : visionProvider).nodeId;
    final next = pickSensorPhone(nodes, sensor, without: '', avoid: busy);
    if (next == null) return;
    // Stop watching first: the timeline row below is itself a mesh update.
    _stopWaiting();
    state = state.copyWith(waiting: false);
    final what = sensor == 'camera' ? 'Camera' : 'Mic';
    _cc.addScene('$what resumed on ${next.name}', LogKind.info, 'move', '$what resumed on ${next.name}',
        '${next.name} shares its ${sensor == 'camera' ? 'camera' : 'microphone'}');
    start(next.id, extra: _extra);
  }

  void _poll(LiveStream s) {
    final st = s.stats;
    final now = DateTime.now().millisecondsSinceEpoch;
    _hist.removeWhere((e) => now - e.$1 > 10000);
    final share = <String, int>{};
    for (final e in _hist) {
      share[e.$2] = (share[e.$2] ?? 0) + 1;
    }
    state = state.copyWith(
        fpsIn: st.fpsIn,
        fpsOut: st.fpsOut,
        p95: st.p95Ms,
        dropped: st.dropped + st.droppedOnDeath,
        share: share);
  }

  void _onResult(LiveResult r) {
    _hist.add((DateTime.now().millisecondsSinceEpoch, r.nodeId));
    // Nodes finish out of order; a late result for an older frame must not
    // overwrite a newer one on screen.
    if (r.seq <= _lastSeq) return;
    _lastSeq = r.seq;
    handle(r);
  }

  void handle(LiveResult r);

  /// Name of the phone whose sensor feeds this stream.
  String get _sensorName => state.nodeId == null ? 'A phone' : _cc.nameOf(state.nodeId!);

  /// Debounced scene entries: [key] re-announces after 4 s of absence.
  void announce(String key, String text, String nodeId) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _seen[key];
    _seen[key] = now;
    if (last == null || now - last > 4000) {
      final by = _cc.nameOf(nodeId);
      final from = state.nodeId == null ? null : _cc.nameOf(state.nodeId!);
      _cc.addScene('$text ($by)', LogKind.info, sensor, text, from, by);
    }
  }

  /// Converts [r]'s frame and publishes it together with [patch], so boxes
  /// are never drawn over a different frame. Skips if a conversion is busy.
  Future<void> showFrame(LiveResult r, int w, int h, int rot,
      {LiveState Function(LiveState s)? patch}) async {
    final d = r.frame ?? r.data;
    if (d == null) {
      if (patch != null) state = patch(state);
      return;
    }
    if (_converting) return;
    _converting = true;
    final gen = _gen;
    try {
      final (uw, uh) = uprightSize(w, h, rot);
      final rgba = await compute(_nv21ToRgbaArgs, <Object>[d, w, h, rot]);
      final im = await _decode(rgba, uw, uh);
      if (gen != _gen) {
        im.dispose();
        return;
      }
      final old = state.frame;
      final next = state.copyWith(frame: im);
      state = patch == null ? next : patch(next);
      Future.delayed(const Duration(milliseconds: 200), () => old?.dispose());
    } catch (_) {} finally {
      _converting = false;
    }
  }

  Future<ui.Image> _decode(Uint8List rgba, int w, int h) {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(
        rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }
}

/// Live boxes below this score are not shown or announced: at the detector's
/// 0.3 floor, low-resolution live frames produce confident-looking nonsense
/// ("bird" for a head). The benchmark still counts from 0.3.
const kLiveMinScore = 0.5;

/// Sound labels below this score are shown in the list but not announced.
const kSoundAnnounceScore = 0.35;

/// Any of the top sound labels at this score or more counts for Sentry (a
/// voice is often second to "Inside, small room").
const kSentryHearScore = 0.3;

class VisionController extends LiveController {
  /// Labels in the previous shown result: an object is announced only when
  /// it is seen in two results in a row, so one-frame flickers stay quiet.
  Set<String> _prev = const {};

  @override
  String get sensor => 'camera';
  @override
  String get kind => 'detect';
  @override
  Map<String, dynamic> get params => const {'fps': 8};

  @override
  void handle(LiveResult r) {
    final objs = (r.output['objects'] as List?) ?? const [];
    final det = [
      for (final o in objs.cast<Map>())
        if ((o['score'] as num) >= kLiveMinScore)
          Detection('${o['label']}', (o['score'] as num).toDouble(),
              [for (final v in o['box'] as List) (v as num).toDouble()])
    ];
    if (r.seq <= 1) _prev = const {}; // a new stream starts fresh
    final now = {for (final d in det) d.label};
    final stable = now.where(_prev.contains).toList();
    for (final l in stable) {
      announce('v:$l', '$l appeared', r.nodeId);
    }
    _prev = now;
    if (kSentryEnabled && stable.isNotEmpty) {
      ref.read(sentryProvider.notifier).onVision(stable, _sensorName, _cc.nameOf(r.nodeId));
    }
    LiveState patch(LiveState s) => s.copyWith(detections: det, computedBy: r.nodeId);
    final w = (r.output['w'] as num?)?.toInt(), h = (r.output['h'] as num?)?.toInt();
    if (w != null && h != null) {
      showFrame(r, w, h, (r.output['rotation'] as num?)?.toInt() ?? 0, patch: patch);
    } else {
      state = patch(state);
    }
  }
}

class SoundController extends LiveController {
  @override
  String get sensor => 'mic';
  @override
  String get kind => 'sound';
  @override
  Map<String, dynamic> get params => const {'sr': 16000};

  @override
  void handle(LiveResult r) {
    final ls = [
      for (final o in ((r.output['labels'] as List?) ?? const []).cast<Map>())
        SoundLabel('${o['label']}', (o['score'] as num).toDouble())
    ];
    state = state.copyWith(labels: ls, computedBy: r.nodeId);
    // "Silence" is the absence of an event, not one: never announced.
    if (ls.isNotEmpty && ls.first.score >= kSoundAnnounceScore && ls.first.label != 'Silence') {
      announce('s:${ls.first.label}', ls.first.label, r.nodeId);
    }
    if (kSentryEnabled) {
      final heard = [for (final l in ls) if (l.score >= kSentryHearScore) l.label];
      if (heard.isNotEmpty) {
        ref.read(sentryProvider.notifier).onSound(heard, _sensorName, _cc.nameOf(r.nodeId));
      }
    }
  }
}

final visionProvider =
    NotifierProvider<VisionController, LiveState>(VisionController.new);
final soundProvider =
    NotifierProvider<SoundController, LiveState>(SoundController.new);

Uint8List _nv21ToRgbaArgs(List<Object> a) =>
    nv21ToRgba(a[0] as Uint8List, a[1] as int, a[2] as int, a[3] as int);
