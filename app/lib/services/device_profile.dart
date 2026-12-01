import 'dart:io';
import 'dart:isolate';

import 'package:battery_plus/battery_plus.dart';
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
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('nodeId');
    if (id == null) {
      id = const Uuid().v4();
      await prefs.setString('nodeId', id);
    }
    var model = 'Android phone';
    try {
      final a = await DeviceInfoPlugin().androidInfo;
      model = a.model;
    } catch (_) {}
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
      s = await Isolate.run(() => runCpuBenchmark());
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

  /// Fresh capabilities with live battery.
  Future<Capabilities> buildCaps() async {
    var level = 100;
    var charging = false;
    try {
      final b = Battery();
      level = await b.batteryLevel;
      final st = await b.batteryState;
      charging = st == BatteryState.charging || st == BatteryState.full;
    } catch (_) {}
    return Capabilities(
      cpuCores: state.cores,
      benchScore: state.benchScore ?? 1,
      freeRamMb: 0,
      batteryPct: level,
      charging: charging,
      hasCamera: true,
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
