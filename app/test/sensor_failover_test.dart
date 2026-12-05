import 'package:devicemesh/services/live_controller.dart';
import 'package:devicemesh/services/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mesh_core/mesh_core.dart';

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
}
