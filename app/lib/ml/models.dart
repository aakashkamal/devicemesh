import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:mesh_core/mesh_core.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import 'image_utils.dart';
import 'labels.dart';

/// Serialises calls (IsolateInterpreter drops overlapping runs).
class _Lock {
  Future<void> _tail = Future.value();
  Future<T> run<T>(Future<T> Function() f) {
    final c = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        c.complete(await f());
      } catch (e, s) {
        c.completeError(e, s);
      }
    });
    return c.future;
  }
}

Future<List<Uint8List>> _runRaw(
    Interpreter itp, IsolateInterpreter iso, Uint8List input) async {
  final outs = itp.getOutputTensors();
  final dst = <int, Object>{
    for (var i = 0; i < outs.length; i++) i: Uint8List(outs[i].data.length)
  };
  await iso.runForMultipleInputs([input], dst);
  return [for (final t in itp.getOutputTensors()) Uint8List.fromList(t.data)];
}

void _logTensors(String n, Interpreter i) {
  debugPrint('[$n] in: ${i.getInputTensors()}');
  debugPrint('[$n] out: ${i.getOutputTensors()}');
}

/// Decodes frame bytes to letterboxed RGB (runs in a background isolate).
Uint8List _prep(List<Object> a) {
  final data = a[0] as Uint8List;
  final w = a[1] as int, h = a[2] as int, rot = a[3] as int;
  final fmt = a[4] as String, size = a[5] as int;
  if (fmt == 'jpeg') {
    final im = img.decodeImage(data);
    if (im == null) throw StateError('bad jpeg');
    final rgb = im.convert(numChannels: 3).getBytes(order: img.ChannelOrder.rgb);
    return letterboxRgb(Uint8List.fromList(rgb), im.width, im.height, 0, size);
  }
  return letterboxRgb(nv21ToRgb(data, w, h), w, h, rot, size);
}

class Detector {
  Detector._(this._itp, this._iso, this.labels, this.size);
  final Interpreter _itp;
  final IsolateInterpreter _iso;
  final List<String> labels;
  final int size;
  final _lock = _Lock();
  int _dbg = 0;

  static Future<Detector> load() async {
    final labels = await loadLabels('assets/models/coco_labels.txt');
    final itp = await Interpreter.fromAsset('assets/models/efficientdet_lite0.tflite',
        options: InterpreterOptions()..threads = 2);
    _logTensors('detect', itp);
    final shape = itp.getInputTensors().first.shape;
    final iso = await IsolateInterpreter.create(address: itp.address);
    return Detector._(itp, iso, labels, shape[1]);
  }

  Future<TaskOutput> handle(TaskInput input) async {
    final p = input.params;
    // Build plain args first: a closure here would capture `this` (which
    // holds a ReceivePort) and fail to cross the isolate boundary.
    final args = <Object>[
      input.data ?? Uint8List(0),
      (p['w'] as num?)?.toInt() ?? 0,
      (p['h'] as num?)?.toInt() ?? 0,
      (p['rotation'] as num?)?.toInt() ?? 0,
      '${p['format'] ?? 'nv21'}',
      size,
    ];
    final rgb = await compute(_prep, args);
    final w = (p['w'] as num?)?.toInt() ?? 0, h = (p['h'] as num?)?.toInt() ?? 0;
    final rot = (p['rotation'] as num?)?.toInt() ?? 0;
    var (uw, uh) = uprightSize(w, h, rot);
    if (p['format'] == 'jpeg') {
      uw = (p['w'] as num?)?.toInt() ?? size;
      uh = (p['h'] as num?)?.toInt() ?? size;
    }
    final raw = await _lock.run(() => _runRaw(_itp, _iso, rgb));
    if (kDebugMode && _dbg++ % 10 == 0) {
      final all = parseDetections(_itp.getOutputTensors(), raw, labels,
          Letterbox(uw <= 0 ? size : uw, uh <= 0 ? size : uh, size),
          threshold: 0.0, max: 3);
      debugPrint('DM_DET $uw x $uh top=$all');
    }
    return TaskOutput({
      'objects': parseDetections(_itp.getOutputTensors(), raw, labels,
          Letterbox(uw <= 0 ? size : uw, uh <= 0 ? size : uh, size)),
      'w': w,
      'h': h,
      'rotation': rot,
    });
  }
}

