import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'coordinator_controller.dart';
import 'live_controller.dart';
import 'models.dart';

/// Sentry: an alert when the mesh's devices *together* notice something, e.g.
/// one device's camera sees a person while another device's microphone hears
/// speech. Set to false to remove Sentry from the app entirely (the Scene
/// screen hides its card and the live streams stop feeding it).
const kSentryEnabled = true;

/// What has to be seen and heard, within [SentryEngine.window], to alert.
enum SentryPreset {
  talking(
    'Someone talking',
    'Voice',
    {'person'},
    {
      'Speech',
      'Child speech, kid speaking',
      'Conversation',
      'Narration, monologue',
      'Shout',
      'Bellow',
      'Yell',
      'Children shouting',
      'Screaming',
      'Whispering',
      'Laughter',
    },
  ),
  noise(
    'Someone + loud noise',
    'Loud noise',
    {'person'},
    {
      'Alarm',
      'Car alarm',
      'Siren',
      'Smoke detector, smoke alarm',
      'Fire alarm',
      'Buzzer',
      'Glass',
      'Shatter',
      'Smash, crash',
      'Breaking',
      'Bang',
      'Slam',
      'Knock',
      'Doorbell',
      'Clapping',
    },
  );

  const SentryPreset(this.title, this.hearLabel, this.see, this.hear);

  /// What the rule watches for ("Someone talking").
  final String title;

  /// Short name of the sound condition ("Voice").
  final String hearLabel;

  /// Detector labels (COCO) that satisfy the camera half.
  final Set<String> see;

  /// Sound classes (YAMNet display names) that satisfy the microphone half.
  final Set<String> hear;
}

/// One half of a rule being satisfied: what, when, on which device, computed
/// where.
class SentryHit {
  const SentryHit(this.at, this.label, this.sensorName, this.computedName);
  final DateTime at;
  final String label, sensorName, computedName;
}

/// A fired rule: both halves within the window.
class SentryAlert {
  SentryAlert(this.at, this.seen, this.heard, {this.snapshot});
  final DateTime at;
  final SentryHit seen, heard;

  /// The camera frame at the moment of the alert (in memory only).
  ui.Image? snapshot;

  /// "Person + Speech".
  String get title => '${_cap(seen.label)} + ${heard.label}';

  /// "Galaxy Tab A8 camera + Galaxy M13 mic".
  String get sensors => '${seen.sensorName} camera + ${heard.sensorName} mic';

