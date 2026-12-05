import 'dart:io';

import 'package:devicemesh/services/sentry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime t;
  SentryEngine engine({SentryPreset preset = SentryPreset.talking}) =>
      SentryEngine(preset: preset, now: () => t);
  void wait(int ms) => t = t.add(Duration(milliseconds: ms));

  setUp(() => t = DateTime(2026, 12, 6, 10));

  test('fires when the camera sees a person and the mic hears a voice', () {
    final e = engine();
    expect(e.onVision(['person', 'chair'], 'Galaxy Tab A8', 'OnePlus Nord'), isNull);
    wait(1200);
    final a = e.onSound(['Speech'], 'Galaxy M13', 'Galaxy M13')!;
    expect(a.title, 'Person + Speech');
    expect(a.sensors, 'Galaxy Tab A8 camera + Galaxy M13 mic');
    expect(a.computed, 'computed on OnePlus Nord and Galaxy M13');
  });

  test('either order works', () {
    final e = engine();
    expect(e.onSound(['Conversation'], 'Galaxy M13', 'OnePlus Nord'), isNull);
    wait(3000);
    final a = e.onVision(['person'], 'Galaxy Tab A8', 'OnePlus Nord')!;
    expect(a.title, 'Person + Conversation');
    expect(a.computed, 'computed on OnePlus Nord');
  });

  test('halves further apart than the window do not fire', () {
    final e = engine();
    e.onVision(['person'], 'cam', 'a');
    wait(5001);
    expect(e.seen, isNull);
    expect(e.onSound(['Speech'], 'mic', 'b'), isNull);
    expect(e.heard, isNotNull);
  });

  test('labels outside the rule are ignored', () {
    final e = engine();
    expect(e.onVision(['dog', 'cup'], 'cam', 'a'), isNull);
    expect(e.seen, isNull);
    expect(e.onSound(['Music', 'Inside, small room'], 'mic', 'b'), isNull);
    expect(e.heard, isNull);
  });

  test('one alert per event: a long conversation alerts once', () {
    final e = engine();
    e.onVision(['person'], 'cam', 'a');
    expect(e.onSound(['Speech'], 'mic', 'b'), isNotNull);
    // Talking on in view for 40 s: frames and sound windows keep coming.
    for (var i = 0; i < 40; i++) {
      wait(1000);
      expect(e.onVision(['person'], 'cam', 'a'), isNull);
      expect(e.onSound(['Speech'], 'mic', 'b'), isNull, reason: 'same event at ${i + 1} s');
    }
  });

  test('a person dropping out of detection for a few seconds is the same event', () {
    final e = engine();
    e.onVision(['person'], 'cam', 'a');
    expect(e.onSound(['Speech'], 'mic', 'b'), isNotNull);
    for (var i = 0; i < 5; i++) {
      wait(8000); // detector lost the person for 8 s, still talking
      e.onSound(['Speech'], 'mic', 'b');
      expect(e.onVision(['person'], 'cam', 'a'), isNull, reason: 'dropout ${i + 1}');
    }
  });

  test('a new event after a real gap alerts again', () {
    final e = engine();
    e.onVision(['person'], 'cam', 'a');
    expect(e.onSound(['Speech'], 'mic', 'b'), isNotNull);
    wait(13000); // silent and out of view: longer than the event gap and cooldown
    expect(e.onVision(['person'], 'cam', 'a'), isNull, reason: 'the old voice has expired');
    expect(e.onSound(['Yell'], 'mic', 'b')?.title, 'Person + Yell');
  });

  test('cooldown holds even if a new event starts quickly', () {
    final e = engine();
    e.onVision(['person'], 'cam', 'a');
    expect(e.onSound(['Speech'], 'mic', 'b'), isNotNull);
    wait(10500);
    e.onVision(['person'], 'cam', 'a');
    expect(e.onSound(['Speech'], 'mic', 'b'), isNull, reason: '10.5 s < 12 s cooldown');
    wait(2000);
    // Whichever half arrives once the cooldown is over completes the alert.
    final a = e.onVision(['person'], 'cam', 'a') ?? e.onSound(['Speech'], 'mic', 'b');
    expect(a, isNotNull, reason: 'cooldown over, still a new event');
  });

  test('loud-noise rule: a clap or knock with a person in view', () {
    final e = engine(preset: SentryPreset.noise);
    e.onVision(['person'], 'cam', 'a');
    expect(e.onSound(['Speech'], 'mic', 'b'), isNull, reason: 'a voice is not a loud noise');
    expect(e.onSound(['Speech', 'Clapping'], 'mic', 'b')?.title, 'Person + Clapping');
  });

  test('reset forgets both halves and the cooldown', () {
    final e = engine();
    e.onVision(['person'], 'cam', 'a');
    expect(e.onSound(['Speech'], 'mic', 'b'), isNotNull);
    e.reset();
    expect(e.seen, isNull);
    expect(e.heard, isNull);
    e.onVision(['person'], 'cam', 'a');
    expect(e.onSound(['Speech'], 'mic', 'b'), isNotNull, reason: 'no cooldown after reset');
  });

  test('every sound class in the presets exists in the YAMNet label file', () async {
    final labels = (await File('assets/models/yamnet_labels.txt').readAsLines()).toSet();
    for (final p in SentryPreset.values) {
      expect(labels.containsAll(p.hear), isTrue,
          reason: '${p.name}: ${p.hear.difference(labels)} not in yamnet_labels.txt');
    }
    final coco = (await File('assets/models/coco_labels.txt').readAsLines()).toSet();
    for (final p in SentryPreset.values) {
      expect(coco.containsAll(p.see), isTrue);
    }
  });
}
