import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mesh_core/mesh_core.dart' hide MeshMetrics;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ml/image_utils.dart';
import 'coordinator_controller.dart';

/// Metadata of the recorded frame set.
class DatasetInfo {
  const DatasetInfo(
      {required this.count,
      required this.w,
      required this.h,
      required this.rotation,
      required this.capturedAt,
      required this.sourceNode,
      required this.sourceName,
      required this.dir});
  final int count, w, h, rotation, capturedAt;
  final String sourceNode, sourceName, dir;

  String get id => '$capturedAt';

  Map<String, dynamic> toJson() => {
        'count': count,
        'w': w,
        'h': h,
        'rotation': rotation,
        'capturedAt': capturedAt,
        'sourceNode': sourceNode,
        'sourceName': sourceName,
      };

  static DatasetInfo fromJson(Map<String, dynamic> j, String dir) => DatasetInfo(
      count: (j['count'] as num).toInt(),
      w: (j['w'] as num).toInt(),
      h: (j['h'] as num).toInt(),
      rotation: (j['rotation'] as num).toInt(),
      capturedAt: (j['capturedAt'] as num).toInt(),
      sourceNode: '${j['sourceNode']}',
      sourceName: '${j['sourceName'] ?? 'A phone'}',
      dir: dir);
}

/// One finished detection run (all fields measured).
class RunSummary {
  const RunSummary({
    required this.runId,
    required this.datasetId,
    required this.nodeIds,
    required this.nodeNames,
    required this.crypto,
    required this.wallMs,
    required this.fps,
    required this.p50,
    required this.p95,
    required this.lost,
    required this.requeued,
    required this.objects,
    required this.chunks,
    required this.perNode,
    required this.batteryStart,
    required this.batteryEnd,
    required this.failovers,
    required this.at,
  });
  final String runId, datasetId;
  final List<String> nodeIds;
  final Map<String, String> nodeNames;
  final bool crypto;
  final int wallMs, p50, p95, lost, requeued, objects, chunks, at;
  final double fps;
  final Map<String, int> perNode;
  final Map<String, int> batteryStart, batteryEnd;

  /// "node: detected in X ms, recovered in Y ms" lines.
  final List<String> failovers;

  int get nodes => nodeIds.length;

  Map<String, dynamic> toJson() => {
        'runId': runId,
        'datasetId': datasetId,
        'nodeIds': nodeIds,
        'nodeNames': nodeNames,
        'crypto': crypto,
        'wallMs': wallMs,
        'fps': fps,
        'p50': p50,
        'p95': p95,
        'lost': lost,
        'requeued': requeued,
        'objects': objects,
        'chunks': chunks,
        'perNode': perNode,
        'bs': batteryStart,
        'be': batteryEnd,
        'failovers': failovers,
        'at': at,
      };

  static Map<String, int> _ints(Object? o) =>
      {for (final e in ((o as Map?) ?? {}).entries) '${e.key}': (e.value as num).toInt()};