/// Decodes detection outputs, adapting to tensor order by shape/name.
List<Map<String, dynamic>> parseDetections(
    List<Tensor> tensors, List<Uint8List> raw, List<String> labels, Letterbox lb,
    {double threshold = 0.3, int max = 10}) {
  Float32List f(int i) => raw[i].buffer.asFloat32List(raw[i].offsetInBytes, raw[i].length ~/ 4);
  int boxes = -1, count = -1;
  final others = <int>[];
  for (var i = 0; i < tensors.length; i++) {
    final s = tensors[i].shape;
    if (s.length == 3 && s.last == 4) {
      boxes = i;
    } else if (s.length == 1) {
      count = i;
    } else {
      others.add(i);
    }
  }
  if (boxes < 0 || others.length < 2) {
    throw StateError('detector needs post-processed outputs '
        '(boxes, classes, scores, count); got ${tensors.map((t) => t.shape)}');
  }
  // Class ids are whole numbers; scores are fractions in [0,1]. Decide by
  // content, falling back to tensor names, so output order doesn't matter.
  bool integral(int i) {
    final v = f(i);
    for (var k = 0; k < v.length && k < 25; k++) {
      if (v[k] != v[k].roundToDouble()) return false;
    }
    return true;
  }
  int classes = others.firstWhere(integral,
      orElse: () => others.firstWhere(
          (i) => tensors[i].name.toLowerCase().contains('class'),
          orElse: () => others.first));
  final scores = others.firstWhere((i) => i != classes);
  final b = f(boxes), sc = f(scores), cl = f(classes);
  final n = count >= 0 ? f(count)[0].round().clamp(0, sc.length) : sc.length;
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < n; i++) {
    if (sc[i] < threshold) continue;
    final ci = cl[i].round();
    final label = ci >= 0 && ci < labels.length ? labels[ci] : 'object';
    final box = lb.unmap(b[i * 4 + 1], b[i * 4], b[i * 4 + 3], b[i * 4 + 2]);
    out.add({'label': label, 'score': sc[i], 'box': box});
  }
  out.sort((a, c) => (c['score'] as double).compareTo(a['score'] as double));
  return out.take(max).toList();
}

class SoundClassifier {
  SoundClassifier._(this._itp, this._iso, this.labels);
  final Interpreter _itp;
  final IsolateInterpreter _iso;
  final List<String> labels;
  final _lock = _Lock();

  static Future<SoundClassifier> load() async {
    final labels = await loadLabels('assets/models/yamnet_labels.txt');
    final itp = await Interpreter.fromAsset('assets/models/yamnet.tflite',
        options: InterpreterOptions()..threads = 2);
    _logTensors('sound', itp);
    return SoundClassifier._(
        itp, await IsolateInterpreter.create(address: itp.address), labels);
  }

  Future<TaskOutput> handle(TaskInput input) async {
    final pcm = input.data ?? Uint8List(0);
    var f = pcm16ToFloat(pcm);
    final need = _itp.getInputTensors().first.shape.fold<int>(1, (a, b) => a * b);
    if (f.length != need) {
      final g = Float32List(need);
      g.setRange(0, f.length < need ? f.length : need, f);
      f = g;
    }
    final raw = await _lock.run(
        () => _runRaw(_itp, _iso, f.buffer.asUint8List(f.offsetInBytes, f.lengthInBytes)));
    final s = raw.first.buffer.asFloat32List(raw.first.offsetInBytes, raw.first.length ~/ 4);
    return TaskOutput({'labels': topLabels(s, labels)});
  }
}

List<Map<String, dynamic>> topLabels(List<double> s, List<String> labels,
    {double min = 0.15, int k = 3}) {
  final idx = List.generate(s.length, (i) => i)..sort((a, b) => s[b].compareTo(s[a]));
  return [
    for (final i in idx.take(k))
      if (s[i] >= min) {'label': i < labels.length ? labels[i] : '$i', 'score': s[i]}
  ];
}

/// Loads both models; [models] lists what actually works.
class MlService {
  Detector? detector;
  SoundClassifier? sound;
  bool _tried = false;

  List<String> get models => [
        'sim',
        'noop',
        if (detector != null) 'detect',
        if (sound != null) 'sound',
      ];

  Future<void> load() async {
    if (_tried) return;
    _tried = true;
    try {
      detector = await Detector.load();
    } catch (e) {
      debugPrint('detector load failed: $e');
    }
    try {
      sound = await SoundClassifier.load();
    } catch (e) {
      debugPrint('sound load failed: $e');
    }
  }

  /// Registers handlers on [register] (worker or coordinator).
  void registerAll(void Function(String, TaskHandler) register) {
    register('noop', (input) async => TaskOutput({
          if (input.params['w'] != null) 'w': input.params['w'],
          if (input.params['h'] != null) 'h': input.params['h'],
          if (input.params['rotation'] != null) 'rotation': input.params['rotation'],
        }));
    final d = detector, s = sound;
    if (d != null) register('detect', d.handle);
    if (s != null) register('sound', s.handle);
  }
}

