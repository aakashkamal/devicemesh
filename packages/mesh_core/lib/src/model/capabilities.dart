/// Static + dynamic description of a device.
class Capabilities {
  /// Creates capabilities.
  const Capabilities({
    this.cpuCores = 1,
    this.benchScore = 1.0,
    this.freeRamMb = 0,
    this.batteryPct = 100,
    this.charging = false,
    this.hasCamera = false,
    this.hasMic = false,
    this.models = const [],
    this.networkType = 'wifi',
    this.deviceModel = 'unknown',
  });

  /// CPU core count.
  final int cpuCores;

  /// Result of `runCpuBenchmark` (Mops/s).
  final double benchScore;

  /// Free RAM in MB.
  final int freeRamMb;

  /// Battery percentage 0-100.
  final int batteryPct;

  /// Whether the device is charging.
  final bool charging;

  /// Camera present.
  final bool hasCamera;

  /// Microphone present.
  final bool hasMic;

  /// Task kinds / ML models this device can run.
  final List<String> models;

  /// e.g. wifi, cellular.
  final String networkType;

  /// Device model name.
  final String deviceModel;

  /// JSON form.
  Map<String, dynamic> toJson() => {
        'cpuCores': cpuCores,
        'benchScore': benchScore,
        'freeRamMb': freeRamMb,
        'batteryPct': batteryPct,
        'charging': charging,
        'hasCamera': hasCamera,
        'hasMic': hasMic,
        'models': models,
        'networkType': networkType,
        'deviceModel': deviceModel,
      };

  /// Parses [toJson] output; missing fields take defaults.
  factory Capabilities.fromJson(Map<String, dynamic> j) => Capabilities(
        cpuCores: (j['cpuCores'] as num?)?.toInt() ?? 1,
        benchScore: (j['benchScore'] as num?)?.toDouble() ?? 1.0,
        freeRamMb: (j['freeRamMb'] as num?)?.toInt() ?? 0,
        batteryPct: (j['batteryPct'] as num?)?.toInt() ?? 100,
        charging: j['charging'] as bool? ?? false,
        hasCamera: j['hasCamera'] as bool? ?? false,
        hasMic: j['hasMic'] as bool? ?? false,
        models: (j['models'] as List?)?.cast<String>() ?? const [],
        networkType: j['networkType'] as String? ?? 'wifi',
        deviceModel: j['deviceModel'] as String? ?? 'unknown',
      );
}

/// What the device owner allows the mesh to use.
class Consent {
  /// Creates a consent set (compute on by default).
  const Consent({this.camera = false, this.mic = false, this.compute = true});

  /// Camera use allowed.
  final bool camera;

  /// Microphone use allowed.
  final bool mic;

  /// CPU compute allowed.
  final bool compute;

  /// Whether the named requirement ('camera' | 'mic' | 'compute') is allowed.
  bool allows(String requirement) => switch (requirement) {
        'camera' => camera,
        'mic' => mic,
        'compute' => compute,
        _ => false,
      };

  /// Copy with changes.
  Consent copyWith({bool? camera, bool? mic, bool? compute}) => Consent(
        camera: camera ?? this.camera,
        mic: mic ?? this.mic,
        compute: compute ?? this.compute,
      );

  /// JSON form.
  Map<String, dynamic> toJson() =>
      {'camera': camera, 'mic': mic, 'compute': compute};

  /// Parses [toJson] output.
  factory Consent.fromJson(Map<String, dynamic> j) => Consent(
        camera: j['camera'] as bool? ?? false,
        mic: j['mic'] as bool? ?? false,
        compute: j['compute'] as bool? ?? true,
      );
}