  static RunSummary fromJson(Map<String, dynamic> j) => RunSummary(
        runId: '${j['runId']}',
        datasetId: '${j['datasetId']}',
        nodeIds: [for (final x in (j['nodeIds'] as List)) '$x'],
        nodeNames: {
          for (final e in ((j['nodeNames'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'
        },
        crypto: j['crypto'] == true,
        wallMs: (j['wallMs'] as num).toInt(),
        fps: (j['fps'] as num).toDouble(),
        p50: (j['p50'] as num).toInt(),
        p95: (j['p95'] as num).toInt(),
        lost: (j['lost'] as num).toInt(),
        requeued: (j['requeued'] as num).toInt(),
        objects: (j['objects'] as num).toInt(),
        chunks: (j['chunks'] as num).toInt(),
        perNode: _ints(j['perNode']),
        batteryStart: _ints(j['bs']),
        batteryEnd: _ints(j['be']),
        failovers: [for (final x in ((j['failovers'] as List?) ?? [])) '$x'],
        at: (j['at'] as num).toInt(),
      );
}

class BenchViewState {
  const BenchViewState({
    this.dataset,
    this.thumbs = const [],
    this.captureCount = 100,
    this.captureNode,
    this.capturing = false,
    this.captured = 0,
    this.selected,
    this.running = false,
    this.done = 0,
    this.total = 0,
    this.perNode = const {},
    this.last,
    this.history = const [],
    this.killTest = false,
    this.scalingStep,
    this.error,
    this.captureError,
    this.csvPath,
  });
  final DatasetInfo? dataset;
  final List<ui.Image> thumbs;
  final int captureCount;
  final String? captureNode;
  final bool capturing;
  final int captured;

  /// Chosen participants; null = default (all computing phones).
  final Set<String>? selected;
  final bool running;
  final int done, total;
  final Map<String, int> perNode;
  final RunSummary? last;
  final List<RunSummary> history;
  final bool killTest;

  /// "1 of 3" label while the scaling test runs.
  final String? scalingStep;
  final String? error;

  /// Why the last capture did not replace the dataset (shown in its card).
  final String? captureError;
  final String? csvPath;

  bool get busy => running || capturing;

  /// Runs on the current dataset.
  List<RunSummary> get datasetRuns => [
        for (final r in history)
          if (dataset != null && r.datasetId == dataset!.id) r
      ];

  BenchViewState copyWith({
    DatasetInfo? dataset,
    List<ui.Image>? thumbs,
    int? captureCount,
    String? captureNode,
    bool? capturing,
    int? captured,
    Set<String>? selected,
    bool? running,
    int? done,
    int? total,
    Map<String, int>? perNode,
    RunSummary? last,
    List<RunSummary>? history,
    bool? killTest,
    String? scalingStep,
    String? error,
    String? captureError,
    String? csvPath,
    bool clearError = false,
    bool clearCaptureError = false,
    bool clearScaling = false,
  }) =>
      BenchViewState(
        dataset: dataset ?? this.dataset,
        thumbs: thumbs ?? this.thumbs,
        captureCount: captureCount ?? this.captureCount,
        captureNode: captureNode ?? this.captureNode,
        capturing: capturing ?? this.capturing,
        captured: captured ?? this.captured,
        selected: selected ?? this.selected,
        running: running ?? this.running,
        done: done ?? this.done,
        total: total ?? this.total,
        perNode: perNode ?? this.perNode,
        last: last ?? this.last,
        history: history ?? this.history,
        killTest: killTest ?? this.killTest,
        scalingStep: clearScaling ? null : (scalingStep ?? this.scalingStep),
        error: clearError ? null : (error ?? this.error),
        captureError: clearCaptureError ? null : (captureError ?? this.captureError),
        csvPath: csvPath ?? this.csvPath,
      );
}

/// Downscaled upright RGBA thumbnail (runs in a background isolate).
/// Top-level so no closure captures controller state.
List<Object> thumbArgs(List<Object> a) {
  final rgba = nv21ToRgba(a[0] as Uint8List, a[1] as int, a[2] as int, a[3] as int);
  final (uw, uh) = uprightSize(a[1] as int, a[2] as int, a[3] as int);
  final tw = a[4] as int;
  final th = (uh * tw / uw).round().clamp(1, 4096);
  final out = Uint8List(tw * th * 4);
  for (var y = 0; y < th; y++) {
    final sy = (y * uh ~/ th).clamp(0, uh - 1);
    for (var x = 0; x < tw; x++) {
      final sx = (x * uw ~/ tw).clamp(0, uw - 1);
      final s = (sy * uw + sx) * 4, d = (y * tw + x) * 4;
      out[d] = rgba[s];
      out[d + 1] = rgba[s + 1];
      out[d + 2] = rgba[s + 2];
      out[d + 3] = 255;
    }
  }
  return [out, tw, th];
}

/// NV21 camera frame -> upright JPEG (quality 85). Datasets are stored as
/// JPEG (~20 KB/frame instead of ~460 KB raw) so a 300-frame run fits in
/// memory on low-RAM phones and each chunk is a realistic image payload.
Uint8List nv21ToJpegArgs(List<Object> a) {
  final w = a[1] as int, h = a[2] as int, rot = a[3] as int;
  final rgba = nv21ToRgba(a[0] as Uint8List, w, h, rot);
  final (uw, uh) = uprightSize(w, h, rot);
  final im = img.Image.fromBytes(
      width: uw, height: uh, bytes: rgba.buffer, numChannels: 4);
  return img.encodeJpg(im, quality: 85);
}

String _frameName(int i) => 'frame_${i.toString().padLeft(4, '0')}.jpg';

class BenchController extends Notifier<BenchViewState> {
  LiveStream? _stream;

  @override
  BenchViewState build() {
    Future(_loadPersisted);
    return const BenchViewState();
  }

  CoordinatorController get _cc => ref.read(coordinatorProvider.notifier);

  void setCaptureCount(int n) => state = state.copyWith(captureCount: n);
  void setCaptureNode(String id) => state = state.copyWith(captureNode: id);
  void setKillTest(bool v) => state = state.copyWith(killTest: v);
  void toggleNode(String id, Set<String> all) {
    final cur = {...(state.selected ?? all)};
    cur.contains(id) ? cur.remove(id) : cur.add(id);
    state = state.copyWith(selected: cur);
  }

  Future<Directory> _docs(String sub) async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/$sub');
    await d.create(recursive: true);
    return d;
  }

  Future<void> _loadPersisted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('benchHistory');
      final hist = raw == null
          ? <RunSummary>[]
          : [
              for (final j in jsonDecode(raw) as List)
                RunSummary.fromJson(j as Map<String, dynamic>)
            ];
      final dir = await _docs('bench/dataset');
      final mf = File('${dir.path}/manifest.json');
      DatasetInfo? ds;
      if (await mf.exists() && await File('${dir.path}/${_frameName(0)}').exists()) {
        ds = DatasetInfo.fromJson(
            jsonDecode(await mf.readAsString()) as Map<String, dynamic>, dir.path);
      }
      state = state.copyWith(history: hist, dataset: ds);
      if (ds != null) unawaited(_thumbs(ds));
    } catch (_) {}
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('benchHistory',
        jsonEncode([for (final r in state.history.take(60)) r.toJson()]));
  }

  Future<void> _thumbs(DatasetInfo ds) async {
    final out = <ui.Image>[];
    try {
      final n = ds.count < 9 ? ds.count : 9;
      for (var i = 0; i < n; i++) {
        final idx = n == 1 ? 0 : (i * (ds.count - 1) / (n - 1)).round();
        final bytes = await File('${ds.dir}/${_frameName(idx)}').readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 120);
        final c = Completer<ui.Image>()..complete((await codec.getNextFrame()).image);
        out.add(await c.future);
      }
    } catch (_) {}
    state = state.copyWith(thumbs: out);
  }

