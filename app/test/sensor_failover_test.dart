import 'package:devicemesh/services/coordinator_controller.dart';
import 'package:devicemesh/services/live_controller.dart';
import 'package:devicemesh/services/models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesh_core/mesh_core.dart';

import 'harness.dart' show FakeCoordinator;
import 'new_golden_test.dart' show secureState;

NodeView phone(String id,
        {bool cam = true,
        bool mic = true,
        bool shareCam = true,
        bool shareMic = true,
        NodeLive status = NodeLive.alive,
        bool local = false}) =>
    NodeView(
      id: id,
      name: id,
      caps: Capabilities(cpuCores: 8, benchScore: 10, hasCamera: cam, hasMic: mic),
      consent: Consent(compute: true, camera: shareCam, mic: shareMic),
      status: status,
      isLocal: local,
    );

void main() {
  test('the camera moves to another phone that shares its camera', () {
    final nodes = [phone('oneplus'), phone('tab'), phone('m13', shareCam: false)];
    expect(pickSensorPhone(nodes, 'camera', without: 'oneplus')?.id, 'tab');
  });

  test('never back to the phone that stopped, nor to one not sharing or offline', () {
    final nodes = [
      phone('oneplus'),
      phone('tab', shareCam: false),
      phone('m13', status: NodeLive.dead),
      phone('old', cam: false),
    ];
    expect(pickSensorPhone(nodes, 'camera', without: 'oneplus'), isNull);
  });

  test('prefers a phone that is not the other stream of the scene', () {
    final nodes = [phone('oneplus'), phone('m13'), phone('tab')];
    expect(pickSensorPhone(nodes, 'mic', without: 'oneplus', avoid: 'm13')?.id, 'tab');
    // ...but uses it when it is the only one left.
    expect(pickSensorPhone(nodes.take(2).toList(), 'mic', without: 'oneplus', avoid: 'm13')?.id,
        'm13');
  });

  test('mic follows mic sharing, not camera sharing', () {
    final nodes = [phone('a'), phone('b', shareMic: false), phone('c', shareCam: false)];
    expect(pickSensorPhone(nodes, 'mic', without: 'a')?.id, 'c');
  });

  test('never the coordinator itself (the pickers do not offer it either)', () {
    final nodes = [phone('tab'), phone('coord', local: true)];
    expect(pickSensorPhone(nodes, 'camera', without: 'tab'), isNull);
  });

  test('with no phone to skip, any sharing phone qualifies, whatever its id', () {
    // Regression: resume used '' to mean "skip nobody", which skipped a phone
    // whose id really was empty.
    expect(pickSensorPhone([phone('')], 'camera')?.id, '');
    expect(pickSensorPhone([phone('tab')], 'camera')?.id, 'tab');
  });

  autoResume();
}

/// Records where the stream would start instead of opening a real one.
class RecordingVision extends VisionController {
  final starts = <String>[];
  @override
  Future<void> start(String nodeId, {Map<String, dynamic> extra = const {}}) async {
    starts.add(nodeId);
    state = LiveState(running: true, nodeId: nodeId);
  }
}

class SettableCoordinator extends FakeCoordinator {
  SettableCoordinator(super.s);
  void set(CoordinatorState next) => state = next;
}

void autoResume() {
  group('no phone left to take over', () {
    late ProviderContainer c;
    late RecordingVision vision;
    late SettableCoordinator coord;
    CoordinatorState mesh(List<NodeView> nodes) => secureState(nodes: nodes);

    setUp(() {
      c = ProviderContainer(overrides: [
        coordinatorProvider.overrideWith(
            () => SettableCoordinator(mesh([phone('tab'), phone('m13', shareCam: false)]))),
        visionProvider.overrideWith(RecordingVision.new),
      ]);
      vision = c.read(visionProvider.notifier) as RecordingVision;
      coord = c.read(coordinatorProvider.notifier) as SettableCoordinator;
      c.read(visionProvider);
    });
    tearDown(() => c.dispose());

    test('waits, switching on nothing that is not shared', () async {
      await vision.sensorWentAway('tab', 'node_dead');
      expect(vision.starts, isEmpty, reason: 'the M13 does not share its camera');
      expect(c.read(visionProvider).waiting, isTrue);
      expect(c.read(coordinatorProvider).scene.first.what, 'Camera paused');
      // Other mesh updates that bring no sharing phone change nothing.
      coord.set(mesh([phone('tab', status: NodeLive.dead), phone('m13', shareCam: false)]));
      expect(vision.starts, isEmpty);
    });

    test('resumes on the phone that went offline when it comes back', () async {
      await vision.sensorWentAway('tab', 'node_dead');
      coord.set(mesh([phone('tab'), phone('m13', shareCam: false)]));
      expect(vision.starts, ['tab']);
      expect(c.read(visionProvider).waiting, isFalse);
      expect(c.read(coordinatorProvider).scene.first.what, 'Camera resumed on tab');
    });

    test('resumes on another phone once its owner shares the camera', () async {
      await vision.sensorWentAway('tab', 'consent');
      coord.set(mesh([phone('tab', shareCam: false), phone('m13')]));
      expect(vision.starts, ['m13']);
    });

    test('Stop gives up waiting', () async {
      await vision.sensorWentAway('tab', 'node_dead');
      await vision.stop();
      expect(c.read(visionProvider).waiting, isFalse);
      coord.set(mesh([phone('tab'), phone('m13')]));
      expect(vision.starts, isEmpty);
    });
  });
}