  /// "computed on OnePlus Nord" or "computed on OnePlus Nord and Galaxy M13".
  String get computed => seen.computedName == heard.computedName
      ? 'computed on ${seen.computedName}'
      : 'computed on ${seen.computedName} and ${heard.computedName}';

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// The rule itself, free of Flutter state so it can be tested exactly.
class SentryEngine {
  SentryEngine({
    this.preset = SentryPreset.talking,
    this.window = const Duration(seconds: 5),
    this.cooldown = const Duration(seconds: 12),
    this.eventGap = const Duration(seconds: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  SentryPreset preset;

  /// Both halves must happen within this time of each other.
  final Duration window;

  /// No second alert this soon after one.
  final Duration cooldown;

  /// How long either half must be absent before an event counts as over.
  /// Longer than [window]: on a real camera a person drops out of detection
  /// for a few seconds now and then, which must not start a new event.
  final Duration eventGap;
  final DateTime Function() _now;

  SentryHit? _seen, _heard;
  DateTime? _lastAlert;

  /// One event, one alert: after an alert the rule waits until the event has
  /// ended (either half absent for longer than [eventGap]) before it can fire
  /// again, so a long conversation raises one alert, not one every cooldown.
  bool _ready = true;

  DateTime get now => _now();

  /// The camera half, if it happened within the window.
  SentryHit? get seen => _fresh(_seen);

  /// The microphone half, if it happened within the window.
  SentryHit? get heard => _fresh(_heard);

  SentryHit? _fresh(SentryHit? h) =>
      h != null && _now().difference(h.at) <= window ? h : null;

  /// Labels the detector is confident about in the latest frame.
  SentryAlert? onVision(Iterable<String> labels, String sensorName, String computedName) {
    final l = labels.where(preset.see.contains).firstOrNull;
    if (l == null) return null;
    _noteGap();
    _seen = SentryHit(_now(), l, sensorName, computedName);
    return _check();
  }

  /// Labels the sound classifier is confident about in the latest window.
  SentryAlert? onSound(Iterable<String> labels, String sensorName, String computedName) {
    final l = labels.where(preset.hear.contains).firstOrNull;
    if (l == null) return null;
    _noteGap();
    _heard = SentryHit(_now(), l, sensorName, computedName);
    return _check();
  }

  /// Before a new hit: if either half had lapsed, the previous event is over.
  void _noteGap() {
    final t = _now();
    bool over(SentryHit? h) => h == null || t.difference(h.at) > eventGap;
    if (over(_seen) || over(_heard)) _ready = true;
  }

  SentryAlert? _check() {
    final s = seen, h = heard;
    if (s == null || h == null || !_ready) return null;
    final t = _now();
    final last = _lastAlert;
    if (last != null && t.difference(last) < cooldown) return null;
    _lastAlert = t;
    _ready = false;
    return SentryAlert(t, s, h);
  }

  /// Forgets both halves and the cooldown (rule changed, re-armed).
  void reset() {
    _seen = _heard = null;
    _lastAlert = null;
    _ready = true;
  }
}

class SentryState {
  const SentryState({
    this.armed = false,
    this.preset = SentryPreset.talking,
    this.seen,
    this.heard,
    this.alerts = const [],
    this.banner,
  });
  final bool armed;
  final SentryPreset preset;
  final SentryHit? seen, heard;

  /// Newest first, at most [SentryController.maxAlerts].
  final List<SentryAlert> alerts;

  /// The alert shown on top of the Scene screen, until dismissed or timed out.
  final SentryAlert? banner;

  SentryState copyWith({
    bool? armed,
    SentryPreset? preset,
    SentryHit? seen,
    SentryHit? heard,
    List<SentryAlert>? alerts,
    SentryAlert? banner,
    bool clearHits = false,
    bool clearBanner = false,
  }) =>
      SentryState(
        armed: armed ?? this.armed,
        preset: preset ?? this.preset,
        seen: clearHits ? null : (seen ?? this.seen),
        heard: clearHits ? null : (heard ?? this.heard),
        alerts: alerts ?? this.alerts,
        banner: clearBanner ? null : (banner ?? this.banner),
      );
}

class SentryController extends Notifier<SentryState> {
  static const maxAlerts = 10;
  static const bannerFor = Duration(seconds: 10);

  /// Test hook for the clock.
  DateTime Function()? clock;

  late final SentryEngine _engine = SentryEngine(now: clock);
  Timer? _tick, _bannerTimer;

  @override
  SentryState build() {
    ref.onDispose(() {
      _tick?.cancel();
      _bannerTimer?.cancel();
      for (final a in state.alerts) {
        a.snapshot?.dispose();
      }
    });
    return const SentryState();
  }

  void arm(bool on) {
    _engine.reset();
    _tick?.cancel();
    // The halves expire with time even when no new results arrive.
    if (on) _tick = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    state = state.copyWith(armed: on, clearHits: true);
  }

  void setPreset(SentryPreset p) {
    _engine
      ..preset = p
      ..reset();
    state = state.copyWith(preset: p, clearHits: true);
  }

  void dismiss() {
    _bannerTimer?.cancel();
    state = state.copyWith(clearBanner: true);
  }

  void onVision(Iterable<String> labels, String sensorName, String computedName) {
    if (!state.armed) return;
    _fire(_engine.onVision(labels, sensorName, computedName));
  }

  void onSound(Iterable<String> labels, String sensorName, String computedName) {
    if (!state.armed) return;
    _fire(_engine.onSound(labels, sensorName, computedName));
  }

  void _refresh() {
    final s = _engine.seen, h = _engine.heard;
    if (s != state.seen || h != state.heard) {
      state = SentryState(
          armed: state.armed,
          preset: state.preset,
          seen: s,
          heard: h,
          alerts: state.alerts,
          banner: state.banner);
    }
  }

  void _fire(SentryAlert? a) {
    if (a == null) {
      _refresh();
      return;
    }
    // Keep the frame of this moment: the live stream disposes its frames.
    a.snapshot = ref.read(visionProvider).frame?.clone();
    final kept = [a, ...state.alerts];
    for (final old in kept.skip(maxAlerts)) {
      old.snapshot?.dispose();
    }
    state = SentryState(
        armed: state.armed,
        preset: state.preset,
        seen: _engine.seen,
        heard: _engine.heard,
        alerts: kept.take(maxAlerts).toList(),
        banner: a);
    ref.read(coordinatorProvider.notifier).addScene(
        '${a.title} (${a.sensors})', LogKind.job, 'sentry', a.title, a.sensors, a.computed, a.at);
    HapticFeedback.heavyImpact();
    _bannerTimer?.cancel();
    _bannerTimer = Timer(bannerFor, dismiss);
  }
}

final sentryProvider = NotifierProvider<SentryController, SentryState>(SentryController.new);