  // ---- capture ----

  Future<void> captureDataset(String nodeId) async {
    final c = _cc.coordinator;
    if (c == null || state.busy) return;
    final want = state.captureCount;
    _captureCancelled = false;
    state = state.copyWith(
        capturing: true, captured: 0, clearError: true, clearCaptureError: true);
    // Capture beside the current dataset and swap only when the new one is
    // good: a capture that fails or is cancelled must not destroy it.
    final tmp = await _docs('bench/dataset_new');
    void clearTmp() {
      for (final f in tmp.listSync()) {
        f.deleteSync();
      }
    }

    try {
      clearTmp();
      final dir = await _docs('bench/dataset');
      final s = _stream = await c.startSensorStream(
          sensorNodeId: nodeId,
          sensor: 'camera',
          processKind: 'noop',
          params: const {'fps': 10});
      var n = 0, w = 0, h = 0, rot = 0, saved = 0;
      final done = Completer<void>();
      var chain = Future<void>.value();
      final sub = s.results.listen((r) {
        final fr = r.frame;
        if (fr == null || n >= want) return;
        w = (r.output['w'] as num?)?.toInt() ?? w;
        h = (r.output['h'] as num?)?.toInt() ?? h;
        rot = (r.output['rotation'] as num?)?.toInt() ?? rot;
        if (w == 0 || h == 0) return;
        final idx = n++;
        final fw = w, fh = h, fr0 = rot;
        // Encode + write serially, off the UI thread.
        chain = chain.then((_) async {
          final jpg = await compute(nv21ToJpegArgs, <Object>[fr, fw, fh, fr0]);
          await File('${tmp.path}/${_frameName(idx)}').writeAsBytes(jpg);
          saved++;
          state = state.copyWith(captured: saved);
          if (saved >= want && !done.isCompleted) done.complete();
        });
      });
      String? endReason;
      unawaited(s.closed.then((r) {
        endReason = r;
        if (!done.isCompleted) done.complete();
      }));
      await done.future;
      await sub.cancel();
      await s.stop();
      await chain;
      _stream = null;
      n = saved;
      final hadDataset = state.dataset != null;
      if (_captureCancelled || n == 0 || w == 0 || (n < want && hadDataset)) {
        clearTmp();
        final why = switch (endReason) {
          'consent' => 'camera sharing was turned off',
          'node_dead' => 'the phone went offline',
          'node_left' => 'the phone left the mesh',
          _ => 'the camera stopped',
        };
        state = state.copyWith(
            capturing: false,
            captureError: _captureCancelled
                ? null
                : n == 0 || w == 0
                    ? 'No frames were captured: $why.${hadDataset ? ' Kept the previous dataset.' : ''}'
                    : 'Capture stopped after $n of $want frames: $why. Kept the previous dataset.');
        return;
      }
      for (final f in dir.listSync()) {
        f.deleteSync();
      }
      for (final f in tmp.listSync().whereType<File>()) {
        f.renameSync('${dir.path}/${f.uri.pathSegments.last}');
      }
      final (uw, uh) = uprightSize(w, h, rot);
      final ds = DatasetInfo(
          count: n,
          w: uw,
          h: uh,
          rotation: 0,
          capturedAt: DateTime.now().millisecondsSinceEpoch,
          sourceNode: nodeId,
          sourceName: _cc.nameOf(nodeId),
          dir: dir.path);
      await File('${dir.path}/manifest.json').writeAsString(jsonEncode(ds.toJson()));
      state = state.copyWith(capturing: false, dataset: ds, thumbs: const []);
      await _thumbs(ds);
    } on ConsentDenied {
      clearTmp();
      state = state.copyWith(
          capturing: false, captureError: 'That phone is not sharing its camera.');
    } catch (e) {
      clearTmp();
      state = state.copyWith(capturing: false, captureError: 'Capture failed: $e');
    }
  }

