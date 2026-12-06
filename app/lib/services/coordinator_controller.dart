import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mesh_core/mesh_core.dart' hide MeshMetrics;
import 'package:network_info_plus/network_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart' as hash;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../ui/motion.dart';
import 'app_background.dart';
import 'device_profile.dart';
import 'models.dart';
import 'nsd_discovery.dart';
import 'ml_provider.dart';
import 'providers.dart';
import 'worker_controller.dart';

class CoordinatorController extends Notifier<CoordinatorState> {
  MeshCoordinator? _c;
  NsdDiscovery? _nsd;
  StreamSubscription<MeshEvent>? _sub;
  Timer? _tick, _addrTimer;
  final _completions = <int>[]; // ms timestamps
  final _latencies = <int>[];
  final _deadMoved = <String, int>{};
  final _changed = <String, int>{};
  final _rejoined = <String>{};
  final _names = <String, String>{};
  String _host = '';
  StreamSubscription<List<MeshTarget>>? _seen;
  List<MeshTarget> _visible = const [];

  /// True while running a mesh this phone took over (it is the successor,
  /// so it never offers to join another coordinator of the same mesh).
  bool _adopted = false;

  @override
  CoordinatorState build() => const CoordinatorState();

  PacketBus get _bus => ref.read(packetBusProvider);

  Future<void> start() async {
    if (state.phase == CoordPhase.running || state.phase == CoordPhase.starting) {
      return;
    }
    // Wait for the device profile (stable node id + real device name).
    for (var i = 0; i < 40 && !ref.read(deviceProfileProvider).ready; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final profile = ref.read(deviceProfileProvider);
    final prefs = await SharedPreferences.getInstance();
    // Keep the mesh id, key, code and paired phones across app restarts so
    // phones reconnect on their own instead of re-scanning.
    final meshId = prefs.getString('meshId') ?? const Uuid().v4().substring(0, 8);
    await prefs.setString('meshId', meshId);
    CoordinatorSecurity? sec;
    final rawSec = prefs.getString('coordSecurity');
    if (rawSec != null) {
      try {
        sec = await CoordinatorSecurity.fromJson(
            jsonDecode(rawSec) as Map<String, dynamic>);
      } catch (_) {}
    }
    sec ??= await CoordinatorSecurity.create();
    _secState = sec;
    await _saveSecurity();
    _adopted = false;
    state = CoordinatorState(
        phase: CoordPhase.starting, meshId: meshId, meshName: profile.name);
    try {
      final nodeId = await ref.read(deviceProfileProvider.notifier).ensureNodeId();
      final localOn = prefs.getBool('localCompute') ?? true;
      final encOn = prefs.getBool('encryption') ?? true;
      // Workers keep a standby server; if this phone goes silent the
      // surviving phone with the lowest id takes over (see adopt()).
      final foOn = prefs.getBool('failover') ?? true;
      final ml = ref.read(mlServiceProvider);
      await ml.load();
      final c = MeshCoordinator(
        nodeId,
        meshId,
        MeshConfig(encryption: encOn, enableFailover: foOn),
        secure: true,
        security: sec,
        logger: kDebugMode ? (m) => debugPrint('DM_C $m') : null,
        localWorker: LocalWorkerConfig(
            capsProvider: ref.read(deviceProfileProvider.notifier).buildCaps,
            consent: Consent(compute: localOn)),
      );
      _c = c;
      ml.registerAll(c.registerLocalHandler);
      c.registerLocalHandler('sim', (input) async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return const TaskOutput({
          'detections': [
            {'label': 'sim', 'conf': 0.9}
          ]
        });
      });
      int port;
      try {
        port = await c.start(port: 47800);
      } catch (_) {
        port = await c.start(port: 0);
      }
      await _run(c, port,
          localOn: localOn, encOn: encOn, foOn: foOn, name: profile.name);
      _log('Mesh started on port $port', LogKind.info);
    } catch (e) {
      state = state.copyWith(phase: CoordPhase.error, error: 'Could not start the mesh: $e');
    }
  }

