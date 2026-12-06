import 'dart:io';
import 'dart:isolate';

import 'package:battery_plus/battery_plus.dart';
import 'package:camera/camera.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mesh_core/mesh_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'ml_provider.dart';

class DeviceProfileState {
  const DeviceProfileState({
    this.nodeId = '',
    this.name = 'This phone',
    this.model = 'unknown',
    this.cores = 1,
    this.benchScore,
    this.benchmarking = true,
    this.ready = false,
  });
  final String nodeId, name, model;
  final int cores;

  /// Null while benchmarking.
  final double? benchScore;
  final bool benchmarking, ready;

  DeviceProfileState copyWith({
    String? nodeId,
    String? name,
    String? model,
    double? benchScore,
    bool? benchmarking,
    bool? ready,
  }) =>
      DeviceProfileState(
        nodeId: nodeId ?? this.nodeId,
        name: name ?? this.name,
        model: model ?? this.model,
        cores: cores,
        benchScore: benchScore ?? this.benchScore,
        benchmarking: benchmarking ?? this.benchmarking,
        ready: ready ?? this.ready,
      );
}

class DeviceProfileController extends Notifier<DeviceProfileState> {
  @override
  DeviceProfileState build() =>
      DeviceProfileState(cores: Platform.numberOfProcessors);

  /// Loads persisted identity then benchmarks once.
  Future<String>? _idLoad;

  /// This phone's stable node id, loaded (or created once) from storage. A join
  /// link opened at launch can arrive before [init] has run; joining with an
  /// empty id made two phones share one id, and the coordinator then refused
  /// the second as a different key for a pinned node.
  Future<String> ensureNodeId() => _idLoad ??= () async {
        final prefs = await SharedPreferences.getInstance();
        var id = prefs.getString('nodeId');
        if (id == null || id.isEmpty) {
          id = const Uuid().v4();
          await prefs.setString('nodeId', id);
        }
        if (state.nodeId.isEmpty) state = state.copyWith(nodeId: id);
        return id;
      }();

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final id = await ensureNodeId();
    var model = Platform.isIOS ? 'iPhone' : 'Android phone';
    try {
      if (Platform.isIOS) {
        final i = await DeviceInfoPlugin().iosInfo;
        model = i.modelName.isNotEmpty ? i.modelName : i.model;
      } else {
        model = (await DeviceInfoPlugin().androidInfo).model;
      }
    } catch (_) {}
    try {
      // iOS simulators (and some tablets) have no camera at all.
      _hasCamera = (await availableCameras()).isNotEmpty;
    } catch (_) {
      _hasCamera = false;
    }
    final name = prefs.getString('deviceName') ?? model;
    state = state.copyWith(nodeId: id, name: name, model: model, ready: true);
    await rerunBenchmark();
  }

  Future<void> rerunBenchmark() async {
    state = DeviceProfileState(
        nodeId: state.nodeId,
        name: state.name,
        model: state.model,
        cores: state.cores,
        benchmarking: true,
        ready: state.ready);
    double s;
    try {
      s = await Isolate.run(runCpuBenchmark);
    } catch (_) {
      s = 1;
    }
    state = state.copyWith(benchScore: s, benchmarking: false);
  }

  Future<void> rename(String name) async {
    final n = name.trim();
    if (n.isEmpty) return;
    state = state.copyWith(name: n);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('deviceName', n);
  }

  bool _hasCamera = true;

  /// Fresh capabilities with live battery.
  Future<Capabilities> buildCaps() async {
    var level = 100;
    var charging = false;
    try {
      final b = Battery();
      level = await b.batteryLevel;
      // Simulators report no battery (-1); treat as mains-powered.
      if (level < 0) level = 100;
      final st = await b.batteryState;
      charging = st == BatteryState.charging || st == BatteryState.full;
    } catch (_) {}
    return Capabilities(
      cpuCores: state.cores,
      benchScore: state.benchScore ?? 1,
      freeRamMb: 0,
      batteryPct: level,
      charging: charging,
      hasCamera: _hasCamera,
      hasMic: true,
      models: ref.read(mlServiceProvider).models,
      networkType: 'wifi',
      deviceModel: state.name,
    );
  }
}

final deviceProfileProvider =
    NotifierProvider<DeviceProfileController, DeviceProfileState>(
        DeviceProfileController.new);