  /// Set by [cancelCapture]: the frames so far are thrown away.
  bool _captureCancelled = false;

  Future<void> cancelCapture() async {
    _captureCancelled = true;
    await _stream?.stop();
  }

  // ---- run ----

  Map<String, int> _battery(MeshCoordinator c, Set<String> ids) => {
        for (final n in c.nodes)
          if (ids.contains(n.id)) n.id: n.caps.batteryPct
      };

  /// Phones that can compute now, best score first.
  List<String> computeNodes() {
    final s = ref.read(coordinatorProvider);
    final l = [for (final n in s.nodes) if (n.alive && n.consent.compute) n]
      ..sort((a, b) => b.score.compareTo(a.score));
    return [for (final n in l) n.id];
  }

  Future<List<Uint8List>> _frames(DatasetInfo ds) async => [
        for (var i = 0; i < ds.count; i++)
          await File('${ds.dir}/${_frameName(i)}').readAsBytes()
      ];

  Future<RunSummary?> _runOnce(Set<String> ids, List<Uint8List> frames) async {
    final c = _cc.coordinator;
    final ds = state.dataset;
    if (c == null || ds == null) return null;
    final startMs = DateTime.now().millisecondsSinceEpoch;
    final bs = _battery(c, ids);
    final names = {for (final i in ids) i: _cc.nameOf(i)};
    state = state.copyWith(
        running: true, total: frames.length, done: 0, perNode: {}, clearError: true);
    final sub = c.events.listen((e) {
      if (e is ChunkCompleted) {
        final m = Map<String, int>.from(state.perNode);
        m[e.nodeId] = (m[e.nodeId] ?? 0) + 1;
        state = state.copyWith(perNode: m);
      } else if (e is JobProgress) {
        state = state.copyWith(done: e.completed, total: e.total);
      }
    });
    try {
      final report = await c.submitJob(
          'detect',
          [
            for (final f in frames)
              ChunkInput(data: f, params: {
                'w': ds.w,
                'h': ds.h,
                'rotation': 0,
                'format': 'jpeg'
              })
          ],
          allowedNodes: ids);
      if (_cancelled) {
        // A cancelled run is not a measurement: keep it out of the history.
        state = state.copyWith(running: false, error: 'Run cancelled.');
        return null;
      }
      final be = _battery(c, ids);
      var objects = 0;
      for (final r in report.results) {
        objects += ((r.output['objects'] as List?) ?? const []).length;
      }
      final fo = [
        for (final f in c.metrics.failovers)
          if (f.deadDetectedAt >= startMs)
            '${_cc.nameOf(f.nodeId)}: detected in ${f.killDetectedMs} ms, '
                '${f.recoveryMs == null ? 'no recovery recorded' : 'recovered in ${f.recoveryMs} ms'}'
      ];
      final run = RunSummary(
        runId: report.jobId,
        datasetId: ds.id,
        nodeIds: ids.toList(),
        nodeNames: names,
        crypto: ref.read(coordinatorProvider).encryption,
        wallMs: report.wallTimeMs,
        fps: report.wallTimeMs == 0 ? 0 : report.completed * 1000 / report.wallTimeMs,
        p50: report.p50Ms,
        p95: report.p95Ms,
        lost: report.lost,
        requeued: report.requeued,
        objects: objects,
        chunks: report.total,
        perNode: report.perNodeCounts,
        batteryStart: bs,
        batteryEnd: be,
        failovers: fo,
        at: DateTime.now().millisecondsSinceEpoch,
      );
      _lastReport = report;
      state = state.copyWith(
          running: false, last: run, history: [run, ...state.history], done: report.completed);
      await _persist();
      return run;
    } catch (e) {
      state = state.copyWith(running: false, error: 'Run failed: $e');
      return null;
    } finally {
      await sub.cancel();
    }
  }