  /// Takes over a coordinator this phone was promoted to after the old
  /// coordinator went silent. The mesh is already running; this only
  /// attaches the coordinator UI, invite and discovery advert to it.
  Future<void> adopt(MeshCoordinator c) async {
    if (_c != null) await stop();
    final profile = ref.read(deviceProfileProvider);
    _c = c;
    _secState = null; // the promoted identity belongs to this run only
    _adopted = true;
    state = CoordinatorState(
        phase: CoordPhase.starting, meshId: c.meshId, meshName: profile.name);
    await _run(c, c.port ?? 0,
        localOn: c.localConsent.compute,
        encOn: c.config.encryption,
        foOn: c.config.enableFailover,
        name: profile.name);
    _log('Took over as coordinator', LogKind.dead);
    addScene('Coordinator lost: this phone took over', LogKind.dead);
  }

  Future<void> _run(MeshCoordinator c, int port,
      {required bool localOn,
      required bool encOn,
      required bool foOn,
      required String name}) async {
    final ip = await _lanIp();
    _host = ip ?? '';
    state = state.copyWith(
        phase: CoordPhase.running,
        port: port,
        ip: ip ?? '',
        secure: true,
        localCompute: localOn,
        encryption: encOn,
        failover: foOn,
        clearError: true);
    _syncInvite();
    _sub = c.events.listen(_onEvent);
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) => _refresh());
    _addrTimer = Timer.periodic(const Duration(seconds: 5), (_) => _checkAddress());
    try {
      await WakelockPlus.enable();
    } catch (_) {}
    unawaited(startMeshService('Coordinating mesh ${state.meshName}'));
    final nsd = _nsd = NsdDiscovery();
    try {
      await nsd.advertise(
          NodeAdvert(
              nodeId: c.nodeId,
              meshId: c.meshId,
              host: ip ?? '',
              port: port,
              role: NodeRole.coordinator),
          name: name,
          pub: c.security?.identity.publicKeyB64 ?? '');
    } catch (_) {
      state = state.copyWith(advertising: false);
    }
    // Watch for another phone coordinating this same mesh: if this phone was
    // away long enough for a worker to take over, offer to join it.
    _seen = nsd.meshes.listen((m) {
      _visible = m;
      _refresh(force: true);
    });
    unawaited(nsd.startBrowse());
  }

  /// The coordinator that replaced this one, if any.
  MeshTarget? _successor(MeshCoordinator c, int online) {
    if (_adopted || online > 0) return null;
    for (final t in _visible) {
      if (t.meshId == c.meshId &&
          t.nodeId.isNotEmpty &&
          t.nodeId != c.nodeId &&
          t.pub.isNotEmpty) {
        return t;
      }
    }
    return null;
  }

  /// Invite for joining the phone that took over (same mesh, same code).
  PairingInvite? successorInvite() {
    final t = state.takenOverBy;
    final c = _c;
    if (t == null || c == null || c.joinCode == null) return null;
    return PairingInvite(
        meshId: t.meshId,
        host: t.host,
        port: t.port,
        name: t.name,
        coordinatorPub: t.pub,
        code: c.joinCode!);
  }

  bool _checkingAddr = false;

  /// The LAN address can change while coordinating (Wi-Fi off/on, another
  /// network, DHCP renewal). Re-read it so the invite/QR and the Nearby
  /// advert stay valid instead of showing "No Wi-Fi address found" forever.
  Future<void> _checkAddress() async {
    final c = _c;
    if (c == null || _checkingAddr) return;
    _checkingAddr = true;
    try {
      final ip = await _lanIp() ?? '';
      if (_c != c || ip == _host) return;
      _host = ip;
      state = state.copyWith(ip: ip);
      _syncInvite();
      if (ip.isNotEmpty) {
        _log('Network changed: now at $ip', LogKind.info);
        await _nsd?.readvertise();
      }
    } finally {
      _checkingAddr = false;
    }
  }

  bool _merging = false;
  DateTime _lastMergeCheck = DateTime(0);

  /// Heals a split: if another coordinator of this same mesh is running and
  /// the agreed rule ([MeshCoordinator.shouldYieldTo]) says this one should
  /// hand over, this phone stops coordinating and joins it as a worker. Only
  /// ever happens while no phone is connected here.
  Future<void> _maybeMerge(MeshCoordinator c) async {
    final now = DateTime.now();
    if (_merging || now.difference(_lastMergeCheck).inSeconds < 3) return;
    _lastMergeCheck = now;
    if (state.bench.running || c.streams.isNotEmpty) return;
    final code = c.joinCode;
    if (code == null) return;
    for (final t in _visible) {
      if (t.meshId != c.meshId || t.nodeId == c.nodeId || t.host.isEmpty) continue;
      MeshDescriptor d;
      try {
        d = await MeshDescriptor.fetch(
            host: t.host, port: t.port, timeout: const Duration(seconds: 2));
      } catch (_) {
        continue; // stale advert or unreachable
      }
      if (_c != c || _merging) return;
      if (d.meshId != c.meshId || d.nodeId.isEmpty) continue;
      if (!c.shouldYieldTo(otherNodeId: d.nodeId, otherEpoch: d.epoch, otherOnline: d.online)) {
        continue;
      }
      _merging = true;
      final inv = PairingInvite(
          meshId: d.meshId,
          host: t.host,
          port: t.port,
          name: t.name,
          coordinatorPub: d.pub,
          code: code);
      final worker = ref.read(workerProvider.notifier);
      final route = ref.read(appRouteProvider.notifier);
      final rejoinErr = ref.read(rejoinErrorProvider.notifier);
      await stop();
      route.go(AppRoute.worker);
      final err = await worker.joinInvite(inv);
      _merging = false;
      if (err != null) {
        rejoinErr.state = err;
        route.go(AppRoute.role);
      }
      return;
    }
  }

  Future<String?> _lanIp() async {
    try {
      final ip = await NetworkInfo().getWifiIP();
      if (ip != null && ip.isNotEmpty) return ip;
    } catch (_) {}
    // Fallback (e.g. this phone IS the hotspot, where getWifiIP is null):
    // prefer Wi-Fi / hotspot interfaces, never mobile data or VPN tunnels.
    try {
      return pickLanAddress([
        for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final a in i.addresses)
            if (!a.isLoopback) (i.name, a.address)
      ]);
    } catch (_) {}
    return null;
  }

  void _log(String text, LogKind kind) {
    final l = [LogLine(DateTime.now(), text, kind), ...state.log];
    state = state.copyWith(log: l.take(50).toList());
  }

  MeshCoordinator? get coordinator => _c;

  String get localId => _c?.nodeId ?? '';

  void _syncInvite() {
    final c = _c;
    if (c == null || c.joinCode == null) return;
    String uri = '';
    try {
      uri = c
          .invite(host: _host.isEmpty ? '0.0.0.0' : _host, name: state.meshName)
          .toUri()
          .toString();
    } catch (_) {}
    if (kDebugMode && uri.isNotEmpty) debugPrint('DM_INVITE $uri');
    state = state.copyWith(
        inviteUri: uri,
        joinCode: c.joinCode,
        coordinatorPub: c.security?.identity.publicKeyB64 ?? '');
  }

  CoordinatorSecurity? _secState;

  Future<void> _saveSecurity() async {
    final sec = _secState;
    if (sec == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('coordSecurity', jsonEncode(await sec.toJson()));
    } catch (_) {}
  }

  /// Removes an offline phone from the paired list (it needs the code again).
  void forgetPhone(String id) {
    final c = _c;
    if (c == null || !c.forgetPhone(id)) return;
    _names.remove(id);
    _saveSecurity();
    _refresh(force: true);
  }

  void rotateCode() {
    _c?.rotateCode();
    _saveSecurity();
    HapticFeedback.selectionClick();
    _syncInvite();
  }

  Future<void> setLocalCompute(bool v) async {
    _c?.setLocalConsent(Consent(compute: v));
    state = state.copyWith(localCompute: v);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('localCompute', v);
  }

  /// Changes encryption / failover and restarts the mesh.
  Future<void> restartWith({bool? encryption, bool? failover}) async {
    final prefs = await SharedPreferences.getInstance();
    if (encryption != null) await prefs.setBool('encryption', encryption);
    if (failover != null) await prefs.setBool('failover', failover);
    await stop();
    await start();
  }

  /// Wipes the saved identity, pins and code, then restarts.
  Future<void> resetMesh() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('coordSecurity');
    await prefs.remove('meshId');
    await stop();
    await start();
  }

  /// Adds a scene-timeline entry (max 100).
  void addScene(String text,
      [LogKind kind = LogKind.info,
      String? source,
      String? what,
      String? sensorName,
      String? computedName,
      DateTime? at]) {
    final l = [
      SceneEntry(at ?? DateTime.now(), text, kind,
          source: source, what: what, sensorName: sensorName, computedName: computedName),
      ...state.scene
    ];
    state = state.copyWith(scene: l.take(100).toList());
  }

  String nameOf(String id) => _nameOf(id);

  String _reasonText(String r) => switch (r) {
        'consent' => 'stopped by owner',
        'node_dead' => 'phone went offline',
        'node_left' => 'phone left',
        'coordinator_stopped' => 'mesh stopped',
        'error' => 'phone could not start it',
        _ => 'stopped',
      };

  String _nameOf(String id) => _names[id] ?? 'A phone';

  void _onEvent(MeshEvent e) {
    final now = MeshClock.nowMs;
    switch (e) {
      case NodeJoined():
        _saveSecurity(); // persist the new pin
        final again = _names.containsKey(e.nodeId);
        _names[e.nodeId] = e.caps.deviceModel;
        _changed[e.nodeId] = now;
        if (again) _rejoined.add(e.nodeId);
        HapticFeedback.mediumImpact();
        _log('${e.caps.deviceModel} ${again ? 'rejoined' : 'joined'}', LogKind.join);
        _refresh(force: true);
      case NodeDead():
        _changed[e.nodeId] = now;
        _rejoined.remove(e.nodeId);
        HapticFeedback.heavyImpact();
        Timer(const Duration(milliseconds: 120), () {
          final n = _deadMoved.remove(e.nodeId) ?? 0;
          _log(
              n > 0
                  ? '${_nameOf(e.nodeId)} went offline — $n chunks moved'
                  : '${_nameOf(e.nodeId)} went offline',
              LogKind.dead);
        });
        _refresh(force: true);
      case NodeLeft():
        _log('${_nameOf(e.nodeId)} left', LogKind.info);
        _refresh(force: true);
      case NodeUpdated():
        _refresh();
      case ChunkAssigned():
        _bus.add(e.nodeId, PacketKind.assign, now);
      case ChunkCompleted():
        _bus.add(e.nodeId, PacketKind.complete, now);
        _completions.add(now);
        _latencies.add(e.latencyMs);
        if (_latencies.length > 100) _latencies.removeAt(0);
        if (state.bench.running) {
          final m = Map<String, int>.from(state.bench.perNode);
          m[e.nodeId] = (m[e.nodeId] ?? 0) + 1;
          state = state.copyWith(bench: state.bench.copyWith(perNode: m));
        }
      case ChunkRequeued():
        _bus.add(e.fromNodeId, PacketKind.requeue, now, force: true);
        if (e.reason == 'dead') {
          _deadMoved[e.fromNodeId] = (_deadMoved[e.fromNodeId] ?? 0) + 1;
        }
      case JobProgress():
        state = state.copyWith(
            bench: state.bench.copyWith(done: e.completed, total: e.total));
      case JobCompleted():
        break;
      case StreamStarted():
        _log('${e.sensor == 'camera' ? 'Camera' : 'Microphone'} started on ${_nameOf(e.nodeId)}',
            LogKind.info);
      case StreamStopped():
        _log(
            '${_nameOf(e.nodeId)} ${e.reason == 'consent' ? 'sharing stopped by owner' : _reasonText(e.reason)}',
            LogKind.info);
      case PairingRejected():
        final n = _names[e.nodeId];
        _log('${n ?? 'A phone'} rejected — wrong code', LogKind.dead);
        _refresh(force: true);
    }
  }

  void _refresh({bool force = false}) {
    final c = _c;
    if (c == null) return;
    final now = MeshClock.nowMs;
    _bus.prune(now);
    _completions.removeWhere((t) => now - t > 5000);
    final thr = _completions.length / 5.0;
    final sorted = [..._latencies]..sort();
    int pct(double p) =>
        sorted.isEmpty ? 0 : sorted[((sorted.length - 1) * p).round()];
    // Two phones of the same model get a short id suffix so people can tell
    // them apart ("Galaxy A52 · 3f2c").
    final modelCount = <String, int>{};
    for (final n in c.nodes) {
      if (!n.isLocal) {
        modelCount[n.caps.deviceModel] = (modelCount[n.caps.deviceModel] ?? 0) + 1;
      }
    }
    String display(NodeRecord n) => (modelCount[n.caps.deviceModel] ?? 0) > 1
        ? '${n.caps.deviceModel} · ${n.id.substring(0, n.id.length < 4 ? n.id.length : 4)}'
        : n.caps.deviceModel;
    final nodes = [
      for (final n in c.nodes)
        NodeView(
          id: n.id,
          name: n.isLocal ? 'This phone' : display(n),
          isLocal: n.isLocal,
          caps: n.caps,
          consent: n.consent,
          status: switch (n.status) {
            NodeStatus.alive => NodeLive.alive,
            NodeStatus.joining => NodeLive.suspect,
            NodeStatus.dead => NodeLive.dead,
            NodeStatus.left => NodeLive.left,
          },
          rttMs: n.rttMs,
          completed: n.completed,
          score: c.scheduler.scoreFor(n),
          changedAtMs: _changed[n.id] ?? -100000,
          rejoined: _rejoined.contains(n.id),
        )
    ];
    for (final n in nodes) {
      _names[n.id] = n.name;
    }
    final st = c.securityStats;
    final pins = c.security?.pins ?? const <String, PinRecord>{};
    final paired = [
      for (final e in pins.entries)
        PairedNode(e.key, _names[e.key] ?? 'A phone', _fp(e.value.pub))
    ];
    final online = nodes.where((n) => !n.isLocal && n.alive).length;
    final succ = _successor(c, online);
    if (online == 0 && _visible.isNotEmpty) unawaited(_maybeMerge(c));
    state = state.copyWith(
        nodes: nodes,
        takenOverBy: succ,
        clearTakenOver: succ == null,
        rejected: st.rejectedPeers,
        badFrames: st.badFrames,
        replays: st.replays,
        paired: paired,
        joinCode: c.joinCode,
        metrics: MeshMetrics(throughput: thr, p50: pct(0.5), p95: pct(0.95)));
  }

  Future<void> runBenchmark(int chunks) async {
    final c = _c;
    if (c == null || state.bench.running) return;
    if (state.online == 0) {
      state = state.copyWith(
          bench: state.bench.copyWith(error: 'No phones are online yet.'));
      return;
    }
    final nodesNow = state.online;
    state = state.copyWith(
        bench: state.bench.copyWith(
            running: true, total: chunks, done: 0, perNode: {}, clearError: true));
    try {
      final report = await c.submitJob('sim', [
        for (var i = 0; i < chunks; i++) const ChunkInput(params: {'work': 1})
      ]);
      final run = BenchRun(chunks, nodesNow, report, DateTime.now());
      state = state.copyWith(
          bench: state.bench.copyWith(
              running: false,
              done: report.completed,
              last: run,
              history: [run, ...state.bench.history]));
      _log('Benchmark: $chunks chunks in ${(report.wallTimeMs / 1000).toStringAsFixed(1)} s',
          LogKind.job);
    } catch (e) {
      state = state.copyWith(
          bench: state.bench.copyWith(running: false, error: 'Run failed: $e'));
    }
  }

  /// Writes summary + per-chunk timings; returns the file path.
  Future<String?> exportCsv() async {
    final run = state.bench.last;
    if (run == null) return null;
    final r = run.report;
    final b = StringBuffer()
      ..writeln('summary_key,value')
      ..writeln('job_id,${r.jobId}')
      ..writeln('chunks,${r.total}')
      ..writeln('completed,${r.completed}')
      ..writeln('lost,${r.lost}')
      ..writeln('requeued,${r.requeued}')
      ..writeln('wall_ms,${r.wallTimeMs}')
      ..writeln('throughput_per_s,${r.throughputPerSec.toStringAsFixed(2)}')
      ..writeln('p50_ms,${r.p50Ms}')
      ..writeln('p95_ms,${r.p95Ms}')
      ..writeln()
      ..write(r.toCsv());
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/devicemesh_${r.jobId}.csv');
      await f.writeAsString(b.toString());
      state = state.copyWith(bench: state.bench.copyWith(csvPath: f.path));
      return f.path;
    } catch (e) {
      state = state.copyWith(
          bench: state.bench.copyWith(error: 'Could not save the CSV: $e'));
      return null;
    }
  }

  Future<void> shareCsv() async {
    final path = state.bench.csvPath;
    if (path == null) return;
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(path)]));
    } catch (_) {}
  }

  String _fp(String pubB64) {
    try {
      final d = hash.sha256.convert(unb64(pubB64)).bytes;
      return d.take(4).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    } catch (_) {
      return '--------';
    }
  }

  Future<void> stop() async {
    _tick?.cancel();
    _addrTimer?.cancel();
    unawaited(stopMeshService());
    await _sub?.cancel();
    await _seen?.cancel();
    _seen = null;
    _visible = const [];
    await _nsd?.stop();
    try {
      await WakelockPlus.disable();
    } catch (_) {}
    await _c?.stop();
    _c = null;
    _nsd = null;
    _completions.clear();
    _latencies.clear();
    _names.clear();
    state = const CoordinatorState();
  }
}

final coordinatorProvider =
    NotifierProvider<CoordinatorController, CoordinatorState>(
        CoordinatorController.new);

/// Chooses the address other phones can reach from (interface, ip) pairs.
String? pickLanAddress(List<(String, String)> cands) {
  int rank((String, String) c) {
    final n = c.$1.toLowerCase();
    // Cellular / VPN / tunnels never reach LAN peers (Android: rmnet, ccmni;
    // iOS: pdp_ip, utun, ipsec, awdl, llw).
    if (RegExp(r'^(rmnet|ccmni|pdp|tun|utun|ipsec|awdl|llw|ppp|dummy|v4-)').hasMatch(n)) {
      return 99;
    }
    if (n.startsWith('wlan') || n.startsWith('swlan') || n.startsWith('ap') ||
        n.contains('softap')) {
      return 0;
    }
    // iOS hotspot host is bridge100; ranked below en0 because on a Mac
    // (simulator) bridgeN is usually a VM network.
    if (n.startsWith('bridge')) return 2;
    if (n.startsWith('eth') || n.startsWith('en')) return 1;
    return 5;
  }
  final ok = [for (final c in cands) if (rank(c) < 99) c]
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  return ok.isEmpty ? null : ok.first.$2;
}