  JobReport? _lastReport;

  bool _cancelled = false;

  /// Stops the running benchmark (e.g. its only phone went away for good).
  void cancelRun() {
    final c = _cc.coordinator;
    if (c == null || !state.running) return;
    _cancelled = true;
    for (final id in c.activeJobIds.toList()) {
      c.cancelJob(id);
    }
  }

  Future<void> runDetection() async {
    if (state.busy || state.dataset == null) return;
    _cancelled = false;
    final avail = computeNodes();
    final ids = {...(state.selected ?? avail.toSet())}..removeWhere((i) => !avail.contains(i));
    if (ids.isEmpty) {
      state = state.copyWith(error: 'Pick at least one phone that can compute.');
      return;
    }
    await _runOnce(ids, await _frames(state.dataset!));
  }

  Future<void> runScaling() async {
    if (state.busy || state.dataset == null) return;
    final order = computeNodes();
    if (order.isEmpty) return;
    _cancelled = false;
    final frames = await _frames(state.dataset!);
    for (var k = 1; k <= order.length; k++) {
      state = state.copyWith(scalingStep: '$k of ${order.length}');
      final r = await _runOnce(order.take(k).toSet(), frames);
      if (r == null) break;
    }
    state = state.copyWith(clearScaling: true);
  }

  // ---- export ----

  String buildCsv() {
    final b = StringBuffer()
      ..writeln('# summary')
      ..writeln('runId,dataset,nodes,crypto,wallMs,fps,p50Ms,p95Ms,lost,requeued,objects');
    for (final r in state.history) {
      b.writeln('${r.runId},${r.datasetId},${r.nodes},${r.crypto ? 'on' : 'off'},'
          '${r.wallMs},${r.fps.toStringAsFixed(2)},${r.p50},${r.p95},${r.lost},'
          '${r.requeued},${r.objects}');
    }
    b.writeln('\n# per_node_battery\nrunId,nodeId,name,chunks,batteryStartPct,batteryEndPct');
    for (final r in state.history) {
      for (final id in r.nodeIds) {
        b.writeln('${r.runId},$id,${(r.nodeNames[id] ?? '').replaceAll(',', ' ')},'
            '${r.perNode[id] ?? 0},${r.batteryStart[id] ?? ''},${r.batteryEnd[id] ?? ''}');
      }
    }
    b.writeln('\n# run_failovers\nrunId,detail');
    for (final r in state.history) {
      for (final f in r.failovers) {
        b.writeln('${r.runId},${f.replaceAll(',', ' ')}');
      }
    }
    final rep = _lastReport;
    if (rep != null) b.writeln('\n# chunk_timings (latest run ${rep.jobId})\n${rep.toCsv()}');
    final c = _cc.coordinator;
    if (c != null) b.writeln('\n# coordinator_metrics\n${c.metrics.toCsv()}');
    return b.toString();
  }

  Future<String?> exportCsv() async {
    try {
      final d = await _docs('exports');
      final f = File('${d.path}/devicemesh_${DateTime.now().millisecondsSinceEpoch}.csv');
      await f.writeAsString(buildCsv());
      state = state.copyWith(csvPath: f.path);
      return f.path;
    } catch (e) {
      state = state.copyWith(error: 'Could not save the CSV: $e');
      return null;
    }
  }

  Future<void> shareCsv() async {
    final p = state.csvPath;
    if (p == null) return;
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(p)]));
    } catch (_) {}
  }
}

final benchProvider =
    NotifierProvider<BenchController, BenchViewState>(BenchController.new);
